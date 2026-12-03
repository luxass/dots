// A small seam over process execution. Production code passes pi.exec through
// it; tests pass a fake or a real child_process runner. Every call takes an
// argument array (never a shell string) and a timeout.

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export interface CommandResult {
  stdout: string;
  stderr: string;
  /** Exit code. 127 when the program could not be started. */
  code: number;
}

export interface CommandOptions {
  cwd: string;
  timeoutMs: number;
}

export type CommandRunner = (
  command: string,
  args: readonly string[],
  options: CommandOptions,
) => Promise<CommandResult>;

/** Git and SSH lookups are local; anything slower than this is stuck. */
export const GIT_TIMEOUT_MS = 10_000;

/** Runs commands through pi's exec API, which spawns without a shell. */
export function createPiCommandRunner(pi: Pick<ExtensionAPI, "exec">): CommandRunner {
  return async (command, args, options) => {
    try {
      const result = await pi.exec(command, [...args], {
        cwd: options.cwd,
        timeout: options.timeoutMs,
      });
      return { stdout: result.stdout, stderr: result.stderr, code: result.code };
    } catch (error) {
      // A missing program (for example no xdg-open) should read as a failed
      // command, not crash the caller.
      return { stdout: "", stderr: error instanceof Error ? error.message : String(error), code: 127 };
    }
  };
}
