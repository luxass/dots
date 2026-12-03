// Gets the URL to the user: open the local browser, or copy it to the
// clipboard when there is no local browser (SSH or mosh session) or opening
// failed. pi's clipboard helper also emits OSC 52 in remote sessions, so the
// copy reaches the terminal on the user's own machine.

import type { CommandRunner } from "./command-runner.ts";

export type DeliveryMethod = "opened" | "copied" | "shown";

export interface Delivery {
  method: DeliveryMethod;
  /** Why the URL was copied instead of opened, when that was the plan (remote session). */
  reason?: string;
  /** Steps that failed on the way. Shown as a warning. */
  problems: string[];
}

export interface DeliveryEnvironment {
  runner: CommandRunner;
  cwd: string;
  platform: NodeJS.Platform;
  env: Readonly<Record<string, string | undefined>>;
  copyToClipboard: (text: string) => Promise<void>;
}

/** A browser opener needs a moment to hand off; it should never take this long. */
const OPENER_TIMEOUT_MS = 15_000;

/** True in SSH or mosh sessions, where a browser would open on the wrong machine. */
export function isRemoteSession(env: DeliveryEnvironment["env"]): boolean {
  return Boolean(env.SSH_CONNECTION || env.SSH_CLIENT || env.MOSH_CONNECTION);
}

/** The program that opens a URL in the default browser, if this platform has one we support. */
export function browserOpener(platform: NodeJS.Platform): string | undefined {
  if (platform === "darwin") return "open";
  if (platform === "linux") return "xdg-open";
  return undefined;
}

export async function deliverUrl(url: string, environment: DeliveryEnvironment): Promise<Delivery> {
  const problems: string[] = [];
  let reason: string | undefined;

  const opener = browserOpener(environment.platform);
  if (isRemoteSession(environment.env)) {
    reason = "remote session";
  } else if (!opener) {
    reason = `no browser opener on ${environment.platform}`;
  } else {
    // The URL is one argument and starts with a scheme, so the opener cannot read it as an option.
    const result = await environment.runner(opener, [url], { cwd: environment.cwd, timeoutMs: OPENER_TIMEOUT_MS });
    if (result.code === 0) return { method: "opened", problems };
    problems.push(`${opener} failed${describeFailure(result.stderr)}.`);
  }

  try {
    await environment.copyToClipboard(url);
    const delivery: Delivery = { method: "copied", problems };
    if (reason) delivery.reason = reason;
    return delivery;
  } catch (error) {
    problems.push(`Copying to the clipboard failed${describeFailure(error instanceof Error ? error.message : String(error))}.`);
    return { method: "shown", problems };
  }
}

function describeFailure(detail: string): string {
  const firstLine = detail.trim().split("\n")[0]?.trim();
  return firstLine ? `: ${firstLine}` : "";
}
