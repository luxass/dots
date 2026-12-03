// Web URL layouts of the supported forges. To add a forge, add one entry to
// FORGES: a host test and the five URL shapes. Builders return the part after
// the repository home URL; refs and paths arrive unencoded.

import type { LineRange } from "./browse-argument.ts";
import { encodePathSegments } from "./remote-url.ts";

/** A branch name (as the remote knows it) or a commit SHA. */
export type WebRef = { kind: "branch"; name: string } | { kind: "commit"; sha: string };

export interface Forge {
  name: string;
  matchesHost(host: string): boolean;
  /** The tree page of a branch or commit. */
  treePath(ref: WebRef): string;
  /** A file view, with optional highlighted lines. */
  filePath(ref: WebRef, path: string, lines?: LineRange): string;
  /** A directory view. */
  directoryPath(ref: WebRef, path: string): string;
  /** A commit page. */
  commitPath(sha: string): string;
}

/** The ref as one URL path piece: branch name or SHA, encoded per segment. */
function refSegment(ref: WebRef): string {
  return encodePathSegments(ref.kind === "branch" ? ref.name : ref.sha);
}

/** Builds a line anchor such as `#L10` or `#L10-L20` from a forge's range format. */
function lineAnchor(lines: LineRange | undefined, single: (line: number) => string, range: (start: number, end: number) => string): string {
  if (!lines) return "";
  return lines.start === lines.end ? `#${single(lines.start)}` : `#${range(lines.start, lines.end)}`;
}

const github: Forge = {
  name: "GitHub",
  matchesHost: (host) => host === "github.com" || host.includes("github"),
  treePath: (ref) => `/tree/${refSegment(ref)}`,
  filePath: (ref, path, lines) =>
    `/blob/${refSegment(ref)}/${encodePathSegments(path)}${lineAnchor(lines, (n) => `L${n}`, (a, b) => `L${a}-L${b}`)}`,
  directoryPath: (ref, path) => `/tree/${refSegment(ref)}/${encodePathSegments(path)}`,
  commitPath: (sha) => `/commit/${sha}`,
};

const gitlab: Forge = {
  name: "GitLab",
  matchesHost: (host) => host.includes("gitlab"),
  treePath: (ref) => `/-/tree/${refSegment(ref)}`,
  filePath: (ref, path, lines) =>
    `/-/blob/${refSegment(ref)}/${encodePathSegments(path)}${lineAnchor(lines, (n) => `L${n}`, (a, b) => `L${a}-${b}`)}`,
  directoryPath: (ref, path) => `/-/tree/${refSegment(ref)}/${encodePathSegments(path)}`,
  commitPath: (sha) => `/-/commit/${sha}`,
};

const bitbucket: Forge = {
  name: "Bitbucket",
  matchesHost: (host) => host === "bitbucket.org",
  treePath: (ref) => `/src/${refSegment(ref)}`,
  filePath: (ref, path, lines) =>
    `/src/${refSegment(ref)}/${encodePathSegments(path)}${lineAnchor(lines, (n) => `lines-${n}`, (a, b) => `lines-${a}:${b}`)}`,
  // Bitbucket shows a directory only with a trailing slash.
  directoryPath: (ref, path) => `/src/${refSegment(ref)}/${encodePathSegments(path)}/`,
  commitPath: (sha) => `/commits/${sha}`,
};

const sourcehut: Forge = {
  name: "SourceHut",
  matchesHost: (host) => host === "git.sr.ht",
  treePath: (ref) => `/tree/${refSegment(ref)}`,
  filePath: (ref, path, lines) =>
    `/tree/${refSegment(ref)}/item/${encodePathSegments(path)}${lineAnchor(lines, (n) => `L${n}`, (a, b) => `L${a}-${b}`)}`,
  directoryPath: (ref, path) => `/tree/${refSegment(ref)}/item/${encodePathSegments(path)}`,
  commitPath: (sha) => `/commit/${sha}`,
};

/** Gitea and Forgejo name the ref kind in the URL: `/src/branch/main` or `/src/commit/<sha>`. */
function giteaSourcePrefix(ref: WebRef): string {
  return ref.kind === "branch" ? `/src/branch/${refSegment(ref)}` : `/src/commit/${refSegment(ref)}`;
}

const gitea: Forge = {
  name: "Gitea/Forgejo",
  matchesHost: (host) => host === "codeberg.org" || host.includes("gitea") || host.includes("forgejo"),
  treePath: (ref) => giteaSourcePrefix(ref),
  filePath: (ref, path, lines) =>
    `${giteaSourcePrefix(ref)}/${encodePathSegments(path)}${lineAnchor(lines, (n) => `L${n}`, (a, b) => `L${a}-L${b}`)}`,
  directoryPath: (ref, path) => `${giteaSourcePrefix(ref)}/${encodePathSegments(path)}`,
  commitPath: (sha) => `/commit/${sha}`,
};

/** Checked in order; the first match wins. */
export const FORGES: readonly Forge[] = [github, gitlab, bitbucket, sourcehut, gitea];

export function detectForge(host: string, forges: readonly Forge[] = FORGES): Forge | undefined {
  const normalisedHost = host.toLowerCase();
  return forges.find((forge) => forge.matchesHost(normalisedHost));
}
