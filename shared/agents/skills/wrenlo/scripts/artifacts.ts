// The commands that work on artifacts and their files.

import type {
  ARTIFACT_FORMAT_EXTENSIONS,
  ARTIFACT_LIMITS,
} from "../../../src/lib/artifact/limits.ts";
import type { ArtifactWriteReceipt } from "../../../src/lib/write/revision.ts";
import type { ArtifactSummary, RevisionSummary } from "../../../src/server/artifact-reads.ts";
import type { ConnectDestination, ConnectedDestination } from "./sign-in.ts";

import { writeFile } from "node:fs/promises";

import { WrenloCliError, cliCommandLine } from "./cli-error.ts";
import { readGitContext } from "./git-context.ts";
import { locateSaveFiles, readSaveFiles } from "./save-files.ts";
import {
  WrenloApiError,
  idempotencyKeyOf,
  readFromApi,
  readJsonFromApi,
  writeToApi,
} from "./transport.ts";

/** The version of the API that this CLI speaks. `GET /capabilities` names the version of a server. */
const API_VERSION = 1;

/**
 * What `GET /api/v1/capabilities` answers: every limit, each format with its extensions, and
 * the hosts that a saved HTML page may load a library from.
 */
export interface WrenloCapabilities {
  api: number;
  limits: Record<keyof typeof ARTIFACT_LIMITS, number>;
  formats: Record<keyof typeof ARTIFACT_FORMAT_EXTENSIONS, string[]>;
  frame: { cdnHosts: string[] };
}

/**
 * Reads the limits and the formats of a destination. The CLI keeps no copy of them: the
 * server is the one source. Throws if the destination speaks another version of the API,
 * such as a Wrenlo of an older design.
 */
export async function readCapabilities(
  destination: ConnectedDestination,
): Promise<WrenloCapabilities> {
  const otherApi = new WrenloCliError(
    "refused",
    `This Wrenlo speaks another API than this CLI: ${destination.origin} (${destination.source}) does not answer with version ${API_VERSION}. Use the skill that this Wrenlo offers, or another destination.`,
  );

  let capabilities: unknown;

  try {
    capabilities = await readJsonFromApi(destination, "/capabilities");
  } catch (err) {
    // A server with no such endpoint is not this Wrenlo.
    if (err instanceof WrenloApiError && err.status === 404) throw otherApi;

    throw err;
  }

  const { api, limits, formats } = (capabilities ?? {}) as Partial<WrenloCapabilities>;

  if (api !== API_VERSION || typeof limits !== "object" || typeof formats !== "object") {
    throw otherApi;
  }

  return capabilities as WrenloCapabilities;
}

/** Says which destination a command uses, if it answers, and its limits, for `check`. It writes nothing. */
export async function checkDestination(destination: ConnectedDestination) {
  const capabilities = await readCapabilities(destination);

  return {
    destination: `${destination.origin} (${destination.source})`,
    signIn: destination.signIn,
    ...capabilities,
  };
}

// The characters of the ID of an artifact. The same rule as the server has.
const ARTIFACT_CODE = /^[23456789abcdefghjkmnpqrstuvwxyz]{6}$/u;

/** Checks the ID of an artifact on the command line, such as `5pnw5j`, before anything is sent. */
export function parseArtifactCode(text: string): string {
  if (!ARTIFACT_CODE.test(text)) {
    throw new WrenloCliError(
      "usage",
      `Artifact ID is not valid: ${text.slice(0, 20)}. An ID has 6 characters, such as 5pnw5j.`,
    );
  }

  return text;
}

/** Reads a revision option: a whole number from 1, or `current` if the option was not sent. */
function parseRevisionOption(text: string | undefined, name = "--revision"): number | "current" {
  if (text === undefined || text === "current") return "current";

  if (!/^[1-9]\d*$/u.test(text) || !Number.isSafeInteger(Number(text))) {
    throw new WrenloCliError(
      "usage",
      `The option ${name} is not valid: use a whole number from 1.`,
    );
  }

  return Number(text);
}

const nameOf = (destination: ConnectedDestination) =>
  `${destination.origin} (${destination.source})`;

/** The details that `save` can set on a new artifact. An option that was not sent is `undefined`. */
export interface NewArtifactDetails {
  title: string | undefined;
  project: string | undefined;
  repository: string | undefined;
  folder: string | undefined;
  tags: string[] | undefined;
}

/** What the `save` command got from its command line. */
export interface SaveInput {
  /** One folder, or one or more files. */
  inputs: string[];
  /** The artifact to save to. With none, the save makes a new artifact. */
  id: string | undefined;
  asPath: string | undefined;
  message: string | undefined;
  key: string | undefined;
  base: string | undefined;
  details: NewArtifactDetails;
}

/**
 * Reads the `--base` option: the number of the revision that a write builds on. Only a
 * number is taken, and not the word `current`. The command that the CLI prints to run again
 * names this option as it was typed: with a word, a second run could build on a newer
 * revision than the first, and a replace would overwrite what another writer saved.
 */
function parseBaseOption(text: string | undefined): number | undefined {
  if (text === undefined) return undefined;

  if (!/^[1-9]\d*$/u.test(text) || !Number.isSafeInteger(Number(text))) {
    throw new WrenloCliError(
      "usage",
      "The option --base is not valid: use the number of a revision. Leave it out to build on the current one.",
    );
  }

  return Number(text);
}

/**
 * Reads the revision that a save builds on: the `--base` option, or the current revision of
 * the artifact. A second run of a save names the base of the first run, so that both are the
 * same request.
 */
async function readSaveBase(
  destination: ConnectedDestination,
  id: string,
  sentBase: number | undefined,
): Promise<number> {
  if (sentBase !== undefined) return sentBase;

  const artifact = (await readJsonFromApi(destination, `/artifacts/${id}`)) as ArtifactSummary;

  return artifact.currentRevision.number;
}

/**
 * Sends a save or a restore to an artifact. An archived or a trashed artifact refuses both:
 * the message then names the command that makes it active again.
 */
async function writeRevision(
  destination: ConnectedDestination,
  id: string,
  write: { path: string; body: { idempotencyKey: string; base: number } },
): Promise<ArtifactWriteReceipt> {
  try {
    const { json } = await writeToApi(destination, {
      method: "POST",
      path: write.path,
      body: write.body,
      pinned: {
        key: write.body.idempotencyKey,
        origin: destination.origin,
        base: String(write.body.base),
      },
    });

    return json as ArtifactWriteReceipt;
  } catch (err) {
    if (
      err instanceof WrenloApiError &&
      (err.code === "artifact_archived" || err.code === "artifact_trashed")
    ) {
      throw new WrenloCliError(
        "refused",
        `${err.message} Ask the user first. Then run: ${cliCommandLine(`details ${id} --status active`)}`,
      );
    }

    throw err;
  }
}

/**
 * Saves files, for `save`. With no `--id` it makes a new artifact. With one, it adds a
 * revision to that artifact. Returns the receipt of the server, with the destination and the
 * idempotency key.
 *
 * It sends nothing if a file is not usable. It does not try again after a conflict with
 * another save: a second try of a replace would overwrite the other writer.
 */
export async function saveArtifact(connect: ConnectDestination, input: SaveInput) {
  const idempotencyKey = idempotencyKeyOf(input.key);
  const sentDetails = Object.entries(input.details).filter(([, value]) => value !== undefined);

  if (input.id !== undefined && sentDetails.length > 0) {
    throw new WrenloCliError(
      "usage",
      `A save to an artifact changes files only: --${sentDetails[0][0] === "tags" ? "tag" : sentDetails[0][0]} is for a new artifact. Change the details with: ${cliCommandLine(`details ${input.id}`)}`,
    );
  }

  if (input.id === undefined && input.base !== undefined) {
    throw new WrenloCliError(
      "usage",
      "The option --base works with --id: a new artifact builds on nothing.",
    );
  }

  const id = input.id === undefined ? undefined : parseArtifactCode(input.id);
  const sentBase = parseBaseOption(input.base);
  const located = await locateSaveFiles(input.inputs, input.asPath);

  // Everything above reads the command line and the disk. Only now is a destination needed.
  const destination = await connect();
  const capabilities = await readCapabilities(destination);
  const collected = await readSaveFiles(located, capabilities);
  const common = {
    destination: nameOf(destination),
    key: idempotencyKey,
    skipped: collected.skipped,
  };

  // In JSON, a line break and a quote sign take two bytes each. So files under the limit of a
  // revision can make a request over the limit of a request. The server would refuse it
  // after the whole upload. The rest of a request is small: 4 KiB is room for it.
  const requestBytes = Buffer.byteLength(JSON.stringify(collected.files));

  if (requestBytes > capabilities.limits.saveRequestBytes - 4096) {
    throw new WrenloCliError(
      "refused",
      `Request is too large: the files make a request of about ${requestBytes} bytes, and the limit is ${capabilities.limits.saveRequestBytes}. Save fewer files at a time.`,
    );
  }

  if (id === undefined) {
    const git = await readGitContext();

    const body = {
      idempotencyKey,
      files: collected.files,
      ...(input.message !== undefined && { message: input.message }),
      ...Object.fromEntries(sentDetails),
      // What git says, unless an option says something else. A project is cut to the limit
      // of the server, by character.
      project:
        input.details.project ??
        Array.from(git.project).slice(0, capabilities.limits.projectCharacters).join(""),
      ...(input.details.repository === undefined &&
        git.repository !== undefined && { repository: git.repository }),
    };

    const { json } = await writeToApi(destination, {
      method: "POST",
      path: "/artifacts",
      body,
      // The project and the repository come from git, in the folder of this run. A second
      // run names them, so that it is the same request from any folder.
      pinned: {
        key: idempotencyKey,
        origin: destination.origin,
        project: body.project,
        ...(input.details.repository === undefined &&
          git.repository !== undefined && { repository: git.repository }),
      },
    });

    return { ...(json as ArtifactWriteReceipt), created: true, ...common };
  }

  const base = await readSaveBase(destination, id, sentBase);

  const receipt = await writeRevision(destination, id, {
    path: `/artifacts/${id}/revisions`,
    body: {
      idempotencyKey,
      base,
      mode: collected.mode,
      files: collected.files,
      ...(input.message !== undefined && { message: input.message }),
    } as { idempotencyKey: string; base: number },
  });

  return { ...receipt, created: false, base, ...common };
}

/** Takes files out of an artifact, as its next revision, for `rm`. */
export async function removeArtifactFiles(
  connect: ConnectDestination,
  input: {
    id: string;
    paths: string[];
    message: string | undefined;
    key: string | undefined;
    base: string | undefined;
  },
) {
  const idempotencyKey = idempotencyKeyOf(input.key);
  const id = parseArtifactCode(input.id);
  const sentBase = parseBaseOption(input.base);
  const destination = await connect();
  const base = await readSaveBase(destination, id, sentBase);

  const receipt = await writeRevision(destination, id, {
    path: `/artifacts/${id}/revisions`,
    body: {
      idempotencyKey,
      base,
      remove: input.paths.map((path) => path.normalize("NFC")),
      ...(input.message !== undefined && { message: input.message }),
    } as { idempotencyKey: string; base: number },
  });

  return { ...receipt, base, destination: nameOf(destination), key: idempotencyKey };
}

/** Lists the files of one revision, for `files`. With no revision: the current one. */
export async function listRevisionFiles(
  connect: ConnectDestination,
  input: { id: string; revision: string | undefined },
): Promise<RevisionSummary> {
  const id = parseArtifactCode(input.id);
  const revision = parseRevisionOption(input.revision);
  const destination = await connect();

  return (await readJsonFromApi(
    destination,
    `/artifacts/${id}/revisions/${revision}`,
  )) as RevisionSummary;
}

/**
 * Reads the text of one file, for `read` and `download`. With no `file`, it is the main
 * file of the revision.
 *
 * It reads the revision first, and then the file by the number of that revision. So the
 * number and the text that it returns are of one revision, also if a save lands in between.
 */
async function readRevisionFile(
  connect: ConnectDestination,
  input: { id: string; file: string | undefined; revision: string | undefined },
) {
  // One connection for the two reads. The first call checks the command line before it.
  let destination: ConnectedDestination | undefined;

  const revision = await listRevisionFiles(async () => {
    destination = await connect();

    return destination;
  }, input);

  if (destination === undefined) throw new Error("The revision was read with no destination.");

  const path = (input.file ?? revision.mainPath).normalize("NFC");
  // Each part is encoded on its own, so that a name such as "report#2.md" is reachable.
  const encodedPath = path
    .split("/")
    .map((part) => encodeURIComponent(part))
    .join("/");

  const response = await readFromApi(
    destination,
    `/artifacts/${revision.id}/revisions/${revision.number}/files/${encodedPath}`,
  );

  // The bytes as they came. `response.text()` takes a byte order mark off the start of a
  // text, and the file would then differ from the file that was saved.
  return {
    id: revision.id,
    revision: revision.number,
    path,
    bytes: Buffer.from(await response.arrayBuffer()),
  };
}

/** Prints the text of one file, for `read`. */
export async function readArtifactFile(
  connect: ConnectDestination,
  input: { id: string; file: string | undefined; revision: string | undefined },
) {
  const { bytes, ...file } = await readRevisionFile(connect, input);

  // `ignoreBOM` keeps a byte order mark in the text, as a save keeps it.
  return { ...file, content: new TextDecoder("utf-8", { ignoreBOM: true }).decode(bytes) };
}

/**
 * Writes one file of an artifact to disk, for `download`. It never overwrites: a file that
 * exists stops the command, and stays as it is.
 */
export async function downloadArtifactFile(
  connect: ConnectDestination,
  input: { id: string; file: string | undefined; revision: string | undefined; output: string },
) {
  const { bytes, ...file } = await readRevisionFile(connect, input);

  try {
    // "wx" fails if the file exists.
    await writeFile(input.output, bytes, { flag: "wx" });
  } catch (err) {
    const exists = (err as NodeJS.ErrnoException).code === "EEXIST";

    throw new WrenloCliError(
      "refused",
      exists
        ? `File exists, and is never overwritten: ${input.output}. Choose a new file with --output.`
        : `File could not be written: ${input.output}`,
    );
  }

  return { ...file, output: input.output, bytes: bytes.byteLength };
}

/** Adds a revision with the files of an older revision, for `restore`. No old revision changes. */
export async function restoreArtifactRevision(
  connect: ConnectDestination,
  input: {
    id: string;
    revision: string;
    message: string | undefined;
    key: string | undefined;
    base: string | undefined;
  },
) {
  const idempotencyKey = idempotencyKeyOf(input.key);
  const id = parseArtifactCode(input.id);
  const revision = parseRevisionOption(input.revision);

  if (revision === "current") {
    throw new WrenloCliError(
      "usage",
      "The option --revision is not valid: name the number of the revision to restore.",
    );
  }

  const sentBase = parseBaseOption(input.base);
  const destination = await connect();
  const base = await readSaveBase(destination, id, sentBase);

  const receipt = await writeRevision(destination, id, {
    path: `/artifacts/${id}/restores`,
    body: {
      idempotencyKey,
      base,
      revision,
      ...(input.message !== undefined && { message: input.message }),
    } as { idempotencyKey: string; base: number },
  });

  return {
    ...receipt,
    restoredFrom: revision,
    base,
    destination: nameOf(destination),
    key: idempotencyKey,
  };
}

/**
 * Lists the revisions and the changes to details of an artifact, newest first, for
 * `history`. The answer holds `next`, a cursor: pass it as `before` for the older items.
 */
export async function readArtifactHistory(
  connect: ConnectDestination,
  input: { id: string; before: string | undefined },
) {
  const id = parseArtifactCode(input.id);
  const query =
    input.before === undefined ? "" : `?${new URLSearchParams({ before: input.before })}`;

  return readJsonFromApi(await connect(), `/artifacts/${id}/history${query}`);
}

/**
 * Shows what changed in a revision, for `diff`. With no `from`, it is compared with the
 * revision before it. With no `file`, the answer lists the files that differ. With one, it
 * holds the changed lines of that file.
 */
export async function readRevisionDiff(
  connect: ConnectDestination,
  input: {
    id: string;
    revision: string | undefined;
    from: string | undefined;
    file: string | undefined;
  },
) {
  const id = parseArtifactCode(input.id);
  const revision = parseRevisionOption(input.revision);
  const from = input.from === undefined ? undefined : parseRevisionOption(input.from, "--from");

  const query = new URLSearchParams({
    ...(from !== undefined && { from: String(from) }),
    ...(input.file !== undefined && { path: input.file.normalize("NFC") }),
  });

  return readJsonFromApi(
    await connect(),
    `/artifacts/${id}/revisions/${revision}/diff${query.size > 0 ? `?${query}` : ""}`,
  );
}

/** The details that `details` can change. An option that was not sent is `undefined`. */
export interface ChangedDetails {
  title: string | undefined;
  project: string | undefined;
  repository: string | undefined;
  folder: string | undefined;
  tags: string[] | undefined;
  status: string | undefined;
}

/**
 * Changes details of an artifact, for `details`: the title, the project, the repository, the
 * folder, the tags, and the status. It makes no revision. With no detail named, it reads the
 * artifact and changes nothing.
 */
export async function changeArtifactDetails(
  connect: ConnectDestination,
  input: { id: string; key: string | undefined; details: ChangedDetails },
) {
  const id = parseArtifactCode(input.id);
  const named = Object.fromEntries(
    Object.entries(input.details).filter(([, value]) => value !== undefined),
  );

  if (Object.keys(named).length === 0) {
    if (input.key !== undefined) {
      throw new WrenloCliError(
        "usage",
        "The option --key works with a change: name a detail to change.",
      );
    }

    return readJsonFromApi(await connect(), `/artifacts/${id}`);
  }

  const idempotencyKey = idempotencyKeyOf(input.key);
  const destination = await connect();

  const { json } = await writeToApi(destination, {
    method: "PATCH",
    path: `/artifacts/${id}`,
    body: { idempotencyKey, ...named },
    pinned: { key: idempotencyKey, origin: destination.origin },
  });

  return { ...(json as ArtifactSummary), destination: nameOf(destination), key: idempotencyKey };
}

/** What `search` got from its command line. An option that was not sent is `undefined`. */
export interface SearchInput {
  /** The words to search for. With none, the command lists artifacts, the newest first. */
  words: string[];
  /** Only the artifacts of the repository of the current folder. */
  here: boolean;
  project: string | undefined;
  repository: string | undefined;
  folder: string | undefined;
  tags: string[] | undefined;
  status: string | undefined;
  page: string | undefined;
}

/**
 * Lists artifacts, for `search`. With words, the server searches them: every word must be in
 * one file, or in the details, of an artifact.
 *
 * `here` filters by the repository of the current folder, as git names it. A folder with no
 * remote is filtered by its project. This is how an agent finds what was saved from the
 * repository that it works in.
 */
export async function searchArtifacts(connect: ConnectDestination, input: SearchInput) {
  if (input.here && (input.project !== undefined || input.repository !== undefined)) {
    throw new WrenloCliError(
      "usage",
      "Choose --here, or name the project or the repository: --here takes both from git.",
    );
  }

  const git = input.here ? await readGitContext() : undefined;
  const repository = git === undefined ? input.repository : git.repository;
  const project = git === undefined || git.repository !== undefined ? input.project : git.project;
  const query = new URLSearchParams();

  if (input.words.length > 0) query.set("q", input.words.join(" "));
  if (repository !== undefined) query.set("repository", repository);
  if (project !== undefined) query.set("project", project);
  if (input.folder !== undefined) query.set("folder", input.folder);
  if (input.status !== undefined) query.set("status", input.status);
  if (input.page !== undefined) query.set("page", input.page);

  for (const tag of input.tags ?? []) query.append("tag", tag);

  return readJsonFromApi(await connect(), `/artifacts${query.size > 0 ? `?${query}` : ""}`);
}
