// Resolves SSH config aliases. A remote such as `git@github-work:owner/repo`
// uses a `Host github-work` block in ~/.ssh/config; `ssh -G` prints the
// resolved configuration, including the real `hostname`, without connecting.

import { type CommandRunner, GIT_TIMEOUT_MS } from "./command-runner.ts";
import { isPlainHostToken } from "./remote-url.ts";

/**
 * The real host name for an SSH alias, or undefined when SSH cannot tell
 * (no ssh, no matching config, or a value we refuse to pass).
 */
export async function lookUpSshHostName(runner: CommandRunner, alias: string, cwd: string): Promise<string | undefined> {
  // The alias comes from repository config, which a cloned repository could
  // set to something like `-oProxyCommand=...`. Only plain names reach ssh.
  if (!isPlainHostToken(alias)) return undefined;

  const result = await runner("ssh", ["-G", alias], { cwd, timeoutMs: GIT_TIMEOUT_MS });
  if (result.code !== 0) return undefined;
  return parseSshHostName(result.stdout);
}

/** Reads the `hostname` line from `ssh -G` output. */
export function parseSshHostName(output: string): string | undefined {
  for (const line of output.split("\n")) {
    const match = /^hostname\s+(\S+)\s*$/i.exec(line);
    if (match) return match[1]!.toLowerCase();
  }
  return undefined;
}
