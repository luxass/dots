// The table of every command of the CLI: its arguments, its options, its help, and what it
// runs. The entry reads a command line with this table, so a command is described in one place.

import { parseArgs } from "node:util";

import {
  changeArtifactDetails,
  checkDestination,
  downloadArtifactFile,
  listRevisionFiles,
  readArtifactFile,
  readArtifactHistory,
  readRevisionDiff,
  removeArtifactFiles,
  restoreArtifactRevision,
  saveArtifact,
  searchArtifacts,
} from "./artifacts.ts";
import { WrenloCliError } from "./cli-error.ts";
import {
  forgetDestination,
  isLocalOrigin,
  listDestinations,
  parseWrenloOrigin,
  saveDestination,
  pickDestination,
} from "./destination.ts";
import { withoutCredentials } from "./git-context.ts";
import { addNote, listNotes, replyToNote } from "./notes.ts";
import { connectDestination, signInThroughBrowser } from "./sign-in.ts";
import { findAgentName } from "./transport.ts";

/** One option of a command, such as `--revision <n>`. */
interface CliOption {
  type: "string" | "boolean";
  /** True for an option that can be sent more than once, such as `--tag`. */
  multiple?: boolean;
  /** One line for `--help`. */
  help: string;
}

/** What a command gets from its command line, after the table checked it. */
export interface CliInput {
  /** The arguments with no name, in order. Their number is checked already. */
  args: string[];
  /** The options that were sent. A text option is text, and a flag is `true`. */
  options: Record<string, string | boolean | string[] | undefined>;
}

/** One command of the CLI. */
export interface CliCommand {
  /** What an agent types, such as `save` or `notes add`. */
  name: string;
  /** One line for the list of commands. */
  summary: string;
  /** The arguments, as the help shows them, such as `<address>`. */
  argsUsage: string;
  /** The fewest and the most arguments with no name. */
  argCount: [fewest: number, most: number];
  options: Record<string, CliOption>;
  /** Runs the command, and returns what the CLI prints as one line of JSON. */
  run(input: CliInput): Promise<unknown>;
}

const ORIGIN_OPTION: Record<string, CliOption> = {
  origin: { type: "string", help: "Use this Wrenlo for one run, in place of the chosen one." },
};

/** The options of a command that writes: a second run with the same key is the same request. */
const WRITE_OPTIONS: Record<string, CliOption> = {
  ...ORIGIN_OPTION,
  key: {
    type: "string",
    help: "The idempotency key of an earlier run. The server stores a write with one key one time.",
  },
};

const REVISION_OPTION: Record<string, CliOption> = {
  revision: { type: "string", help: "The number of a revision. Without it: the current one." },
};

const BASE_OPTION: Record<string, CliOption> = {
  base: {
    type: "string",
    help: "The revision that this write builds on. Without it: the current one, read just before.",
  },
};

/** Returns an option that can be sent more than once, or `undefined` if it was not sent. */
function listOption(input: CliInput, name: string): string[] | undefined {
  const value = input.options[name];

  return Array.isArray(value) ? value : undefined;
}

/** Returns a text option that a command needs. Throws a `usage` failure if it was not sent. */
function neededOption(input: CliInput, name: string): string {
  const value = textOption(input, name);

  if (value === undefined || value === "") {
    throw new WrenloCliError("usage", `The option --${name} is missing.`);
  }

  return value;
}

/**
 * Returns the `--repository` option with any user name, password, and query taken off. A
 * person can paste the address of a remote that holds a token: it is then never sent.
 */
function repositoryOption(input: CliInput): string | undefined {
  const sent = textOption(input, "repository");

  return sent === undefined || sent === "" ? sent : (withoutCredentials(sent) ?? sent);
}

/** Returns a text option, or `undefined` if it was not sent. */
function textOption(input: CliInput, name: string): string | undefined {
  const value = input.options[name];

  return typeof value === "string" ? value : undefined;
}

export const CLI_COMMANDS: CliCommand[] = [
  {
    name: "login",
    summary: "Save a Wrenlo as a destination, and sign in to it.",
    argsUsage: "<address>",
    argCount: [1, 1],
    options: {},
    async run({ args }) {
      const origin = parseWrenloOrigin(args[0], "The address");

      const isLocal = isLocalOrigin(origin);

      // A Wrenlo on this machine has no sign-in. Any other is saved only after the sign-in
      // worked, so that a saved destination is one that answers.
      if (!isLocal) await signInThroughBrowser(origin, { agentName: findAgentName() });

      const { usedBy } = await saveDestination(origin);

      return { ok: true, origin, signIn: isLocal ? "none" : "browser", usedBy };
    },
  },
  {
    name: "logout",
    summary: "Delete the sign-in of a destination on this machine.",
    argsUsage: "<address>",
    argCount: [1, 1],
    options: {
      forget: { type: "boolean", help: "Also take the destination out of the saved ones." },
    },
    run({ args, options }) {
      return forgetDestination(parseWrenloOrigin(args[0], "The address"), {
        forget: options.forget === true,
      });
    },
  },
  {
    name: "use",
    summary: "Pick the destination of this project.",
    argsUsage: "<address>",
    argCount: [1, 1],
    options: {
      default: {
        type: "boolean",
        help: "Pick it for every project that has no choice of its own.",
      },
    },
    run({ args, options }) {
      return pickDestination(parseWrenloOrigin(args[0], "The address"), {
        asDefault: options.default === true,
      });
    },
  },
  {
    name: "instances",
    summary: "List the saved destinations.",
    argsUsage: "",
    argCount: [0, 0],
    options: {},
    run: listDestinations,
  },
  {
    name: "check",
    summary: "Say which destination is used, if it answers, and its limits. It writes nothing.",
    argsUsage: "",
    argCount: [0, 0],
    options: ORIGIN_OPTION,
    async run(input) {
      return checkDestination(await connectDestination(textOption(input, "origin")));
    },
  },
  {
    name: "save",
    summary: "Save files as a new artifact, or to an artifact with --id.",
    argsUsage: "<file or folder> [file ...]",
    argCount: [1, 1000],
    options: {
      id: { type: "string", help: "The artifact to save to. Without it: a new artifact." },
      as: {
        type: "string",
        help: "The path of one file in the artifact, in place of its path on disk.",
      },
      message: { type: "string", help: "A short text that says what changed." },
      title: { type: "string", help: "The title of a new artifact." },
      project: { type: "string", help: "The project of a new artifact. Without it: from git." },
      repository: {
        type: "string",
        help: "The repository of a new artifact. Without it: from git.",
      },
      folder: { type: "string", help: "The folder of a new artifact, such as Reports/2026." },
      tag: { type: "string", multiple: true, help: "A tag of a new artifact." },
      ...BASE_OPTION,
      ...WRITE_OPTIONS,
    },
    run(input) {
      const connect = () => connectDestination(textOption(input, "origin"));

      return saveArtifact(connect, {
        inputs: input.args,
        id: textOption(input, "id"),
        asPath: textOption(input, "as"),
        message: textOption(input, "message"),
        key: textOption(input, "key"),
        base: textOption(input, "base"),
        details: {
          title: textOption(input, "title"),
          project: textOption(input, "project"),
          repository: repositoryOption(input),
          folder: textOption(input, "folder"),
          tags: listOption(input, "tag"),
        },
      });
    },
  },
  {
    name: "rm",
    summary: "Take files out of an artifact, as its next revision.",
    argsUsage: "<code> <path> [path ...]",
    argCount: [2, 1000],
    options: {
      message: { type: "string", help: "A short text that says what changed." },
      ...BASE_OPTION,
      ...WRITE_OPTIONS,
    },
    run(input) {
      const connect = () => connectDestination(textOption(input, "origin"));

      return removeArtifactFiles(connect, {
        id: input.args[0],
        paths: input.args.slice(1),
        message: textOption(input, "message"),
        key: textOption(input, "key"),
        base: textOption(input, "base"),
      });
    },
  },
  {
    name: "files",
    summary: "List the files of a revision.",
    argsUsage: "<code>",
    argCount: [1, 1],
    options: { ...REVISION_OPTION, ...ORIGIN_OPTION },
    run(input) {
      const connect = () => connectDestination(textOption(input, "origin"));

      return listRevisionFiles(connect, {
        id: input.args[0],
        revision: textOption(input, "revision"),
      });
    },
  },
  {
    name: "read",
    summary: "Print the text of one file of an artifact.",
    argsUsage: "<code>",
    argCount: [1, 1],
    options: {
      file: { type: "string", help: "The path of the file. Without it: the main file." },
      ...REVISION_OPTION,
      ...ORIGIN_OPTION,
    },
    run(input) {
      const connect = () => connectDestination(textOption(input, "origin"));

      return readArtifactFile(connect, {
        id: input.args[0],
        file: textOption(input, "file"),
        revision: textOption(input, "revision"),
      });
    },
  },
  {
    name: "download",
    summary: "Write one file of an artifact to disk. It never overwrites a file.",
    argsUsage: "<code> --output <new file>",
    argCount: [1, 1],
    options: {
      output: { type: "string", help: "The file to write. It must not exist." },
      file: { type: "string", help: "The path of the file. Without it: the main file." },
      ...REVISION_OPTION,
      ...ORIGIN_OPTION,
    },
    run(input) {
      // Checked before the destination, so that a wrong command line never waits for a sign-in.
      const output = neededOption(input, "output");
      const connect = () => connectDestination(textOption(input, "origin"));

      return downloadArtifactFile(connect, {
        id: input.args[0],
        file: textOption(input, "file"),
        revision: textOption(input, "revision"),
        output,
      });
    },
  },
  {
    name: "restore",
    summary: "Add a revision with the files of an older revision.",
    argsUsage: "<code> --revision <n>",
    argCount: [1, 1],
    options: {
      revision: { type: "string", help: "The number of the revision whose files come back." },
      message: { type: "string", help: "A short text that says why." },
      ...BASE_OPTION,
      ...WRITE_OPTIONS,
    },
    run(input) {
      const revision = neededOption(input, "revision");
      const connect = () => connectDestination(textOption(input, "origin"));

      return restoreArtifactRevision(connect, {
        id: input.args[0],
        revision,
        message: textOption(input, "message"),
        key: textOption(input, "key"),
        base: textOption(input, "base"),
      });
    },
  },
  {
    name: "history",
    summary: "List the revisions and the changes to details of an artifact, newest first.",
    argsUsage: "<code>",
    argCount: [1, 1],
    options: {
      before: {
        type: "string",
        help: "The value of next of an earlier answer, for the older items.",
      },
      ...ORIGIN_OPTION,
    },
    run(input) {
      const connect = () => connectDestination(textOption(input, "origin"));

      return readArtifactHistory(connect, {
        id: input.args[0],
        before: textOption(input, "before"),
      });
    },
  },
  {
    name: "diff",
    summary: "Show what changed in a revision: the files, or with --file the lines of one file.",
    argsUsage: "<code>",
    argCount: [1, 1],
    options: {
      ...REVISION_OPTION,
      from: { type: "string", help: "The revision to compare with. Without it: the one before." },
      file: { type: "string", help: "The path of one file, for its changed lines." },
      ...ORIGIN_OPTION,
    },
    run(input) {
      const connect = () => connectDestination(textOption(input, "origin"));

      return readRevisionDiff(connect, {
        id: input.args[0],
        revision: textOption(input, "revision"),
        from: textOption(input, "from"),
        file: textOption(input, "file"),
      });
    },
  },
  {
    name: "details",
    summary: "Change the details of an artifact. With no option: print the artifact.",
    argsUsage: "<code>",
    argCount: [1, 1],
    options: {
      title: { type: "string", help: "The new title." },
      project: { type: "string", help: 'The new project. "" takes it away.' },
      repository: { type: "string", help: 'The new repository. "" takes it away.' },
      folder: {
        type: "string",
        help: 'The new folder, such as Reports/2026. "" takes it out of its folder.',
      },
      tag: {
        type: "string",
        multiple: true,
        help: "A tag. The tags that are sent replace all tags.",
      },
      "no-tags": { type: "boolean", help: "Take all tags away." },
      status: { type: "string", help: "active, archived, or trashed." },
      ...WRITE_OPTIONS,
    },
    run(input) {
      const tags = listOption(input, "tag");

      if (tags !== undefined && input.options["no-tags"] === true) {
        throw new WrenloCliError("usage", "Choose --tag or --no-tags, not both.");
      }

      const connect = () => connectDestination(textOption(input, "origin"));

      return changeArtifactDetails(connect, {
        id: input.args[0],
        key: textOption(input, "key"),
        details: {
          title: textOption(input, "title"),
          project: textOption(input, "project"),
          repository: repositoryOption(input),
          folder: textOption(input, "folder"),
          tags: input.options["no-tags"] === true ? [] : tags,
          status: textOption(input, "status"),
        },
      });
    },
  },
  {
    name: "search",
    summary: "List artifacts, the newest first. With words: search their files and details.",
    argsUsage: "[word ...]",
    argCount: [0, 100],
    options: {
      here: {
        type: "boolean",
        help: "Only the artifacts of the repository of the current folder.",
      },
      project: { type: "string", help: "Only the artifacts of this project." },
      repository: { type: "string", help: "Only the artifacts of this repository." },
      folder: { type: "string", help: "Only the artifacts in this folder, and under it." },
      tag: { type: "string", multiple: true, help: "Only the artifacts with this tag." },
      status: { type: "string", help: "active, archived, or trashed. Without it: active." },
      page: { type: "string", help: "The page of the list, from 1." },
      ...ORIGIN_OPTION,
    },
    run(input) {
      const connect = () => connectDestination(textOption(input, "origin"));

      return searchArtifacts(connect, {
        words: input.args,
        here: input.options.here === true,
        project: textOption(input, "project"),
        repository: repositoryOption(input),
        folder: textOption(input, "folder"),
        tags: listOption(input, "tag"),
        status: textOption(input, "status"),
        page: textOption(input, "page"),
      });
    },
  },
  {
    name: "notes list",
    summary: "List the notes of an artifact, with their replies.",
    argsUsage: "<code>",
    argCount: [1, 1],
    options: {
      state: { type: "string", help: "open or resolved. Without it: open." },
      page: { type: "string", help: "The page of the list, from 1." },
      ...ORIGIN_OPTION,
    },
    run(input) {
      const connect = () => connectDestination(textOption(input, "origin"));

      return listNotes(connect, {
        id: input.args[0],
        state: textOption(input, "state"),
        page: textOption(input, "page"),
      });
    },
  },
  {
    name: "notes add",
    summary: "Write a note on one file of one revision.",
    argsUsage: "<code> --revision <n> --file <path> --body <text>",
    argCount: [1, 1],
    options: {
      revision: { type: "string", help: "The number of the revision that you read." },
      file: { type: "string", help: "The path of the file that the note is about." },
      body: { type: "string", help: "The text of the note." },
      lines: { type: "string", help: "The lines that the note is about, such as 13 or 13-18." },
      quote: { type: "string", help: "A passage of the file that the note is about." },
      ...WRITE_OPTIONS,
    },
    run(input) {
      const revision = neededOption(input, "revision");
      const file = neededOption(input, "file");
      const body = neededOption(input, "body");
      const connect = () => connectDestination(textOption(input, "origin"));

      return addNote(connect, {
        id: input.args[0],
        revision,
        file,
        body,
        lines: textOption(input, "lines"),
        quote: textOption(input, "quote"),
        key: textOption(input, "key"),
      });
    },
  },
  ...(["reply", "resolve", "reopen"] as const).map((kind): CliCommand => ({
    name: `notes ${kind}`,
    summary: {
      reply: "Reply to a note.",
      resolve: "Resolve a note. A text is optional.",
      reopen: "Open a resolved note again. A text is optional.",
    }[kind],
    argsUsage: kind === "reply" ? "<note> --body <text>" : "<note>",
    argCount: [1, 1],
    options: {
      body: { type: "string", help: "The text of the entry." },
      ...WRITE_OPTIONS,
    },
    run(input) {
      // Checked before the destination, so that a wrong command line never waits for a sign-in.
      if (kind === "reply") neededOption(input, "body");

      const connect = () => connectDestination(textOption(input, "origin"));

      return replyToNote(connect, {
        noteId: input.args[0],
        kind,
        body: textOption(input, "body"),
        key: textOption(input, "key"),
      });
    },
  })),
];

/** A command line after the table read it: a command to run, or a help text to print. */
export type ParsedCommandLine =
  | { kind: "run"; command: CliCommand; input: CliInput }
  | { kind: "help"; text: string };

function usageLine(command: CliCommand): string {
  return `node wrenlo.ts ${command.name} ${command.argsUsage}`.trimEnd();
}

/** Returns the help of one command: its usage line, and one line for each option. */
export function commandHelp(command: CliCommand): string {
  const optionLines = Object.entries(command.options).map(([name, option]) => {
    const flag = option.type === "string" ? `--${name} <value>` : `--${name}`;

    return `  ${flag.padEnd(22)} ${option.help}${option.multiple ? " Can be sent more than once." : ""}`;
  });

  return [
    command.summary,
    "",
    `Usage: ${usageLine(command)}${optionLines.length > 0 ? " [options]" : ""}`,
    ...(optionLines.length > 0 ? ["", "Options:", ...optionLines] : []),
  ].join("\n");
}

/** Returns the help of the CLI: one line for each command. */
export function generalHelp(commands: readonly CliCommand[] = CLI_COMMANDS): string {
  return [
    "Usage: node wrenlo.ts <command> [arguments] [options]",
    "",
    "Commands:",
    ...commands.map((command) => `  ${command.name.padEnd(14)} ${command.summary}`),
    "",
    "Run a command with --help for its arguments and options.",
    "On success, a command prints one line of JSON. Exit codes: 0 done, 1 refused, 2 the command line is wrong, 3 not sure if a write landed, 4 a destination or a sign-in is needed.",
  ].join("\n");
}

/**
 * Reads a command line with the table. `words` are the words after `wrenlo.ts`. Throws a
 * `usage` failure for a command that is not known, an option that the command does not
 * have, or a wrong number of arguments. It sends nothing and reads no settings, so a wrong
 * command line never waits for a sign-in.
 */
export function parseCommandLine(
  words: readonly string[],
  commands: readonly CliCommand[] = CLI_COMMANDS,
): ParsedCommandLine {
  const [first, second] = words;

  if (first === undefined || first === "--help" || first === "-h") {
    return { kind: "help", text: generalHelp(commands) };
  }

  // A name of two words, such as "notes add", is tried before a name of one word.
  const twoWords = commands.find((command) => command.name === `${first} ${second}`);
  const command = twoWords ?? commands.find((candidate) => candidate.name === first);

  if (command === undefined) {
    throw new WrenloCliError(
      "usage",
      `Command is not known: ${first}. The commands are ${commands.map((known) => known.name).join(", ")}.`,
    );
  }

  const wrong = (problem: string) =>
    new WrenloCliError(
      "usage",
      `${problem}\nUsage: ${usageLine(command)}\nRun it with --help for its options.`,
    );

  let parsed;

  try {
    parsed = parseArgs({
      args: words.slice(twoWords === undefined ? 1 : 2),
      options: { ...command.options, help: { type: "boolean", short: "h" } },
      allowPositionals: true,
      strict: true,
    });
  } catch (err) {
    // The text of Node names the option and not its value, such as "Unknown option '--x'".
    throw wrong(`Command line is not valid: ${(err as Error).message.split(". ")[0]}.`);
  }

  if (parsed.values.help === true) return { kind: "help", text: commandHelp(command) };

  const [fewest, most] = command.argCount;

  if (parsed.positionals.length < fewest || parsed.positionals.length > most) {
    const expected = fewest === most ? `${fewest}` : `${fewest} to ${most}`;

    throw wrong(
      `Command line is not valid: ${command.name} takes ${expected} argument${most === 1 ? "" : "s"}, and got ${parsed.positionals.length}.`,
    );
  }

  return { kind: "run", command, input: { args: parsed.positionals, options: parsed.values } };
}
