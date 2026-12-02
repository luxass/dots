// Tab completion for /gitbrowse: the `repo` keyword and tracked paths, one
// directory level at a time, like a shell. The tracked-file list is cached for
// a few seconds because pi asks again on every keystroke.

import type { AutocompleteItem } from "@earendil-works/pi-tui";
import { REPO_HOME_KEYWORD } from "./browse-argument.ts";
import type { CommandRunner } from "./command-runner.ts";
import { runGit } from "./git-repository.ts";

/** Long enough to cover one burst of typing, short enough to notice new files. */
export const TRACKED_FILES_CACHE_MS = 5_000;
export const MAX_COMPLETIONS = 50;

export interface TrackedPathCompleterOptions {
  runner: CommandRunner;
  cacheMs?: number;
  limit?: number;
  /** Clock seam for tests. */
  now?: () => number;
}

interface CachedFileList {
  files: readonly string[];
  expiresAt: number;
}

export class TrackedPathCompleter {
  private readonly runner: CommandRunner;
  private readonly cacheMs: number;
  private readonly limit: number;
  private readonly now: () => number;
  private readonly cache = new Map<string, CachedFileList>();
  /** One `git ls-files` per cwd at a time, even when keystrokes overlap. */
  private readonly pending = new Map<string, Promise<readonly string[]>>();

  constructor(options: TrackedPathCompleterOptions) {
    this.runner = options.runner;
    this.cacheMs = options.cacheMs ?? TRACKED_FILES_CACHE_MS;
    this.limit = options.limit ?? MAX_COMPLETIONS;
    this.now = options.now ?? Date.now;
  }

  async complete(cwd: string, prefix: string): Promise<AutocompleteItem[] | null> {
    const files = await this.trackedFiles(cwd);
    const items = completeArgument(files, prefix, this.limit);
    return items.length > 0 ? items : null;
  }

  private async trackedFiles(cwd: string): Promise<readonly string[]> {
    const cached = this.cache.get(cwd);
    if (cached && cached.expiresAt > this.now()) return cached.files;

    let request = this.pending.get(cwd);
    if (!request) {
      request = listTrackedFiles(this.runner, cwd).finally(() => this.pending.delete(cwd));
      this.pending.set(cwd, request);
    }
    const files = await request;
    this.cache.set(cwd, { files, expiresAt: this.now() + this.cacheMs });
    return files;
  }
}

/** Tracked files under `cwd`, relative to it. Empty outside a repository. */
async function listTrackedFiles(runner: CommandRunner, cwd: string): Promise<readonly string[]> {
  const result = await runGit(runner, cwd, ["ls-files", "-z"]);
  if (result.code !== 0) return [];
  return result.stdout.split("\0").filter((file) => file !== "");
}

/**
 * Completion items for the typed argument: `repo` when it matches, then the
 * entries directly inside the typed directory, directories first.
 */
export function completeArgument(files: readonly string[], prefix: string, limit: number = MAX_COMPLETIONS): AutocompleteItem[] {
  const items: AutocompleteItem[] = [];
  if (REPO_HOME_KEYWORD.startsWith(prefix)) {
    items.push({ value: REPO_HOME_KEYWORD, label: REPO_HOME_KEYWORD, description: "repository home page" });
  }
  return [...items, ...completeTrackedPath(files, prefix)].slice(0, limit);
}

/** Entries one level below the directory part of `prefix` that start with the rest of it. */
export function completeTrackedPath(files: readonly string[], prefix: string): AutocompleteItem[] {
  // `./src/` should complete like `src/` but keep what the user typed.
  const dotSlash = prefix.startsWith("./") ? "./" : "";
  const typed = prefix.slice(dotSlash.length);
  const slash = typed.lastIndexOf("/");
  const directory = typed.slice(0, slash + 1);
  const partialName = typed.slice(slash + 1);

  const directories = new Set<string>();
  const regularFiles = new Set<string>();
  for (const file of files) {
    if (!file.startsWith(directory)) continue;
    const rest = file.slice(directory.length);
    const separator = rest.indexOf("/");
    const name = separator === -1 ? rest : rest.slice(0, separator);
    if (!name.startsWith(partialName)) continue;
    if (separator === -1) regularFiles.add(name);
    else directories.add(name);
  }

  const toItem = (name: string, kind: "directory" | "file"): AutocompleteItem => {
    const label = kind === "directory" ? `${name}/` : name;
    return { value: `${dotSlash}${directory}${label}`, label, description: kind };
  };
  return [
    ...[...directories].sort().map((name) => toItem(name, "directory")),
    ...[...regularFiles].sort().map((name) => toItem(name, "file")),
  ];
}
