// Test seams: a real command runner (for temporary Git repositories) and a
// recording wrapper that can fake individual programs such as ssh.

import { execFile, execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import type { CommandResult, CommandRunner } from "../command-runner.ts";

// A Git hook (such as pre-push running dot lint) sets GIT_DIR, GIT_INDEX_FILE, and
// similar variables. They would point every temporary repository at the outer one.
for (const name of Object.keys(process.env)) {
  if (name.startsWith("GIT_")) delete process.env[name];
}

// Keep the user's Git configuration (insteadOf rules, signing, hooks) out of the tests.
process.env.GIT_CONFIG_GLOBAL = "/dev/null";
process.env.GIT_CONFIG_NOSYSTEM = "1";

/** Runs real programs without a shell, like pi.exec. */
export const realRunner: CommandRunner = (command, args, options) =>
  new Promise<CommandResult>((resolve) => {
    execFile(command, [...args], { cwd: options.cwd, timeout: options.timeoutMs }, (error, stdout, stderr) => {
      const code = error ? (typeof error.code === "number" ? error.code : 127) : 0;
      resolve({ stdout: String(stdout), stderr: String(stderr), code });
    });
  });

export interface RecordedCall {
  command: string;
  args: readonly string[];
}

/**
 * Wraps a runner, records every call, and answers some programs with fakes.
 * Programs without a fake fall through to `fallback`.
 */
export function recordingRunner(
  fakes: Record<string, (args: readonly string[]) => CommandResult> = {},
  fallback: CommandRunner = realRunner,
): { runner: CommandRunner; calls: RecordedCall[] } {
  const calls: RecordedCall[] = [];
  const runner: CommandRunner = async (command, args, options) => {
    calls.push({ command, args });
    const fake = fakes[command];
    return fake ? fake(args) : fallback(command, args, options);
  };
  return { runner, calls };
}

export function ok(stdout = ""): CommandResult {
  return { stdout, stderr: "", code: 0 };
}

export function failed(stderr = "failed", code = 1): CommandResult {
  return { stdout: "", stderr, code };
}

/** A temporary repository with a few commits and a fetched `origin`. */
export interface TestRepository {
  root: string;
  git(...args: string[]): string;
  write(relativePath: string, content?: string): void;
  commit(message: string): string;
  cleanup(): void;
}

export function createTestRepository(): TestRepository {
  // realpath: macOS tmpdir is a symlink, and Git reports the real path.
  const root = realpathSync(mkdtempSync(path.join(tmpdir(), "pi-git-browse-")));
  const git = (...args: string[]) =>
    execFileSync("git", ["-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", ...args], {
      cwd: root,
      encoding: "utf8",
    }).trim();
  const write = (relativePath: string, content = `${relativePath}\n`) => {
    const file = path.join(root, relativePath);
    mkdirSync(path.dirname(file), { recursive: true });
    writeFileSync(file, content);
  };
  const commit = (message: string) => {
    git("add", "--all");
    git("commit", "--quiet", "--allow-empty", "-m", message);
    return git("rev-parse", "HEAD");
  };

  git("init", "--quiet", "--initial-branch=main");
  git("config", "user.name", "Test");
  git("config", "user.email", "test@example.invalid");
  return { root, git, write, commit, cleanup: () => rmSync(root, { recursive: true, force: true }) };
}

/** Points `refs/remotes/<remote>/<branch>` at a commit, as a fetch would. */
export function fakeFetch(repository: TestRepository, remote: string, branch: string, commit = "HEAD"): void {
  repository.git("update-ref", `refs/remotes/${remote}/${branch}`, commit);
}
