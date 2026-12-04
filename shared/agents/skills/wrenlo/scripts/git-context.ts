// What git says about the folder that a command runs in.

import { execFile } from "node:child_process";
import { realpath } from "node:fs/promises";
import { sep } from "node:path";
import { promisify } from "node:util";

const runFile = promisify(execFile);

/** Runs one git command in the current folder. Returns its output, or `undefined` if git fails or is not there. */
async function runGit(args: string[]): Promise<string | undefined> {
  try {
    const { stdout } = await runFile("git", args, { timeout: 2000, maxBuffer: 16 * 1024 });

    return stdout.trim();
  } catch {
    return undefined;
  }
}

/**
 * Returns the root of the project that a command runs in: the top folder of the git
 * repository, or the current folder outside git. Links are resolved, so one project has one
 * path. The choice of a destination is kept for each root.
 */
export async function findProjectRoot(): Promise<string> {
  const topLevel = await runGit(["rev-parse", "--show-toplevel"]);

  return realpath(topLevel === undefined || topLevel === "" ? process.cwd() : topLevel);
}

/** What a new artifact says about where it came from. */
export interface GitContext {
  /** The name of the repository, or of the current folder outside git. */
  project: string;
  /** The address of the remote `origin`, with no user name and no password. */
  repository: string | undefined;
}

// A remote that is a path on this machine: /repos/x.git, ./x, ../x, C:\x, and file://x.
const LOCAL_REMOTE = /^(?:\/|\.{1,2}\/|[a-z]:[\\/]|file:)/iu;

/**
 * Returns the address of a remote with its user name, its password, and its query taken off, or
 * `undefined` for a remote that is a path on this machine. A token in the address of a
 * remote is then never sent. The server brings the address to its stored form.
 */
export function withoutCredentials(sentRemote: string): string | undefined {
  // A query or a fragment is no part of the address of a repository, and can hold a token,
  // as in "https://host/owner/name.git?token=…".
  const [remote] = sentRemote.split(/[?#]/u);

  if (remote === "" || LOCAL_REMOTE.test(remote) || remote.includes("\\")) return undefined;

  // What is before the "@" of the host: in "https://user:token@host/…" and in "git@host:…".
  // The "@" of the host is the last one before the first "/" of the path.
  const scheme = /^[a-z][a-z\d+.-]*:\/\//iu.exec(remote)?.[0] ?? "";
  const rest = remote.slice(scheme.length);
  const pathStart = rest.indexOf("/");
  const host = pathStart === -1 ? rest : rest.slice(0, pathStart);
  const hostAt = host.lastIndexOf("@");

  return hostAt === -1 ? remote : `${scheme}${rest.slice(hostAt + 1)}`;
}

/**
 * Reads the project and the repository of the current folder from git. A new artifact gets
 * them, so that a later search finds what was saved from this repository. Any failure of git
 * gives the name of the current folder and no repository.
 */
export async function readGitContext(): Promise<GitContext> {
  const [topLevel, remote] = await Promise.all([
    runGit(["rev-parse", "--show-toplevel"]),
    runGit(["config", "--local", "--get", "remote.origin.url"]),
  ]);

  const repository = withoutCredentials(remote ?? "");
  // The name of the repository at its host is a better project than the name of a folder,
  // which each checkout can choose.
  const named = repository
    ?.replace(/\/+$/u, "")
    .replace(/\.git$/iu, "")
    .split(/[/:]/u)
    .at(-1);
  const folder = (topLevel === undefined || topLevel === "" ? process.cwd() : topLevel)
    .split(sep)
    .at(-1);

  return { project: named === undefined || named === "" ? (folder ?? "") : named, repository };
}
