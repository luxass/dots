// One request to the API of a Wrenlo: its headers, the errors of the API, and what is sent
// again after a failure of the network.

import type { ConnectedDestination } from "./sign-in.ts";

import { WrenloCliError, cliCommandLine } from "./cli-error.ts";
import { withoutCredentials } from "./git-context.ts";

/**
 * An error answer of the API, such as `409 revision_conflict`. `code` is the one field for
 * a program: a command decides by the status and the code, and never by the message.
 */
export class WrenloApiError extends Error {
  readonly status: number;
  readonly code: string;
  /** The field of the request that is at fault, if one is. */
  readonly field: string | undefined;

  constructor(status: number, error: { code: string; message: string; field?: string }) {
    super(error.message);
    this.name = "WrenloApiError";
    this.status = status;
    this.code = error.code;
    this.field = error.field;
  }
}

/**
 * Returns true for a status that can pass by itself, so that the request is sent again: any
 * 5xx, and the two 4xx that say "not now" and not "no": 408 and 429.
 */
function canPassByItself(status: number): boolean {
  return status >= 500 || status === 408 || status === 429;
}

/**
 * Returns true if a server may have done a write, though no answer says so: no answer came,
 * or a 5xx came. A 408 and a 429 come before the server does anything.
 */
function mayHaveDoneTheWrite(response: Response | undefined): boolean {
  return response === undefined || response.status >= 500;
}

/** The last response of a request, and what the tries before it left open. */
interface SentRequest {
  /** `undefined` if no try got a response. */
  response: Response | undefined;
  /** True if a try before the last one may have done the write: see `mayHaveDoneTheWrite`. */
  earlierTryMayHaveLanded: boolean;
}

/** How long to wait before the second and the third try, in milliseconds. */
const WAITS_BEFORE_NEXT_TRY = [500, 1000];

const READ_TIMEOUT_MS = 20_000;

// The same rule as the server has for the Wrenlo-Agent header.
const AGENT_NAME = /^[A-Za-z0-9][A-Za-z0-9 ._-]{0,39}$/u;

/** The agents that this CLI knows by a variable that they set for the programs they run. */
const KNOWN_AGENTS: [variable: string, name: string][] = [
  ["PI_CODING_AGENT", "Pi"],
  ["CLAUDECODE", "Claude Code"],
  ["GEMINI_CLI", "Gemini CLI"],
];

/**
 * Returns the name of the agent that runs this command, or `undefined` if it is not known.
 * `WRENLO_AGENT` says it. Without that, three agents are known by their environment. A
 * write is then stored as `Pi via you@example.com`. The name is a label, and proves nothing.
 */
export function findAgentName(): string | undefined {
  const named = (process.env.WRENLO_AGENT ?? "").trim();

  if (named !== "") {
    if (!AGENT_NAME.test(named)) {
      throw new WrenloCliError(
        "usage",
        'WRENLO_AGENT is not a valid agent name: use 1 to 40 letters, digits, spaces, ".", "_", or "-", and start with a letter or a digit.',
      );
    }

    return named;
  }

  return KNOWN_AGENTS.find(([variable]) => (process.env[variable] ?? "") !== "")?.[1];
}

function wait(milliseconds: number): Promise<void> {
  return new Promise((resolve) => {
    setTimeout(resolve, milliseconds);
  });
}

/** Sends one request one time. Returns the response, or `undefined` if the network failed or the time ran out. */
async function sendOnce(url: string, init: RequestInit, timeoutMs: number) {
  try {
    return await fetch(url, {
      ...init,
      redirect: "manual",
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch {
    // No response: the caller tries again, or says that the server did not answer.
  }
}

/**
 * Makes a text of a server safe to print: no control character, and a length that a message
 * can have. The CLI prints the message of an error of the API, and the server is whatever
 * answers at the address that a person gave.
 */
function printable(text: string, mostCharacters: number): string {
  return text.replaceAll(/\p{Cc}/gu, " ").slice(0, mostCharacters);
}

/** Reads the error of the API from the body of an answer. An answer that is not from Wrenlo gives a general one. */
async function readApiError(response: Response): Promise<WrenloApiError> {
  let body: unknown;

  try {
    body = await response.json();
  } catch {
    body = undefined;
  }

  const error = (body as { error?: unknown } | undefined)?.error;

  if (typeof error === "object" && error !== null) {
    const { code, message, field } = error as Record<string, unknown>;

    if (typeof code === "string" && typeof message === "string") {
      return new WrenloApiError(response.status, {
        code: printable(code, 60),
        message: printable(message, 500),
        field: typeof field === "string" ? field : undefined,
      });
    }
  }

  return new WrenloApiError(response.status, {
    code: "unknown",
    message: `The server answered with status ${response.status}, and not as Wrenlo answers.`,
  });
}

/** What a request to the API sends, beside the headers of every request. */
interface ApiRequest {
  method: "GET" | "POST" | "PATCH";
  /** The part of the URL after `/api/v1`, such as `/capabilities`. */
  path: string;
  /** The JSON text of a write. The same text is sent in every try. */
  body?: string;
  timeoutMs: number;
}

/**
 * Sends a request, and sends it again after a failure that can pass by itself: three tries
 * at most. Returns the last response, and if an earlier try may have done the write.
 *
 * A read changes nothing, so it is safe to send again. A write holds an idempotency key, and
 * the server stores a request with one key one time.
 */
async function sendWithRetries(
  destination: ConnectedDestination,
  request: ApiRequest,
): Promise<SentRequest> {
  const agentName = findAgentName();

  const headers = {
    Accept: "application/json",
    "User-Agent": `wrenlo-cli/1 node/${process.versions.node}`,
    ...(request.body !== undefined && { "Content-Type": "application/json" }),
    ...(agentName !== undefined && { "Wrenlo-Agent": agentName }),
    ...(await destination.signInHeaders()),
  };

  const attempt = async (
    tryNumber: number,
    earlierTryMayHaveLanded: boolean,
  ): Promise<SentRequest> => {
    const response = await sendOnce(
      `${destination.origin}/api/v1${request.path}`,
      { method: request.method, headers, body: request.body },
      request.timeoutMs,
    );

    const canPass = response === undefined || canPassByItself(response.status);
    const waitBefore = WAITS_BEFORE_NEXT_TRY[tryNumber - 1];

    if (!canPass || waitBefore === undefined) return { response, earlierTryMayHaveLanded };

    // The body of an answer that is dropped must be closed, or the socket stays open.
    await response?.body?.cancel();
    await wait(waitBefore);

    return attempt(tryNumber + 1, earlierTryMayHaveLanded || mayHaveDoneTheWrite(response));
  };

  return attempt(1, false);
}

/** Returns true for an answer that asks for a sign-in: a 401, or the redirect of Cloudflare Access to its login page. */
function asksForSignIn(response: Response): boolean {
  return (response.status >= 300 && response.status < 400) || response.status === 401;
}

/**
 * Sends a request. If the answer asks for a sign-in, it renews the token one time and sends
 * the request again. Such an answer comes before the server did anything, so a write is safe
 * to send again too.
 */
async function sendSignedIn(
  destination: ConnectedDestination,
  request: ApiRequest,
): Promise<SentRequest> {
  const first = await sendWithRetries(destination, request);
  const { response } = first;

  if (response === undefined || !asksForSignIn(response) || destination.renewSignIn === undefined) {
    return first;
  }

  await response.body?.cancel();

  if (!(await destination.renewSignIn())) return first;

  const second = await sendWithRetries(destination, request);

  return {
    response: second.response,
    earlierTryMayHaveLanded: first.earlierTryMayHaveLanded || second.earlierTryMayHaveLanded,
  };
}

/** Throws for an answer that still asks for a sign-in: the person must sign in again. */
function refuseSignInAnswer(destination: ConnectedDestination, response: Response): void {
  if (asksForSignIn(response)) {
    throw new WrenloCliError(
      "setup",
      `Sign-in to ${destination.origin} is missing or has ended: tell the user that a browser window will open, then run: ${cliCommandLine(`login ${destination.origin}`)}`,
    );
  }
}

/**
 * Reads from the API, and returns the response of a request that worked. `path` is the part
 * after `/api/v1`, such as `/capabilities`.
 *
 * Throws `WrenloApiError` for an error answer of the API, and a `WrenloCliError` if the
 * server cannot be reached or asks for a sign-in.
 */
export async function readFromApi(
  destination: ConnectedDestination,
  path: string,
): Promise<Response> {
  const { response } = await sendSignedIn(destination, {
    method: "GET",
    path,
    timeoutMs: READ_TIMEOUT_MS,
  });

  if (response === undefined) {
    throw new WrenloCliError(
      "refused",
      `Wrenlo could not be reached: ${destination.origin} (${destination.source}) did not answer in ${WAITS_BEFORE_NEXT_TRY.length + 1} tries.`,
    );
  }

  refuseSignInAnswer(destination, response);

  if (!response.ok) throw await readApiError(response);

  return response;
}

/** Reads JSON from the API. Throws if the answer is not JSON: then it did not come from Wrenlo. */
export async function readJsonFromApi(
  destination: ConnectedDestination,
  path: string,
): Promise<unknown> {
  const response = await readFromApi(destination, path);

  try {
    return await response.json();
  } catch {
    throw new WrenloCliError(
      "refused",
      `The answer is not JSON: ${destination.origin} (${destination.source}) is not a Wrenlo, or something in front of it answered.`,
    );
  }
}

// What an idempotency key of the API can hold.
const IDEMPOTENCY_KEY = /^[A-Za-z0-9_-]{16,64}$/u;

/**
 * Returns the idempotency key of a write: the `--key` option, or a new random key. The
 * server stores a request with one key one time, so a write can be sent again with its key.
 */
export function idempotencyKeyOf(keyOption?: string): string {
  if (keyOption === undefined) return `cli-${crypto.randomUUID()}`;

  if (!IDEMPOTENCY_KEY.test(keyOption)) {
    throw new WrenloCliError(
      "usage",
      'The option --key is not valid: use 16 to 64 letters, digits, "-", or "_". Leave it out for a new write.',
    );
  }

  return keyOption;
}

/**
 * Writes a word so that a shell reads it as one word, and as the same word in a POSIX shell
 * and in fish. The two read a backslash inside single quotes in two ways. So a backslash and
 * a quote sign are written outside the quotes, where both shells read `\\` and `\'` the
 * same way.
 */
function quoteForShell(word: string): string {
  if (/^[\w@%+=:,./-]+$/u.test(word)) return word;
  if (word === "") return "''";

  return word
    .split(/(['\\])/u)
    .map((piece) => {
      if (piece === "") return "";

      return piece === "'" || piece === "\\" ? `\\${piece}` : `'${piece}'`;
    })
    .join("");
}

/**
 * Takes a user name and a password out of an address in a word of the command line, before
 * the word is printed. A person can type `--repository https://user:token@host/owner/name`.
 * The command sends the address with no token, so the printed command is still the same request.
 */
function hideCredentials(word: string, wordBefore: string | undefined): string {
  const cleaned = word.replaceAll(/([a-z][a-z\d+.-]*:\/\/)[^/@\s]*@/giu, "$1");
  const option = "--repository=";

  // An address with no scheme, as --repository takes it: user:token@host/owner/name.
  if (wordBefore === "--repository") return withoutCredentials(cleaned) ?? cleaned;

  return cleaned.startsWith(option)
    ? `${option}${withoutCredentials(cleaned.slice(option.length)) ?? cleaned.slice(option.length)}`
    : cleaned;
}

/**
 * Returns the command line of this process, with the options that make a second run the same
 * request as the first: the key, the destination, and for a save the base.
 */
function rerunCommandLine(pinned: Record<string, string>): string {
  const words = process.argv.slice(2);

  // After a "--", every word is a file. So the options end there, and the added ones go
  // before it.
  const optionsEnd = words.includes("--") ? words.indexOf("--") : words.length;
  const options = words.slice(0, optionsEnd);

  const added = Object.entries(pinned)
    .filter(
      ([name]) => !options.some((word) => word === `--${name}` || word.startsWith(`--${name}=`)),
    )
    .flatMap(([name, value]) => [`--${name}`, value]);

  return cliCommandLine(
    [...options, ...added, ...words.slice(optionsEnd)]
      .map((word, index, all) => quoteForShell(hideCredentials(word, all[index - 1])))
      .join(" "),
  );
}

const WRITE_TIMEOUT_MS = 120_000;

/**
 * Sends a write to the API, and returns the status and the JSON of its answer.
 *
 * `body` must hold the idempotency key of the request. `pinned` are the options that a
 * second run needs to be the same request, such as `{ key, origin, base }`.
 *
 * Throws an `uncertain` failure if no answer says if the write landed, with the command to
 * run again. That run gets the answer of the first one, or makes the write.
 */
export async function writeToApi(
  destination: ConnectedDestination,
  write: { method: "POST" | "PATCH"; path: string; body: unknown; pinned: Record<string, string> },
): Promise<{ status: number; json: unknown }> {
  const { response, earlierTryMayHaveLanded } = await sendSignedIn(destination, {
    method: write.method,
    path: write.path,
    // One text for every try, so that each try is the same request.
    body: JSON.stringify(write.body),
    timeoutMs: WRITE_TIMEOUT_MS,
  });

  // The last answer settles it if it is a success or a refusal of Wrenlo: a server that did
  // the write in an earlier try answers a later try with the same key as a repeat. It does
  // not settle it if it says "not now", or asks for a sign-in: both come before the server
  // looks at the write.
  const lastAnswerSettlesIt =
    response !== undefined && !canPassByItself(response.status) && !asksForSignIn(response);

  if (mayHaveDoneTheWrite(response) || (earlierTryMayHaveLanded && !lastAnswerSettlesIt)) {
    const reason =
      response === undefined
        ? "no answer came"
        : `the server answered with status ${response.status}`;

    await response?.body?.cancel();

    throw new WrenloCliError(
      "uncertain",
      `Not sure if the write landed: ${reason} from ${destination.origin} (${destination.source}), in ${WAITS_BEFORE_NEXT_TRY.length + 1} tries. Run the same command again with its key, from the same folder (${process.cwd()}), and change no file before that. It stores the write one time: ${rerunCommandLine(write.pinned)}`,
    );
  }

  // Here the write certainly did not land, or the answer says what happened.
  if (response === undefined) throw new Error("A write with no response was not reported.");

  refuseSignInAnswer(destination, response);

  if (!response.ok) throw await readApiError(response);

  try {
    return { status: response.status, json: await response.json() };
  } catch {
    throw new WrenloCliError(
      "uncertain",
      `The write was accepted with status ${response.status}, and its answer could not be read. Run the same command again to get it: ${rerunCommandLine(write.pinned)}`,
    );
  }
}
