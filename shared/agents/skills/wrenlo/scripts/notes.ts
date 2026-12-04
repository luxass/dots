// The commands that work on notes: a note is a text about one file of one revision of an
// artifact, and a reply is an entry under a note.

import type { Note } from "../../../src/lib/note/conversation.ts";
import type { ConnectDestination } from "./sign-in.ts";

import { parseArtifactCode } from "./artifacts.ts";
import { WrenloCliError } from "./cli-error.ts";
import { idempotencyKeyOf, readJsonFromApi, writeToApi } from "./transport.ts";

// The ID of a note has the shape of the ID of an artifact.
const NOTE_CODE = /^[23456789abcdefghjkmnpqrstuvwxyz]{6}$/u;

/** Lists the notes of an artifact that are open, or that are resolved, with their replies, for `notes list`. */
export async function listNotes(
  connect: ConnectDestination,
  input: { id: string; state: string | undefined; page: string | undefined },
) {
  const id = parseArtifactCode(input.id);

  const query = new URLSearchParams({
    ...(input.state !== undefined && { state: input.state }),
    ...(input.page !== undefined && { page: input.page }),
  });

  return readJsonFromApi(
    await connect(),
    `/artifacts/${id}/notes${query.size > 0 ? `?${query}` : ""}`,
  );
}

/** Reads the `--lines` option: one line, such as `13`, or a range, such as `13-18`. */
function parseLinesOption(text: string): { start: number; end: number } {
  const match = /^([1-9]\d*)(?:-([1-9]\d*))?$/u.exec(text);
  const start = Number(match?.[1]);
  const end = match?.[2] === undefined ? start : Number(match[2]);

  if (match === null || start > end) {
    throw new WrenloCliError(
      "usage",
      "The option --lines is not valid: use one line, such as 13, or a range, such as 13-18.",
    );
  }

  return { start, end };
}

/** What `notes add` got from its command line. */
export interface NewNoteInput {
  id: string;
  /** The revision that the writer of the note read. It has no default, on purpose. */
  revision: string;
  /** The path of the file that the note is about. It has no default. */
  file: string;
  body: string;
  lines: string | undefined;
  quote: string | undefined;
  key: string | undefined;
}

/**
 * Writes a note on one file of one revision, for `notes add`. The note can point at lines,
 * or hold a quoted passage, or neither.
 *
 * The revision and the file are needed. A default of "the current revision" would put a note
 * on a text that its writer never read, when a save lands just before the note.
 */
export async function addNote(connect: ConnectDestination, input: NewNoteInput) {
  const id = parseArtifactCode(input.id);

  if (!/^[1-9]\d*$/u.test(input.revision)) {
    throw new WrenloCliError(
      "usage",
      "The option --revision is not valid: use the number of the revision that you read.",
    );
  }

  if (input.lines !== undefined && input.quote !== undefined) {
    throw new WrenloCliError(
      "usage",
      "Choose --lines or --quote, not both: for lines, the server makes the quote.",
    );
  }

  // Read from the command line before the destination is asked for.
  const lines = input.lines === undefined ? undefined : parseLinesOption(input.lines);
  const idempotencyKey = idempotencyKeyOf(input.key);

  const destination = await connect();

  const { json } = await writeToApi(destination, {
    method: "POST",
    path: `/artifacts/${id}/notes`,
    body: {
      idempotencyKey,
      revision: Number(input.revision),
      path: input.file.normalize("NFC"),
      body: input.body,
      ...(lines !== undefined && { lines }),
      ...(input.quote !== undefined && { quote: input.quote }),
    },
    pinned: { key: idempotencyKey, origin: destination.origin },
  });

  return { ...(json as Note), key: idempotencyKey };
}

/**
 * Adds an entry under a note, for `notes reply`, `notes resolve`, and `notes reopen`.
 * Returns the whole note after it, with every reply and its state.
 *
 * `stored` says if this request made an entry. A resolve or a reopen with no text that
 * changes nothing writes nothing.
 */
export async function replyToNote(
  connect: ConnectDestination,
  input: {
    noteId: string;
    kind: "reply" | "resolve" | "reopen";
    body: string | undefined;
    key: string | undefined;
  },
) {
  if (!NOTE_CODE.test(input.noteId)) {
    throw new WrenloCliError(
      "usage",
      `Note ID is not valid: ${input.noteId.slice(0, 20)}. An ID has 6 characters, such as k7m2xq.`,
    );
  }

  if (input.kind === "reply" && (input.body === undefined || input.body.trim() === "")) {
    throw new WrenloCliError("usage", "The option --body is missing: a reply needs a text.");
  }

  const idempotencyKey = idempotencyKeyOf(input.key);

  const destination = await connect();

  const { status, json } = await writeToApi(destination, {
    method: "POST",
    path: `/notes/${input.noteId}/replies`,
    body: {
      idempotencyKey,
      kind: input.kind,
      ...(input.body !== undefined && { body: input.body }),
    },
    pinned: { key: idempotencyKey, origin: destination.origin },
  });

  // 201 for a request that made an entry, and 200 for one that changed nothing.
  return { ...(json as Note), stored: status === 201, key: idempotencyKey };
}
