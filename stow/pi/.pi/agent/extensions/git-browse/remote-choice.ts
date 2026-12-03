// Picks which remote to open. Pure: Git lookups happen in git-repository.ts and
// asking the user happens in browse-plan.ts.

import { GitBrowseError } from "./errors.ts";
import { type ParsedRemote, parseRemoteUrl } from "./remote-url.ts";

export interface ConfiguredRemote {
  name: string;
  url: string;
}

/** A remote whose URL maps to a web page. */
export interface WebRemote extends ConfiguredRemote {
  parsed: ParsedRemote;
}

/** Remotes the current branch is configured to use, if any. */
export interface BranchRemotes {
  /** `branch.<name>.pushRemote`, else `remote.pushDefault`. */
  pushRemote?: string;
  /** `branch.<name>.remote`. */
  upstreamRemote?: string;
}

export type RemoteChoice =
  | { kind: "chosen"; remote: WebRemote; reason: string }
  /** Several remotes and no rule picks one: the user decides. */
  | { kind: "ask"; candidates: WebRemote[] };

/** Fallback remote name when the branch names none. */
export const DEFAULT_REMOTE_NAME = "origin";

/**
 * Order: push remote, upstream remote, `origin`, then the only remote.
 * Remotes without a web URL (local paths, `file://`) are ignored throughout.
 */
export function chooseRemote(remotes: readonly ConfiguredRemote[], branchRemotes: BranchRemotes): RemoteChoice {
  if (remotes.length === 0) {
    throw new GitBrowseError("This repository has no remotes.");
  }

  const webRemotes: WebRemote[] = [];
  for (const remote of remotes) {
    const parsed = parseRemoteUrl(remote.url);
    if (parsed) webRemotes.push({ ...remote, parsed });
  }
  if (webRemotes.length === 0) {
    throw new GitBrowseError("No remote has a web URL. Local paths and file:// remotes cannot be opened in a browser.");
  }

  const preferences: Array<[name: string | undefined, reason: string]> = [
    [branchRemotes.pushRemote, "push remote"],
    [branchRemotes.upstreamRemote, "upstream remote"],
    [DEFAULT_REMOTE_NAME, "default remote"],
  ];
  for (const [name, reason] of preferences) {
    const match = name === undefined ? undefined : webRemotes.find((remote) => remote.name === name);
    if (match) return { kind: "chosen", remote: match, reason };
  }

  if (webRemotes.length === 1) return { kind: "chosen", remote: webRemotes[0]!, reason: "only remote" };
  return { kind: "ask", candidates: webRemotes };
}
