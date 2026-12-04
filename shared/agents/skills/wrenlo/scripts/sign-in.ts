// The sign-in of a destination: what a request must carry to get past Cloudflare Access.
//
// A Wrenlo on this machine has no sign-in. Any other is behind Cloudflare Access. The person
// signs in one time, in a browser, and Access gives this program a token. This is the
// standard flow for a program that can keep no secret: OAuth 2 with PKCE. The token is kept
// in a file that only its owner can read, and it is renewed by itself.
//
// Nothing here prints a token, and no error holds one.

import type { ChosenDestination } from "./destination.ts";

import { spawn } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";

import { WrenloCliError, cliCommandLine } from "./cli-error.ts";
import { chooseDestination, isLocalOrigin, tokenFileOf, writePrivateFile } from "./destination.ts";

/** A destination that a command can send requests to. */
export interface ConnectedDestination extends ChosenDestination {
  /** `none` for a Wrenlo on this machine, which has no sign-in. */
  signIn: "none" | "browser";
  /** Returns the headers that sign a request in. Empty for a Wrenlo with no sign-in. */
  signInHeaders(): Promise<Record<string, string>>;
  /**
   * Renews the token now, after the server refused it. Returns `false` if it cannot be
   * renewed: then the person must sign in again. A Wrenlo with no sign-in has none.
   */
  renewSignIn?(): Promise<boolean>;
}

/**
 * Connects to the destination of a command, when the command calls it. A command checks its
 * command line first, and connects after that. So a wrong command line stops with a `usage`
 * failure, and never with "sign in first".
 */
export type ConnectDestination = () => Promise<ConnectedDestination>;

/** The sign-in of one destination, as its token file holds it. */
interface StoredSignIn {
  /** The ID that Access gave this program when it registered. */
  clientId: string;
  /** Where a token is renewed. */
  tokenEndpoint: string;
  /** The address that the token is for. */
  resource: string;
  accessToken: string;
  /** Renews the access token. Access gives a new one with each renewal. */
  refreshToken?: string;
  /** When the access token ends, in milliseconds since 1970. */
  expiresAt: number;
}

const REQUEST_TIMEOUT_MS = 20_000;

/** How long `login` waits for the person to sign in, in the browser. */
const SIGN_IN_WAIT_MS = 5 * 60 * 1000;

/** A token is renewed this long before it ends, so that it does not end on the way. */
const RENEW_BEFORE_END_MS = 30_000;

const loginCommand = (origin: string) => cliCommandLine(`login ${origin}`);

const signInNeeded = (origin: string) =>
  new WrenloCliError(
    "setup",
    `Sign-in to ${origin} is missing or has ended: tell the user that a browser window will open, then run: ${loginCommand(origin)}`,
  );

/**
 * Returns true for an address that a token of a destination can be sent to: an https
 * address with no user name in it. An http address is taken only on this machine, and only
 * for a destination that is on this machine too. So a token of a real Wrenlo never travels
 * as plain text.
 */
function isSafeEndpoint(text: unknown, origin: string): text is string {
  if (typeof text !== "string") return false;

  try {
    const url = new URL(text);
    const isSafeScheme =
      url.protocol === "https:" ||
      (url.protocol === "http:" && isLocalOrigin(text) && isLocalOrigin(origin));

    return isSafeScheme && url.username === "" && url.password === "";
  } catch {
    return false;
  }
}

/** Sends one request of the sign-in, and returns its JSON, or `undefined` for any failure. */
async function fetchJson(
  url: string,
  init: RequestInit = {},
): Promise<Record<string, unknown> | undefined> {
  try {
    const response = await fetch(url, {
      ...init,
      headers: { Accept: "application/json", ...init.headers },
      redirect: "manual",
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
    });

    if (!response.ok) return undefined;

    const body: unknown = await response.json();

    return typeof body === "object" && body !== null
      ? (body as Record<string, unknown>)
      : undefined;
  } catch {
    // No answer, or an answer that is not JSON: the caller says what that means.
  }
}

/** Asks the token endpoint for a token, and returns what to store, or `undefined` if it refused. */
async function requestToken(
  tokenEndpoint: string,
  form: Record<string, string>,
  known: { clientId: string; resource: string; refreshToken?: string },
): Promise<StoredSignIn | undefined> {
  const answer = await fetchJson(tokenEndpoint, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(form).toString(),
  });

  if (typeof answer?.access_token !== "string" || answer.access_token === "") return undefined;

  const seconds = Number(answer.expires_in);

  return {
    clientId: known.clientId,
    tokenEndpoint,
    resource: known.resource,
    accessToken: answer.access_token,
    // A renewal that gives no new refresh token keeps the one that it used.
    refreshToken:
      typeof answer.refresh_token === "string" ? answer.refresh_token : known.refreshToken,
    // 15 minutes, if the answer does not say.
    expiresAt: Date.now() + (Number.isFinite(seconds) && seconds > 0 ? seconds : 900) * 1000,
  };
}

async function storeSignIn(origin: string, signIn: StoredSignIn): Promise<void> {
  await writePrivateFile(tokenFileOf(origin), `${JSON.stringify(signIn, null, 2)}\n`);
}

/** Reads the token file of a destination. Returns `undefined` if there is none, or if it is not usable. */
async function readStoredSignIn(origin: string): Promise<StoredSignIn | undefined> {
  let stored: Partial<StoredSignIn>;

  try {
    stored = JSON.parse(await readFile(tokenFileOf(origin), "utf8")) as Partial<StoredSignIn>;
  } catch {
    return undefined;
  }

  const isUsable =
    typeof stored.clientId === "string" &&
    typeof stored.resource === "string" &&
    typeof stored.accessToken === "string" &&
    typeof stored.expiresAt === "number" &&
    // A token goes to this address. A file that somebody changed must not send it elsewhere.
    isSafeEndpoint(stored.tokenEndpoint, origin) &&
    // The token is for this destination. A file that was copied from another destination
    // must not send the token of that one here.
    isSafeEndpoint(stored.resource, origin) &&
    new URL(stored.resource).origin === origin;

  return isUsable ? (stored as StoredSignIn) : undefined;
}

/** Opens an address in the browser of the person. A failure is ignored: the address is printed too. */
function openInBrowser(url: string): void {
  const [command, args] =
    process.platform === "darwin"
      ? ["open", [url]]
      : process.platform === "win32"
        ? ["rundll32", ["url.dll,FileProtocolHandler", url]]
        : ["xdg-open", [url]];

  try {
    spawn(command, args, { stdio: "ignore", detached: true })
      .on("error", () => {})
      .unref();
  } catch {
    // No browser could be started. The person opens the printed address.
  }
}

const base64Url = (bytes: Buffer) => bytes.toString("base64url");

/**
 * Signs a person in to a destination through a browser, for `login`, and stores the token.
 *
 * 1. It reads from the destination where its sign-in is. Cloudflare Access answers that.
 * 2. It listens on this machine, on a port that the system picks.
 * 3. It registers itself at Access, with that address as the place to come back to.
 * 4. It opens the browser. The person signs in, and approves this program.
 * 5. The browser comes back with a code. The program trades the code for a token. Only the
 *    program that started the sign-in can do that: it proves so with a secret that it made
 *    for this one sign-in (PKCE).
 *
 * `openBrowser` is a parameter so that a test can stand in for the person.
 */
export async function signInThroughBrowser(
  origin: string,
  options: { openBrowser?: (url: string) => void; agentName?: string } = {},
): Promise<void> {
  const notOffered = new WrenloCliError(
    "setup",
    `Browser sign-in is not offered by ${origin}: ask the person who runs that Wrenlo to turn on Managed OAuth for its Cloudflare Access application.`,
  );

  const discovery = await fetchJson(`${origin}/.well-known/oauth-authorization-server`);

  const {
    authorization_endpoint: authorizationEndpoint,
    token_endpoint: tokenEndpoint,
    registration_endpoint: registrationEndpoint,
  } = discovery ?? {};

  if (
    !isSafeEndpoint(authorizationEndpoint, origin) ||
    !isSafeEndpoint(tokenEndpoint, origin) ||
    !isSafeEndpoint(registrationEndpoint, origin) ||
    // The three are of one service: the team of Cloudflare Access. It can be on another host
    // than the destination, and the destination names it. An answer that sends the code to
    // one host and the token request to another is not a sign-in service.
    new Set(
      [authorizationEndpoint, tokenEndpoint, registrationEndpoint].map(
        (endpoint) => new URL(endpoint).origin,
      ),
    ).size !== 1
  ) {
    throw notOffered;
  }

  // The address that the token is for. Access can name it. It must be this destination.
  const named = (await fetchJson(`${origin}/.well-known/oauth-protected-resource`))?.resource;
  const resource =
    isSafeEndpoint(named, origin) && new URL(named).origin === origin ? named : origin;

  const verifier = base64Url(randomBytes(32));
  const state = base64Url(randomBytes(16));

  // The browser comes back to this server with the code.
  const server = createServer();

  await new Promise<void>((resolve) => {
    server.listen(0, "127.0.0.1", resolve);
  });

  try {
    const address = server.address();
    const redirectUri = `http://127.0.0.1:${typeof address === "object" && address !== null ? address.port : 0}/callback`;

    const registration = await fetchJson(registrationEndpoint, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        // The person sees this name when they approve.
        client_name:
          options.agentName === undefined ? "Wrenlo CLI" : `${options.agentName} (Wrenlo CLI)`,
        redirect_uris: [redirectUri],
        grant_types: ["authorization_code", "refresh_token"],
        response_types: ["code"],
        token_endpoint_auth_method: "none",
      }),
    });

    const clientId = registration?.client_id;

    if (typeof clientId !== "string" || clientId === "") throw notOffered;

    const authorizationUrl = new URL(authorizationEndpoint);

    // Each parameter is set on the address as Access gave it, so that a query in it stays.
    for (const [name, value] of Object.entries({
      response_type: "code",
      client_id: clientId,
      redirect_uri: redirectUri,
      code_challenge: base64Url(createHash("sha256").update(verifier).digest()),
      code_challenge_method: "S256",
      state,
      resource,
    })) {
      authorizationUrl.searchParams.set(name, value);
    }

    const signedIn = new Promise<void>((resolve, reject) => {
      const timer = setTimeout(() => {
        reject(
          new WrenloCliError(
            "setup",
            `No sign-in came in 5 minutes: run it again: ${loginCommand(origin)}`,
          ),
        );
      }, SIGN_IN_WAIT_MS);

      // The callback is taken one time. A second one, such as a tab that loads again, must
      // not start a second trade of the code.
      let isCallbackTaken = false;

      server.on("request", (request, response) => {
        const callback = new URL(request.url ?? "/", redirectUri);

        if (callback.pathname !== "/callback" || isCallbackTaken) {
          response.writeHead(404, { Connection: "close" }).end();

          return;
        }

        isCallbackTaken = true;

        const answer = (status: number, text: string) => {
          response
            .writeHead(status, { "Content-Type": "text/plain; charset=utf-8", Connection: "close" })
            .end(text);
        };

        const refused = () => {
          answer(400, "Sign-in failed. Go back to your agent, and run login again.");
          reject(
            new WrenloCliError(
              "setup",
              `Sign-in was refused or did not finish: run it again: ${loginCommand(origin)}`,
            ),
          );
        };

        const code = callback.searchParams.get("code");

        clearTimeout(timer);

        // The state is the one that this sign-in sent. A page of another site cannot know it.
        if (code === null || callback.searchParams.get("state") !== state) {
          refused();

          return;
        }

        // The browser gets its answer after the token is stored, so that "Signed in" is true.
        requestToken(
          tokenEndpoint,
          {
            grant_type: "authorization_code",
            code,
            redirect_uri: redirectUri,
            client_id: clientId,
            code_verifier: verifier,
            resource,
          },
          { clientId, resource },
        )
          .then(async (signIn) => {
            if (signIn === undefined) {
              refused();

              return;
            }

            await storeSignIn(origin, signIn);
            answer(200, "Signed in to Wrenlo. You can close this tab.");
            resolve();
          })
          .catch(refused);
      });
    });

    console.error(
      `Opening the browser to sign in to ${origin}. If it does not open, visit:\n${authorizationUrl.href}`,
    );
    (options.openBrowser ?? openInBrowser)(authorizationUrl.href);

    await signedIn;
  } finally {
    server.close();
    server.closeAllConnections();
  }
}

/**
 * Picks the destination of a command, and makes it ready for requests. Throws a `setup`
 * failure if no destination is set, or if the destination needs a sign-in that is missing.
 */
export async function connectDestination(originOption?: string): Promise<ConnectedDestination> {
  const chosen = await chooseDestination(originOption);

  if (isLocalOrigin(chosen.origin)) {
    return { ...chosen, signIn: "none", signInHeaders: () => Promise.resolve({}) };
  }

  return connectWithStoredSignIn(chosen);
}

/**
 * Makes a destination behind a sign-in ready for requests, with the token that `login`
 * stored. Throws a `setup` failure if there is none. The token is renewed when it is about
 * to end, and when the server refuses it.
 */
export async function connectWithStoredSignIn(
  chosen: ChosenDestination,
): Promise<ConnectedDestination> {
  const { origin } = chosen;
  let signIn = await readStoredSignIn(origin);

  if (signIn === undefined) throw signInNeeded(origin);

  // One renewal at a time. Access gives a new refresh token with each renewal, and the old
  // one then stops to work: two renewals at once would lose the sign-in.
  let renewal: Promise<boolean> | undefined;

  const renewSignIn = () => {
    renewal ??= (async () => {
      const current = signIn;

      if (current?.refreshToken === undefined) return false;

      const renewed = await requestToken(
        current.tokenEndpoint,
        {
          grant_type: "refresh_token",
          refresh_token: current.refreshToken,
          client_id: current.clientId,
          resource: current.resource,
        },
        current,
      );

      if (renewed === undefined) return false;

      // The file can have changed while the renewal ran: another command signed out, or a
      // person signed in again. What is in the file now is newer than this renewal, so this
      // renewal must not write over it, and must not bring back a sign-in that was deleted.
      const storedNow = await readStoredSignIn(origin);

      if (storedNow?.refreshToken !== current.refreshToken) {
        signIn = storedNow;

        return storedNow !== undefined;
      }

      signIn = renewed;
      await storeSignIn(origin, renewed);

      return true;
    })().finally(() => {
      renewal = undefined;
    });

    return renewal;
  };

  return {
    ...chosen,
    signIn: "browser",
    renewSignIn,
    async signInHeaders() {
      const endsSoon = (signIn?.expiresAt ?? 0) - RENEW_BEFORE_END_MS < Date.now();

      if (endsSoon && !(await renewSignIn())) throw signInNeeded(origin);

      return { Authorization: `Bearer ${signIn?.accessToken ?? ""}` };
    },
  };
}
