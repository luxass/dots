// Turns a Git remote URL into the web address of the repository.
//
// Parsing and web mapping are separate steps so an SSH config alias (for
// example `github-work`) can be replaced by its real host name in between.

export type RemoteTransport = "https" | "http" | "ssh" | "git";

/** A remote URL broken into the parts the web mapping needs. */
export interface ParsedRemote {
  transport: RemoteTransport;
  /** Lowercase host name, without user name or port. */
  host: string;
  /** Kept only for HTTP(S) remotes; SSH ports say nothing about the web server. */
  port?: string;
  /** Decoded repository path without leading or trailing slashes or `.git`. */
  path: string;
}

/** Where a repository lives on the web. */
export interface WebRepository {
  /** Host used to detect the forge, for example `github.com`. */
  host: string;
  /** Repository home page, for example `https://github.com/owner/repo`. */
  homeUrl: string;
}

const SCHEME_TRANSPORTS: Record<string, RemoteTransport> = {
  https: "https",
  http: "http",
  ssh: "ssh",
  "git+ssh": "ssh",
  "ssh+git": "ssh",
  git: "git",
};

const SCHEME_PREFIX = /^([a-z][a-z0-9+.-]*):\/\//i;

/** `[user@]host:path`. A slash before the first colon makes it a local path instead, as in Git. */
const SCP_STYLE = /^(?:[^@/]+@)?(\[[^\]/]+\]|[^/:[\]]+):(.+)$/;

/**
 * Parses a remote URL. Returns undefined for remotes that have no web page:
 * local paths, `file://`, and unknown schemes.
 */
export function parseRemoteUrl(url: string): ParsedRemote | undefined {
  const text = url.trim();
  const schemeMatch = SCHEME_PREFIX.exec(text);
  if (schemeMatch) {
    const transport = SCHEME_TRANSPORTS[schemeMatch[1]!.toLowerCase()];
    return transport ? parseSchemeUrl(text, transport) : undefined;
  }

  const scpMatch = SCP_STYLE.exec(text);
  if (!scpMatch) return undefined;
  const path = cleanRepositoryPath(scpMatch[2]!);
  if (!path) return undefined;
  return { transport: "ssh", host: scpMatch[1]!.toLowerCase(), path };
}

function parseSchemeUrl(text: string, transport: RemoteTransport): ParsedRemote | undefined {
  let parsed: URL;
  try {
    parsed = new URL(text);
  } catch {
    return undefined;
  }
  const host = parsed.hostname.toLowerCase();
  const path = cleanRepositoryPath(decodePath(parsed.pathname));
  if (!host || !path) return undefined;

  const remote: ParsedRemote = { transport, host, path };
  if ((transport === "https" || transport === "http") && parsed.port) remote.port = parsed.port;
  return remote;
}

/**
 * True when the host looks like an SSH config alias (no dot, as in
 * `github-work`), so `ssh -G` should name the real host.
 */
export function needsSshHostLookup(remote: ParsedRemote): boolean {
  return remote.transport === "ssh" && !remote.host.includes(".") && remote.host !== "localhost" && isPlainHostToken(remote.host);
}

/**
 * Host names we are willing to pass to `ssh -G`. Rejects anything that could
 * be read as an option (a leading `-`) or that is not a simple name.
 */
export function isPlainHostToken(host: string): boolean {
  return /^[a-z0-9_][a-z0-9_.-]*$/i.test(host);
}

/** Maps a parsed remote to its web address. SSH and git:// remotes become https://. */
export function toWebRepository(remote: ParsedRemote): WebRepository {
  const azure = azureDevOpsWebRepository(remote);
  if (azure) return azure;

  const scheme = remote.transport === "http" ? "http" : "https";
  const authority = remote.port ? `${remote.host}:${remote.port}` : remote.host;
  return { host: remote.host, homeUrl: `${scheme}://${authority}/${encodePathSegments(remote.path)}` };
}

/** Azure DevOps SSH remotes (`ssh.dev.azure.com:v3/org/project/repo`) use a different web layout. */
function azureDevOpsWebRepository(remote: ParsedRemote): WebRepository | undefined {
  if (remote.transport !== "ssh" || remote.host !== "ssh.dev.azure.com") return undefined;
  const segments = remote.path.split("/");
  if (segments.length !== 4 || segments[0] !== "v3") return undefined;
  const [, organization, project, repository] = segments;
  return {
    host: "dev.azure.com",
    homeUrl: `https://dev.azure.com/${encodePathSegments(`${organization}/${project}`)}/_git/${encodePathSegments(repository!)}`,
  };
}

/** Percent-encodes each segment but keeps `/`, so `feat/x` stays readable. */
export function encodePathSegments(path: string): string {
  return path
    .split("/")
    .map((segment) => encodeURIComponent(segment))
    .join("/");
}

function cleanRepositoryPath(path: string): string {
  return path
    .replace(/^\/+/, "")
    .replace(/\/+$/, "")
    .replace(/\.git$/, "")
    .replace(/\/+$/, "");
}

function decodePath(path: string): string {
  try {
    return decodeURIComponent(path);
  } catch {
    return path;
  }
}
