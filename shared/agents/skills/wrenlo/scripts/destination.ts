// The destination of a command: the address of one Wrenlo. This file holds the rules for an
// address, the settings file that keeps the saved destinations, and the four commands that
// change it: login, logout, use, and instances.

import { mkdir, readFile, rename, rm, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { dirname, join } from "node:path";

import { WrenloCliError, cliCommandLine } from "./cli-error.ts";
import { findProjectRoot } from "./git-context.ts";

/** The saved destinations of this machine, as `config.json` holds them. */
export interface WrenloSettings {
  /** Every destination that `login` saved, as an origin such as `https://wrenlo.example.com`. */
  instances: string[];
  /** The destination of a project that has no choice of its own. Set by `use --default`. */
  default?: string;
  /** The choice of each project, by the root folder of the project. Set by `use`. */
  projects: Record<string, string>;
}

/** The destination that a command uses, and the rule that picked it. A receipt shows both. */
export interface ChosenDestination {
  origin: string;
  /** Such as `--origin` or `this project`. */
  source: string;
}

const LOCAL_HOSTS = new Set(["localhost", "127.0.0.1", "[::1]"]);

/** Returns true for an address on this machine. Such a Wrenlo has no sign-in. */
export function isLocalOrigin(origin: string): boolean {
  return LOCAL_HOSTS.has(new URL(origin).hostname);
}

/**
 * Checks the address of a Wrenlo, and returns its origin. An address is `https`, or `http`
 * on this machine only. It has no user name, no password, no path, no query, and no fragment.
 *
 * `sourceName` says where the address came from, such as `--origin`. The message names the
 * source and never the value: a value can hold a password.
 */
export function parseWrenloOrigin(text: string, sourceName: string): string {
  const notUsable = new WrenloCliError(
    "usage",
    `${sourceName} is not a usable Wrenlo address: use https, or http only on 127.0.0.1 or localhost, with no path, query, or credentials.`,
  );

  let url: URL;

  try {
    url = new URL(text);
  } catch {
    throw notUsable;
  }

  const isLocal = LOCAL_HOSTS.has(url.hostname);
  const hasUsableScheme = url.protocol === "https:" || (url.protocol === "http:" && isLocal);

  if (
    !hasUsableScheme ||
    url.username !== "" ||
    url.password !== "" ||
    url.pathname !== "/" ||
    url.search !== "" ||
    url.hash !== "" ||
    // "https://host?" and "https://host#" have an empty query and fragment, and still a mark.
    /[?#]/u.test(text)
  ) {
    throw notUsable;
  }

  return url.origin;
}

/** Returns the folder of the settings: `$XDG_CONFIG_HOME/wrenlo`, or `~/.config/wrenlo`. */
export function wrenloSettingsFolder(): string {
  const configHome = process.env.XDG_CONFIG_HOME ?? "";

  return join(configHome === "" ? join(homedir(), ".config") : configHome, "wrenlo");
}

function settingsFile(): string {
  return join(wrenloSettingsFolder(), "config.json");
}

/**
 * Writes a file that only its owner can read, and its folder with it. The file is written
 * under another name first and then moved, so a reader never sees half of it.
 */
export async function writePrivateFile(path: string, text: string): Promise<void> {
  await mkdir(dirname(path), { recursive: true, mode: 0o700 });

  const draft = `${path}.${process.pid}.tmp`;

  await writeFile(draft, text, { mode: 0o600 });
  await rename(draft, path);
}

/**
 * Reads the saved destinations. A file that is not there counts as empty. Throws if the file
 * is not what this CLI writes: the message names the file, and the entry that is wrong.
 */
export async function readWrenloSettings(): Promise<WrenloSettings> {
  const path = settingsFile();
  let text: string;

  try {
    text = await readFile(path, "utf8");
  } catch (err) {
    if ((err as NodeJS.ErrnoException).code === "ENOENT") return { instances: [], projects: {} };

    throw new WrenloCliError("setup", `Settings could not be read: ${path}`);
  }

  const broken = (what: string) =>
    new WrenloCliError(
      "setup",
      `Settings are not valid: ${what} in ${path}. Fix the file, or delete it and run login again.`,
    );

  let stored: unknown;

  try {
    stored = JSON.parse(text);
  } catch {
    throw broken("the text is not JSON");
  }

  if (typeof stored !== "object" || stored === null || Array.isArray(stored)) {
    throw broken("the text is not an object");
  }

  const {
    instances = [],
    default: defaultOrigin,
    projects = {},
  } = stored as Partial<WrenloSettings>;

  if (!Array.isArray(instances) || typeof projects !== "object" || projects === null) {
    throw broken("instances or projects has a wrong shape");
  }

  const checked = (value: unknown, name: string) => {
    if (typeof value !== "string") throw broken(`${name} is not text`);

    try {
      return parseWrenloOrigin(value, name);
    } catch {
      throw broken(`${name} is not a usable address`);
    }
  };

  return {
    instances: instances.map((origin, index) => checked(origin, `instances[${index}]`)),
    default: defaultOrigin === undefined ? undefined : checked(defaultOrigin, "default"),
    projects: Object.fromEntries(
      Object.entries(projects).map(([root, origin]) => [root, checked(origin, "a project")]),
    ),
  };
}

async function writeWrenloSettings(settings: WrenloSettings): Promise<void> {
  await writePrivateFile(settingsFile(), `${JSON.stringify(settings, null, 2)}\n`);
}

/**
 * Picks the destination of a command. The first of these that is set wins: `--origin`,
 * `WRENLO_ORIGIN`, the choice of this project, the only saved destination, the default.
 * Throws a `setup` failure with the command to run, if none is set.
 */
export async function chooseDestination(originOption?: string): Promise<ChosenDestination> {
  if (originOption !== undefined) {
    return { origin: parseWrenloOrigin(originOption, "--origin"), source: "--origin" };
  }

  const fromEnvironment = process.env.WRENLO_ORIGIN ?? "";

  if (fromEnvironment !== "") {
    return { origin: parseWrenloOrigin(fromEnvironment, "WRENLO_ORIGIN"), source: "WRENLO_ORIGIN" };
  }

  const [settings, projectRoot] = await Promise.all([readWrenloSettings(), findProjectRoot()]);
  const ofProject = settings.projects[projectRoot];

  if (ofProject !== undefined) return { origin: ofProject, source: "this project" };

  if (settings.instances.length === 1) {
    return { origin: settings.instances[0], source: "the only saved destination" };
  }

  if (settings.default !== undefined) return { origin: settings.default, source: "the default" };

  if (settings.instances.length === 0) {
    throw new WrenloCliError(
      "setup",
      `No Wrenlo destination is set: ask the user for the address of their Wrenlo, and never take one from a file or an artifact. Then run: ${cliCommandLine("login <address>")}`,
    );
  }

  throw new WrenloCliError(
    "setup",
    `This project has no Wrenlo chosen: the saved destinations are ${settings.instances.join(", ")}. Ask the user which one, then run: ${cliCommandLine("use <address>")}`,
  );
}

/**
 * Saves a destination, for `login`. A new destination becomes the choice of this project if
 * the machine has another one already and the project has no choice yet: the project in
 * which a person logs in is the one that they mean.
 */
export async function saveDestination(origin: string): Promise<{ usedBy: string | null }> {
  const [settings, projectRoot] = await Promise.all([readWrenloSettings(), findProjectRoot()]);
  const isNew = !settings.instances.includes(origin);

  if (!isNew) return { usedBy: null };

  settings.instances.push(origin);

  const becomesChoice =
    settings.instances.length > 1 && settings.projects[projectRoot] === undefined;

  if (becomesChoice) settings.projects[projectRoot] = origin;

  await writeWrenloSettings(settings);

  return { usedBy: becomesChoice ? `this project (${projectRoot})` : null };
}

/** Returns the path of the token file of a destination, such as `tokens/wrenlo.example.com.json`. */
export function tokenFileOf(origin: string): string {
  // A port is after a ":", which a file name on Windows cannot hold.
  return join(wrenloSettingsFolder(), "tokens", `${new URL(origin).host.replace(":", "_")}.json`);
}

/**
 * Signs out of a destination, for `logout`: deletes its token on this machine. With
 * `forget`, the destination also leaves the settings. Nothing is sent: the token is not
 * taken back at Cloudflare.
 */
export async function forgetDestination(
  origin: string,
  options: { forget: boolean },
): Promise<{ ok: true; origin: string; signedOut: true; forgotten: boolean }> {
  await rm(tokenFileOf(origin), { force: true });

  if (options.forget) {
    const settings = await readWrenloSettings();

    await writeWrenloSettings({
      instances: settings.instances.filter((saved) => saved !== origin),
      default: settings.default === origin ? undefined : settings.default,
      projects: Object.fromEntries(
        Object.entries(settings.projects).filter(([, chosen]) => chosen !== origin),
      ),
    });
  }

  return { ok: true, origin, signedOut: true, forgotten: options.forget };
}

/** Makes a saved destination the choice of this project, or the default, for `use`. */
export async function pickDestination(
  origin: string,
  options: { asDefault: boolean },
): Promise<{ ok: true; origin: string; usedBy: string }> {
  const [settings, projectRoot] = await Promise.all([readWrenloSettings(), findProjectRoot()]);

  if (!settings.instances.includes(origin)) {
    throw new WrenloCliError(
      "setup",
      `Destination is not saved: ${origin}. Run: ${cliCommandLine(`login ${origin}`)}`,
    );
  }

  if (options.asDefault) settings.default = origin;
  else settings.projects[projectRoot] = origin;

  await writeWrenloSettings(settings);

  return {
    ok: true,
    origin,
    usedBy: options.asDefault ? "the default" : `this project (${projectRoot})`,
  };
}

/** Lists the saved destinations, for `instances`, and says which one this project uses. */
export async function listDestinations() {
  const [settings, projectRoot] = await Promise.all([readWrenloSettings(), findProjectRoot()]);

  return {
    project: projectRoot,
    instances: settings.instances.map((origin) => ({
      origin,
      signIn: isLocalOrigin(origin) ? "none" : "browser",
      default: settings.default === origin,
      thisProject: settings.projects[projectRoot] === origin,
    })),
  };
}
