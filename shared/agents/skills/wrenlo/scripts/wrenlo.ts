#!/usr/bin/env node
// The entry of the CLI of Wrenlo. It reads the command line, runs one command, prints its
// result as one line of JSON, and picks the exit code.
//
//   node wrenlo.ts save plan.md
//   node wrenlo.ts --help
//
// It needs Node 24 or newer, which runs TypeScript files as they are. It has no dependency.

import { CLI_EXIT_CODES, WrenloCliError } from "./cli-error.ts";
import { parseCommandLine } from "./commands.ts";
import { WrenloApiError } from "./transport.ts";

/** Runs the command of this process. Returns what to print, and on which stream. */
async function runCommandLine(
  words: readonly string[],
): Promise<{ output: string; exitCode: number }> {
  try {
    const parsed = parseCommandLine(words);

    if (parsed.kind === "help") return { output: parsed.text, exitCode: 0 };

    return { output: JSON.stringify(await parsed.command.run(parsed.input)), exitCode: 0 };
  } catch (err) {
    if (err instanceof WrenloCliError) {
      return { output: err.message, exitCode: CLI_EXIT_CODES[err.failure] };
    }

    // The server refused the request. Its message is written for a person, and its code for
    // a program: both are printed.
    if (err instanceof WrenloApiError) {
      return {
        output: `${err.message} (${err.status} ${err.code})`,
        exitCode: CLI_EXIT_CODES.refused,
      };
    }

    // A fault in the CLI. Only the kind of the error is printed: its text can hold a path
    // or a part of a file.
    return {
      output: `The command failed with a fault in the CLI: ${err instanceof Error ? err.name : "an unknown error"}.`,
      exitCode: CLI_EXIT_CODES.refused,
    };
  }
}

if (Number(process.versions.node.split(".")[0]) < 24) {
  console.error(
    `Node is too old: the CLI of Wrenlo needs Node 24 or newer, and this is ${process.versions.node}.`,
  );
  process.exit(CLI_EXIT_CODES.setup);
}

const { output, exitCode } = await runCommandLine(process.argv.slice(2));

if (exitCode === 0) process.stdout.write(`${output}\n`);
else console.error(output);

process.exitCode = exitCode;
