// Works out which URL /gitbrowse should open, and every fallback it took on
// the way. Order: parse the argument, resolve it against Git (so a bad path
// fails before any prompt), pick the remote, map it to a forge, then choose a
// ref the remote actually has.

import { stat } from "node:fs/promises";
import path from "node:path";
import { type BrowseArgument, type LineRange, parseBrowseArgument } from "./browse-argument.ts";
import type { CommandRunner } from "./command-runner.ts";
import { GitBrowseError } from "./errors.ts";
import { detectForge, type Forge, type WebRef } from "./forges.ts";
import { GitRepository, type TrackedPathKind } from "./git-repository.ts";
import { type BranchRemotes, chooseRemote, type WebRemote } from "./remote-choice.ts";
import { needsSshHostLookup, toWebRepository, type WebRepository } from "./remote-url.ts";
import { lookUpSshHostName } from "./ssh-host.ts";

export interface BrowseRequest {
  runner: CommandRunner;
  /** pi's working directory; paths in the argument are relative to it. */
  cwd: string;
  /** The text after `/gitbrowse`. */
  argument: string;
  /**
   * Asks the user to pick one remote by name. Undefined when there is no UI.
   * Resolves to undefined when the user cancels.
   */
  pickRemote?: (remoteNames: string[]) => Promise<string | undefined>;
}

export type BrowsePlan =
  | {
      kind: "url";
      url: string;
      remoteName: string;
      /** Why this remote: "upstream remote", "only remote", "picked", ... */
      remoteReason: string;
      /** Fallbacks and warnings to show next to the URL. Empty on the happy path. */
      notes: string[];
    }
  | { kind: "cancelled" };

/** What the argument points at, after Git confirmed it exists. */
type BrowseTarget =
  | { page: "home" }
  | { page: "current-branch" }
  | { page: "path"; path: string; pathKind: TrackedPathKind; lines?: LineRange }
  | { page: "commit"; sha: string };

export async function planBrowse(request: BrowseRequest): Promise<BrowsePlan> {
  const argument = parseBrowseArgument(request.argument);
  const repository = await GitRepository.open(request.runner, request.cwd);
  const target = await resolveTarget(repository, argument);

  const branch = await repository.currentBranch();
  const branchRemotes = await repository.branchRemotes(branch);
  const selection = await selectRemote(repository, branchRemotes, request.pickRemote);
  if (!selection) return { kind: "cancelled" };
  const { remote, reason } = selection;

  const webRepository = await webRepositoryFor(remote, request.runner, request.cwd);
  const notes: string[] = [];
  const url = await buildUrl({ repository, target, branch, branchRemotes, remote, webRepository, notes });
  return { kind: "url", url, remoteName: remote.name, remoteReason: reason, notes };
}

async function resolveTarget(repository: GitRepository, argument: BrowseArgument): Promise<BrowseTarget> {
  switch (argument.kind) {
    case "repo-home":
      return { page: "home" };
    case "current-branch":
      return { page: "current-branch" };
    case "file-lines": {
      const found = await findTrackedPath(repository, argument.path);
      if (!found) throw new GitBrowseError(`No tracked file named ${argument.path}.`);
      if (found.pathKind !== "file") throw new GitBrowseError(`${argument.path} is a directory; line numbers need a file.`);
      return { page: "path", path: found.path, pathKind: "file", lines: argument.lines };
    }
    case "path-or-revision": {
      // A path wins over a revision when both match (a file named `main`, for example).
      const found = await findTrackedPath(repository, argument.text);
      if (found) return { page: "path", ...found };
      // Git would read this as an option, so it cannot be a revision here.
      if (argument.text.startsWith("-")) {
        throw new GitBrowseError(`${argument.text} is not a tracked path, and revisions starting with "-" are not supported.`);
      }
      const sha = await repository.resolveCommit(argument.text);
      if (sha) return { page: "commit", sha };
      throw new GitBrowseError(`${argument.text} is neither a tracked path nor a revision Git knows.`);
    }
  }
}

/**
 * The tracked file or directory a typed path names. Throws when the path
 * exists on disk but Git does not track it, so the user is not silently sent
 * to a commit or an error page.
 */
async function findTrackedPath(
  repository: GitRepository,
  userPath: string,
): Promise<{ path: string; pathKind: TrackedPathKind } | undefined> {
  const repositoryPath = await repository.toRepositoryPath(userPath);
  if (repositoryPath === undefined) {
    if (await existsOutsideRepository(userPath, repository)) {
      throw new GitBrowseError(`${userPath} is outside this repository.`);
    }
    return undefined;
  }

  const pathKind = await repository.trackedPathKind(repositoryPath);
  if (pathKind) return { path: repositoryPath, pathKind };
  if (await repository.existsOnDisk(repositoryPath)) {
    throw new GitBrowseError(`${userPath} exists but Git does not track it, so the forge has no page for it.`);
  }
  return undefined;
}

async function existsOutsideRepository(userPath: string, repository: GitRepository): Promise<boolean> {
  try {
    await stat(path.resolve(repository.topLevel, repository.cwdPrefix, userPath));
    return true;
  } catch {
    return false;
  }
}

async function selectRemote(
  repository: GitRepository,
  branchRemotes: BranchRemotes,
  pickRemote: BrowseRequest["pickRemote"],
): Promise<{ remote: WebRemote; reason: string } | undefined> {
  const choice = chooseRemote(await repository.remotes(), branchRemotes);
  if (choice.kind === "chosen") return choice;

  const names = choice.candidates.map((candidate) => candidate.name);
  if (!pickRemote) {
    throw new GitBrowseError(
      `Several remotes and none is the branch's push or upstream remote or origin: ${names.join(", ")}.`,
    );
  }
  const picked = await pickRemote(names);
  const remote = choice.candidates.find((candidate) => candidate.name === picked);
  return remote ? { remote, reason: "picked" } : undefined;
}

async function webRepositoryFor(remote: WebRemote, runner: CommandRunner, cwd: string): Promise<WebRepository> {
  if (!needsSshHostLookup(remote.parsed)) return toWebRepository(remote.parsed);
  const realHost = await lookUpSshHostName(runner, remote.parsed.host, cwd);
  if (!realHost || realHost === "localhost") return toWebRepository(remote.parsed);
  return toWebRepository({ ...remote.parsed, host: realHost });
}

interface UrlContext {
  repository: GitRepository;
  target: BrowseTarget;
  branch: string | undefined;
  branchRemotes: BranchRemotes;
  remote: WebRemote;
  webRepository: WebRepository;
  /** Collects fallbacks; buildUrl appends to it. */
  notes: string[];
}

async function buildUrl(context: UrlContext): Promise<string> {
  const { target, webRepository, notes } = context;
  const home = webRepository.homeUrl;
  if (target.page === "home") return home;

  const forge = detectForge(webRepository.host);
  if (!forge) {
    notes.push(`No known web layout for ${webRepository.host}, so this is the repository home page.`);
    return home;
  }

  switch (target.page) {
    case "commit":
      await warnIfCommitNotOnRemote(context, target.sha);
      return home + forge.commitPath(target.sha);
    case "current-branch": {
      const ref = await refForCurrentBranch(context, "tree");
      return ref ? home + forge.treePath(ref) : home;
    }
    case "path": {
      const ref = (await refForCurrentBranch(context, "path"))!;
      return home + pathUrl(forge, ref, target);
    }
  }
}

function pathUrl(forge: Forge, ref: WebRef, target: Extract<BrowseTarget, { page: "path" }>): string {
  if (target.path === "") return forge.treePath(ref);
  if (target.pathKind === "directory") return forge.directoryPath(ref, target.path);
  return forge.filePath(ref, target.path, target.lines);
}

/**
 * The ref to show for the checked-out state. For the branch tree page,
 * returns undefined when the remote lacks the branch (open the home page).
 * For paths, falls back to the remote's default branch, then `HEAD`.
 */
async function refForCurrentBranch(context: UrlContext, purpose: "tree" | "path"): Promise<WebRef | undefined> {
  const { repository, branch, branchRemotes, remote, notes } = context;

  if (branch === undefined) {
    const sha = await repository.headCommit();
    if (!sha) throw new GitBrowseError("HEAD does not point at a commit.");
    notes.push(`Detached HEAD, so this uses commit ${shortSha(sha)}.`);
    await warnIfCommitNotOnRemote(context, sha);
    return { kind: "commit", sha };
  }

  // The branch may have another name on its upstream remote (`dev` tracking `origin/develop`).
  const upstreamName = branchRemotes.upstreamRemote === remote.name ? await repository.upstreamBranchName(branch) : undefined;
  const remoteBranch = upstreamName ?? branch;
  if (await repository.remoteHasBranch(remote.name, remoteBranch)) {
    return { kind: "branch", name: remoteBranch };
  }

  const missing = `Branch ${branch} is not on ${remote.name} (as of the last fetch)`;
  if (purpose === "tree") {
    notes.push(`${missing}, so this is the repository home page.`);
    return undefined;
  }
  const defaultBranch = await repository.remoteDefaultBranch(remote.name);
  if (defaultBranch) {
    notes.push(`${missing}, so this shows ${defaultBranch}, the remote's default branch.`);
    return { kind: "branch", name: defaultBranch };
  }
  notes.push(`${missing} and its default branch is unknown, so this shows HEAD.`);
  return { kind: "branch", name: "HEAD" };
}

async function warnIfCommitNotOnRemote(context: UrlContext, sha: string): Promise<void> {
  const { repository, remote, notes } = context;
  if (!(await repository.remoteContainsCommit(remote.name, sha))) {
    notes.push(`Commit ${shortSha(sha)} is not on any branch of ${remote.name} (as of the last fetch); the page may not exist yet.`);
  }
}

function shortSha(sha: string): string {
  return sha.slice(0, 10);
}
