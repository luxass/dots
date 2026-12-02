// Read-only Git queries for /gitbrowse. Everything runs through a
// CommandRunner with an argument array and a timeout. Remote-tracking refs from
// the last fetch stand in for the remote: nothing here touches the network.
//
// Values typed by the user never reach Git as a bare argument that could be
// read as an option: paths go after `--`, and revisions starting with `-`
// are rejected.

import { realpath, stat } from "node:fs/promises";
import path from "node:path";
import { type CommandRunner, GIT_TIMEOUT_MS } from "./command-runner.ts";
import { GitBrowseError } from "./errors.ts";
import type { BranchRemotes, ConfiguredRemote } from "./remote-choice.ts";

export type TrackedPathKind = "file" | "directory";

export class GitRepository {
  readonly runner: CommandRunner;
  /** Absolute path of the working tree root, as Git reports it. */
  readonly topLevel: string;
  /** The cwd relative to the root, with a trailing slash (`src/`), or empty at the root. */
  readonly cwdPrefix: string;

  private constructor(runner: CommandRunner, topLevel: string, cwdPrefix: string) {
    this.runner = runner;
    this.topLevel = topLevel;
    this.cwdPrefix = cwdPrefix;
  }

  /** Finds the repository that contains `cwd`. */
  static async open(runner: CommandRunner, cwd: string): Promise<GitRepository> {
    const result = await runGit(runner, cwd, ["rev-parse", "--show-toplevel", "--show-prefix"]);
    if (result.code !== 0) {
      throw new GitBrowseError("Not inside a Git working tree.");
    }
    const [topLevel = "", prefix = ""] = result.stdout.split("\n");
    if (!topLevel) throw new GitBrowseError("Not inside a Git working tree.");
    return new GitRepository(runner, topLevel, prefix);
  }

  /** The checked-out branch, or undefined on a detached HEAD. */
  async currentBranch(): Promise<string | undefined> {
    const ref = await this.output(["symbolic-ref", "--quiet", "HEAD"]);
    return ref?.startsWith("refs/heads/") ? ref.slice("refs/heads/".length) : undefined;
  }

  /** The commit HEAD points at, or undefined on a branch with no commits yet. */
  async headCommit(): Promise<string | undefined> {
    return this.output(["rev-parse", "--verify", "--quiet", "HEAD^{commit}"]);
  }

  async configValue(key: string): Promise<string | undefined> {
    return this.output(["config", "--get", key]);
  }

  async branchRemotes(branch: string | undefined): Promise<BranchRemotes> {
    const branchRemotes: BranchRemotes = {};
    const pushRemote =
      (branch === undefined ? undefined : await this.configValue(`branch.${branch}.pushRemote`)) ??
      (await this.configValue("remote.pushDefault"));
    if (pushRemote) branchRemotes.pushRemote = pushRemote;
    if (branch !== undefined) {
      const upstreamRemote = await this.configValue(`branch.${branch}.remote`);
      // "." means the upstream is another local branch, not a remote.
      if (upstreamRemote && upstreamRemote !== ".") branchRemotes.upstreamRemote = upstreamRemote;
    }
    return branchRemotes;
  }

  /** The branch name on the upstream remote (`branch.<name>.merge`), if set. */
  async upstreamBranchName(branch: string): Promise<string | undefined> {
    const merge = await this.configValue(`branch.${branch}.merge`);
    return merge?.startsWith("refs/heads/") ? merge.slice("refs/heads/".length) : undefined;
  }

  /** Every remote with its fetch URL (after `insteadOf` rewriting). */
  async remotes(): Promise<ConfiguredRemote[]> {
    const names = (await this.output(["remote"]))?.split("\n").filter((name) => name !== "" && !name.startsWith("-")) ?? [];
    const remotes = await Promise.all(
      names.map(async (name) => {
        const url = await this.output(["remote", "get-url", name]);
        return url ? { name, url } : undefined;
      }),
    );
    return remotes.filter((remote): remote is ConfiguredRemote => remote !== undefined);
  }

  /** True when the last fetch saw `branch` on `remote`. */
  async remoteHasBranch(remote: string, branch: string): Promise<boolean> {
    const result = await this.git(["show-ref", "--verify", "--quiet", `refs/remotes/${remote}/${branch}`]);
    return result.code === 0;
  }

  /** The remote's default branch from `refs/remotes/<remote>/HEAD`, if known. */
  async remoteDefaultBranch(remote: string): Promise<string | undefined> {
    const target = await this.output(["symbolic-ref", "--quiet", `refs/remotes/${remote}/HEAD`]);
    const prefix = `refs/remotes/${remote}/`;
    return target?.startsWith(prefix) ? target.slice(prefix.length) : undefined;
  }

  /** True when any of the remote's branches (as last fetched) contains the commit. */
  async remoteContainsCommit(remote: string, sha: string): Promise<boolean> {
    const refs = await this.output(["for-each-ref", "--contains", sha, "--format=%(refname)", `refs/remotes/${remote}/`]);
    if (!refs) return false;
    return refs.split("\n").some((ref) => ref !== "" && ref !== `refs/remotes/${remote}/HEAD`);
  }

  /** Resolves any revision Git understands (SHA, `HEAD~2`, tag) to a full commit SHA. */
  async resolveCommit(revision: string): Promise<string | undefined> {
    assertNotOption(revision, "Revisions");
    return this.output(["rev-parse", "--verify", "--quiet", `${revision}^{commit}`]);
  }

  /**
   * Converts a path typed relative to pi's cwd into a path relative to the
   * repository root. Returns undefined when it points outside the repository.
   */
  async toRepositoryPath(userPath: string): Promise<string | undefined> {
    // Relative paths are joined to Git's own cwd prefix, which already
    // accounts for symlinked directories.
    const relative = path.isAbsolute(userPath)
      ? path.relative(this.topLevel, await realPathIfExists(userPath))
      : path.posix.normalize(`${this.cwdPrefix}${userPath}`);
    const cleaned = relative.split(path.sep).join("/").replace(/\/+$/, "");
    if (cleaned === "." || cleaned === "") return "";
    if (cleaned === ".." || cleaned.startsWith("../") || path.isAbsolute(cleaned)) return undefined;
    return cleaned;
  }

  /** Whether a repository path is a tracked file, a directory with tracked files, or neither. */
  async trackedPathKind(repositoryPath: string): Promise<TrackedPathKind | undefined> {
    if (repositoryPath === "") return "directory";
    // --literal-pathspecs: a name like `*.ts` or `:(glob)x` means that exact file.
    const result = await runGit(this.runner, this.topLevel, ["--literal-pathspecs", "ls-files", "-z", "--full-name", "--", repositoryPath]);
    if (result.code !== 0) return undefined;
    const entries = result.stdout.split("\0");
    if (entries.includes(repositoryPath)) return "file";
    if (entries.some((entry) => entry.startsWith(`${repositoryPath}/`))) return "directory";
    return undefined;
  }

  async existsOnDisk(repositoryPath: string): Promise<boolean> {
    try {
      await stat(path.join(this.topLevel, repositoryPath));
      return true;
    } catch {
      return false;
    }
  }

  private git(args: readonly string[]) {
    return runGit(this.runner, this.topLevel, args);
  }

  /** Trimmed stdout of a successful command, or undefined on failure or empty output. */
  private async output(args: readonly string[]): Promise<string | undefined> {
    const result = await this.git(args);
    if (result.code !== 0) return undefined;
    const text = result.stdout.trim();
    return text === "" ? undefined : text;
  }
}

/** Git reports the real top-level path (`/private/tmp` on macOS), so absolute paths must match it. */
async function realPathIfExists(absolutePath: string): Promise<string> {
  try {
    return await realpath(absolutePath);
  } catch {
    return absolutePath;
  }
}

/** Every Git call goes through here so they share flags and the timeout. */
export function runGit(runner: CommandRunner, cwd: string, args: readonly string[]) {
  // --no-optional-locks: read-only queries must not contend with the user's own Git commands.
  return runner("git", ["--no-optional-locks", ...args], { cwd, timeoutMs: GIT_TIMEOUT_MS });
}

/** Refuses user values that Git or SSH would read as an option. */
export function assertNotOption(value: string, what: string): void {
  if (value.startsWith("-")) {
    throw new GitBrowseError(`${what} that start with "-" are not supported: ${value}`);
  }
}
