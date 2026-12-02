import assert from "node:assert/strict";
import { test } from "node:test";
import { browserOpener, type DeliveryEnvironment, deliverUrl, isRemoteSession } from "../deliver-url.ts";
import { formatBrowseNotification } from "../notification.ts";
import { failed, ok, recordingRunner } from "./helpers.ts";

const URL = "https://github.com/acme/widgets/tree/main";

function environment(overrides: Partial<DeliveryEnvironment> & { copied?: string[] } = {}): DeliveryEnvironment {
  const copied = overrides.copied ?? [];
  return {
    runner: recordingRunner({ open: () => ok(), "xdg-open": () => ok() }).runner,
    cwd: "/",
    platform: "darwin",
    env: {},
    copyToClipboard: async (text) => {
      copied.push(text);
    },
    ...overrides,
  };
}

test("openers per platform", () => {
  assert.equal(browserOpener("darwin"), "open");
  assert.equal(browserOpener("linux"), "xdg-open");
  assert.equal(browserOpener("win32"), undefined);
});

test("SSH and mosh sessions count as remote", () => {
  assert.equal(isRemoteSession({ SSH_CONNECTION: "1.2.3.4 5 6.7.8.9 22" }), true);
  assert.equal(isRemoteSession({ SSH_CLIENT: "1.2.3.4 5 22" }), true);
  assert.equal(isRemoteSession({ MOSH_CONNECTION: "1" }), true);
  assert.equal(isRemoteSession({}), false);
});

test("locally, the URL is opened as one argument", async () => {
  const { runner, calls } = recordingRunner({ open: () => ok() });
  const delivery = await deliverUrl(URL, environment({ runner }));
  assert.deepEqual(delivery, { method: "opened", problems: [] });
  assert.deepEqual(calls, [{ command: "open", args: [URL] }]);
});

test("Linux uses xdg-open", async () => {
  const { runner, calls } = recordingRunner({ "xdg-open": () => ok() });
  await deliverUrl(URL, environment({ runner, platform: "linux" }));
  assert.deepEqual(calls, [{ command: "xdg-open", args: [URL] }]);
});

test("over SSH the URL is copied, not opened", async () => {
  const copied: string[] = [];
  const { runner, calls } = recordingRunner({ open: () => ok() });
  const delivery = await deliverUrl(URL, environment({ runner, copied, env: { SSH_CONNECTION: "x" } }));
  assert.deepEqual(delivery, { method: "copied", reason: "remote session", problems: [] });
  assert.deepEqual(copied, [URL]);
  assert.equal(calls.length, 0);
});

test("a failing opener falls back to the clipboard", async () => {
  const copied: string[] = [];
  const { runner } = recordingRunner({ "xdg-open": () => failed("no display\nmore") });
  const delivery = await deliverUrl(URL, environment({ runner, copied, platform: "linux" }));
  assert.equal(delivery.method, "copied");
  assert.deepEqual(delivery.problems, ["xdg-open failed: no display."]);
  assert.deepEqual(copied, [URL]);
});

test("when opening and copying both fail, the URL is only shown", async () => {
  const { runner } = recordingRunner({ open: () => failed("") });
  const delivery = await deliverUrl(
    URL,
    environment({
      runner,
      copyToClipboard: async () => {
        throw new Error("Clipboard unavailable");
      },
    }),
  );
  assert.deepEqual(delivery, { method: "shown", problems: ["open failed.", "Copying to the clipboard failed: Clipboard unavailable."] });
});

test("the notification names the action, remote, URL and notes", () => {
  const plan = { kind: "url" as const, url: URL, remoteName: "origin", remoteReason: "upstream remote", notes: [] };
  assert.deepEqual(formatBrowseNotification(plan, { method: "opened", problems: [] }), {
    message: `Opened in the browser (origin, upstream remote):\n${URL}`,
    level: "info",
  });

  const copied = formatBrowseNotification(
    { ...plan, notes: ["Branch x is not on origin (as of the last fetch), so this is the repository home page."] },
    { method: "copied", reason: "remote session", problems: [] },
  );
  assert.equal(copied.level, "warning");
  assert.equal(
    copied.message,
    `Copied to the clipboard (remote session); remote origin, upstream remote:\n${URL}\n• Branch x is not on origin (as of the last fetch), so this is the repository home page.`,
  );

  const shown = formatBrowseNotification(plan, { method: "shown", problems: ["open failed."] });
  assert.equal(shown.level, "warning");
  assert.match(shown.message, /^Could not open or copy the URL \(origin, upstream remote\):\n.*\n• open failed\.$/);
});
