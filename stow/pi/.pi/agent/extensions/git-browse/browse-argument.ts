// Parses the text after /gitbrowse into what the user asked for. This step is
// pure: deciding whether a word is a tracked path or a revision needs Git and
// happens later (see browse-plan.ts).

import { GitBrowseError } from "./errors.ts";

/** An inclusive line range, always with start <= end. */
export interface LineRange {
  start: number;
  end: number;
}

export type BrowseArgument =
  /** No argument: the current branch's tree page. */
  | { kind: "current-branch" }
  /** The word `repo`: the repository home page. */
  | { kind: "repo-home" }
  /** `path:N` or `path:N-M`: only a tracked file makes sense here. */
  | { kind: "file-lines"; path: string; lines: LineRange }
  /** Anything else: a tracked path, else a revision. */
  | { kind: "path-or-revision"; text: string };

/** The keyword that opens the repository home page. */
export const REPO_HOME_KEYWORD = "repo";

const LINE_SUFFIX = /^(.+):(\d+)(?:-(\d+))?$/;

export function parseBrowseArgument(raw: string): BrowseArgument {
  const text = stripMatchingQuotes(raw.trim());
  if (text === "") return { kind: "current-branch" };
  if (text === REPO_HOME_KEYWORD) return { kind: "repo-home" };

  const lineMatch = LINE_SUFFIX.exec(text);
  if (lineMatch) {
    const [, path, first, second] = lineMatch;
    return { kind: "file-lines", path: path!, lines: normaliseLineRange(Number(first), Number(second ?? first)) };
  }
  return { kind: "path-or-revision", text };
}

/** Orders the range so `file:20-10` means lines 10 to 20. */
export function normaliseLineRange(first: number, second: number): LineRange {
  if (first < 1 || second < 1) {
    throw new GitBrowseError("Line numbers start at 1.");
  }
  return { start: Math.min(first, second), end: Math.max(first, second) };
}

/**
 * Pi passes the argument text as typed, so a path with spaces may arrive in
 * quotes, as it would in a shell.
 */
function stripMatchingQuotes(text: string): string {
  if (text.length >= 2) {
    const first = text[0];
    if ((first === '"' || first === "'") && text.endsWith(first)) return text.slice(1, -1);
  }
  return text;
}
