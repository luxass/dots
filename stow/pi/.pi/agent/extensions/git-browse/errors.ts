/**
 * An expected failure the user can fix (not a repository, no remote, unknown
 * path). The command shows its message as an error notification instead of a
 * stack trace.
 */
export class GitBrowseError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "GitBrowseError";
  }
}
