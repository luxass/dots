// How a command of the CLI fails: the kinds of failure, their exit codes, and the text of the
// next command to run. Every other file of the CLI throws a WrenloCliError, so this file
// loads none of them.

import { fileURLToPath } from "node:url";

/**
 * Why a command stopped. An agent reads the exit code to pick its next step.
 *
 * - `refused`: the server refused the request, or a file on disk is not usable. Nothing is unknown.
 * - `usage`: the command line is wrong. Nothing was sent.
 * - `uncertain`: a write was sent, and no answer says if it landed.
 * - `setup`: a destination or a sign-in is needed first.
 */
export type CliFailure = "refused" | "usage" | "uncertain" | "setup";

/** The exit code of each kind of failure. A command that is done exits with 0. */
export const CLI_EXIT_CODES: Record<CliFailure, number> = {
  refused: 1,
  usage: 2,
  uncertain: 3,
  setup: 4,
};

/**
 * A command that stops with a message for the agent. The entry prints the message on
 * standard error and exits with the code of `failure`. A message never holds a token, and
 * never the content of a file.
 */
export class WrenloCliError extends Error {
  readonly failure: CliFailure;

  constructor(failure: CliFailure, message: string) {
    super(message);
    this.name = "WrenloCliError";
    this.failure = failure;
  }
}

/** The path of the entry of the CLI on this machine. A message names it, so that an agent can run the next command as it is printed. */
const CLI_ENTRY = fileURLToPath(new URL("wrenlo.ts", import.meta.url));

/** Returns a command line that runs the CLI, such as `node "/path/wrenlo.ts" login <address>`. */
export function cliCommandLine(rest: string): string {
  return `node "${CLI_ENTRY}" ${rest}`;
}
