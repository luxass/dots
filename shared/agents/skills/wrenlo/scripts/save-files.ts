// The files of a save: reads files and folders from disk, gives each file its path in the
// artifact, and checks them against the limits of the destination. Nothing is sent from
// here, so a file that is not usable stops a save before any request.

import type { WrenloCapabilities } from "./artifacts.ts";

import { lstat, open, readdir } from "node:fs/promises";
import { isAbsolute, join, relative, resolve, sep } from "node:path";

import { WrenloCliError } from "./cli-error.ts";

/** One file as a save sends it. */
export interface SaveFile {
  /** The path in the artifact: forward slashes, in Unicode NFC. */
  path: string;
  content: string;
}

/** What a save sends, as read from disk. */
export interface CollectedFiles {
  /**
   * `replace` for one folder: the folder is the whole artifact, and a file that is not in it
   * goes away. `merge` for one or more files: the other files of the artifact stay.
   */
  mode: "merge" | "replace";
  files: SaveFile[];
  /** What a folder holds and a save leaves out: hidden entries, `node_modules`, and links. */
  skipped: string[];
}

const stop = (message: string) => new WrenloCliError("refused", message);

/** Returns the path of a file in the artifact, from its path on disk under `root`. */
function artifactPathOf(root: string, filePath: string): string {
  return relative(root, filePath).split(sep).join("/").normalize("NFC");
}

/** Reads one file as text. Throws if it is not a regular file, is too large, is empty, or is not UTF-8. */
async function readSaveFile(filePath: string, limitBytes: number): Promise<string> {
  let handle;

  try {
    handle = await open(filePath, "r");
  } catch {
    throw stop(`File could not be read: ${filePath}`);
  }

  try {
    if (!(await handle.stat()).isFile()) throw stop(`File is not a regular file: ${filePath}`);

    // One byte more than the limit, so that a file over the limit is seen and not read whole.
    const buffer = Buffer.alloc(limitBytes + 1);
    const { bytesRead } = await handle.read(buffer, 0, buffer.length, 0);

    if (bytesRead > limitBytes) {
      throw stop(`File is too large: ${filePath} has more than ${limitBytes} bytes.`);
    }

    if (bytesRead === 0) throw stop(`File is empty: ${filePath}`);

    try {
      // `fatal` refuses a byte that is not UTF-8. Without it, the byte becomes another
      // character, and the saved file differs from the file on disk.
      return new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(
        buffer.subarray(0, bytesRead),
      );
    } catch {
      throw stop(`File is not text in UTF-8: ${filePath}`);
    }
  } finally {
    await handle.close();
  }
}

/**
 * Lists the files under a folder, with its sub-folders. Returns them with what was left out:
 * hidden entries, `node_modules`, links, and everything under any of them.
 */
async function listFolder(folder: string): Promise<{ filePaths: string[]; skipped: string[] }> {
  let entries;

  try {
    entries = await readdir(folder, { withFileTypes: true, recursive: true });
  } catch {
    throw stop(`Folder could not be read: ${folder}`);
  }

  const listed = entries.map((entry) => ({
    entry,
    parts: relative(folder, join(entry.parentPath, entry.name)).split(sep),
  }));

  // A link is never followed, and Node lists what is under a link to a folder. So the links
  // are found first, and then every entry under one of them is left out with it. A link can
  // point at a file anywhere on the machine, such as a key.
  const links = new Set(
    listed.filter(({ entry }) => entry.isSymbolicLink()).map(({ parts }) => parts.join("/")),
  );

  const filePaths: string[] = [];
  const skipped = new Set<string>();

  for (const { entry, parts } of listed) {
    // The first part of the path that is left out: a hidden entry, node_modules, or a link.
    const leftOutAt = parts.findIndex(
      (part, index) =>
        part.startsWith(".") ||
        part === "node_modules" ||
        links.has(parts.slice(0, index + 1).join("/")),
    );

    if (leftOutAt !== -1) skipped.add(parts.slice(0, leftOutAt + 1).join("/"));
    else if (entry.isFile()) filePaths.push(join(entry.parentPath, entry.name));
  }

  return { filePaths: filePaths.toSorted(), skipped: [...skipped].toSorted() };
}

/**
 * Throws if a file or a folder of the command line is a link, or is reached through a link
 * that is under the current folder. A link is never followed: it can point at any file of
 * the machine, and the person who typed its name may not know where.
 */
async function refuseLink(input: string): Promise<void> {
  const absolute = resolve(input);
  const fromHere = relative(process.cwd(), absolute);
  const isUnderHere = fromHere !== "" && !fromHere.startsWith("..") && !isAbsolute(fromHere);

  // Under the current folder, each folder on the way is checked too. Outside it, only the
  // entry itself: a system can have a link high in a path, as /tmp is on macOS.
  const toCheck = isUnderHere
    ? fromHere
        .split(sep)
        .map((unused, index, parts) => join(process.cwd(), ...parts.slice(0, index + 1)))
    : [absolute];

  const stats = await Promise.all(
    toCheck.map(async (entryPath) => {
      try {
        return await lstat(entryPath);
      } catch {
        throw stop(`File could not be found: ${input}`);
      }
    }),
  );

  if (stats.some((entry) => entry.isSymbolicLink())) {
    throw stop(
      `File is a link, or is reached through one: ${input}. A link is not followed. Name the real file or folder.`,
    );
  }
}

/** The files of a save as they are on disk, before any is read. */
export interface LocatedFiles {
  mode: "merge" | "replace";
  /** Each file with its path on disk, and its path in the artifact. */
  files: { filePath: string; path: string }[];
  skipped: string[];
}

/**
 * Finds what a save sends, on disk alone. `inputs` are the paths of the command line: one
 * folder, or one or more files. `asPath` is the `--as` option, for one file.
 *
 * It sends nothing and needs no destination. So a wrong command line stops here, with a
 * `usage` failure, before a command asks for a sign-in.
 */
export async function locateSaveFiles(
  inputs: readonly string[],
  asPath: string | undefined,
): Promise<LocatedFiles> {
  await Promise.all(inputs.map((input) => refuseLink(input)));

  const inputStats = await Promise.all(inputs.map((input) => lstat(input)));
  const isOneFolder = inputs.length === 1 && inputStats[0].isDirectory();

  if (!isOneFolder && inputStats.some((entry) => entry.isDirectory())) {
    throw new WrenloCliError(
      "usage",
      "A folder is saved alone: it is the whole artifact. Pass one folder, or one or more files.",
    );
  }

  if (asPath !== undefined && (isOneFolder || inputs.length !== 1)) {
    throw new WrenloCliError(
      "usage",
      "The option --as works with one file: pass one file, or drop --as.",
    );
  }

  if (isOneFolder) {
    const folder = resolve(inputs[0]);
    const listed = await listFolder(folder);

    if (listed.filePaths.length === 0) throw stop(`Folder has no files to save: ${inputs[0]}`);

    return {
      mode: "replace",
      files: listed.filePaths.map((filePath) => ({
        filePath,
        path: artifactPathOf(folder, filePath),
      })),
      skipped: listed.skipped,
    };
  }

  return {
    mode: "merge",
    skipped: [],
    files: inputs.map((input) => {
      const filePath = resolve(input);
      const path = asPath ?? artifactPathOf(process.cwd(), filePath);

      // A file outside the current folder has no path in the artifact.
      if (path.startsWith("../") || isAbsolute(path)) {
        throw stop(
          `File is outside the current folder: ${input}. Run the command from the folder of the artifact, or give one file a path with --as.`,
        );
      }

      return { filePath, path: path.normalize("NFC") };
    }),
  };
}

/**
 * Reads the located files of a save, and checks them against the limits of the destination.
 *
 * Throws a `refused` failure for anything that the server would refuse: a format that the
 * destination does not list, too many files, a file or a total that is too large, an empty
 * file, and text that is not UTF-8. The limits come from `capabilities`.
 */
export async function readSaveFiles(
  { mode, files: located, skipped }: LocatedFiles,
  capabilities: WrenloCapabilities,
): Promise<CollectedFiles> {
  const { limits } = capabilities;

  const extensions = Object.values(capabilities.formats).flat();
  const unsupported = located.filter(
    ({ path }) => !extensions.includes(path.slice(path.lastIndexOf(".") + 1).toLowerCase()),
  );

  if (unsupported.length > 0) {
    throw stop(
      `File type is not supported: ${unsupported.map(({ path }) => path).join(", ")}. This Wrenlo takes ${extensions.map((extension) => `.${extension}`).join(", ")}.`,
    );
  }

  if (located.length > limits.files) {
    throw stop(
      `Too many files: a revision has at most ${limits.files}, and this save has ${located.length}.`,
    );
  }

  const files = await Promise.all(
    located.map(async ({ filePath, path }) => ({
      path,
      content: await readSaveFile(filePath, limits.fileBytes),
    })),
  );

  const totalBytes = files.reduce((sum, file) => sum + Buffer.byteLength(file.content), 0);

  if (totalBytes > limits.artifactBytes) {
    throw stop(
      `Files are too large together: a revision has at most ${limits.artifactBytes} bytes, and this save has ${totalBytes}.`,
    );
  }

  return { mode, files, skipped };
}
