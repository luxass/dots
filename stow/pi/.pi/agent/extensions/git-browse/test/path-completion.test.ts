import assert from "node:assert/strict";
import { test } from "node:test";
import { completeArgument, completeTrackedPath, TrackedPathCompleter } from "../path-completion.ts";
import { failed, ok, recordingRunner } from "./helpers.ts";

const FILES = ["README.md", "package.json", "src/app.ts", "src/lib/util.ts", "src/lib/more/x.ts", "src/zeta.ts", "scripts/build.sh"];

function values(items: Array<{ value: string }> | null): string[] {
  return items?.map((item) => item.value) ?? [];
}

test("the top level lists `repo`, then directories, then files", () => {
  assert.deepEqual(values(completeArgument(FILES, "")), ["repo", "scripts/", "src/", "README.md", "package.json"]);
});

test("`repo` is offered only while it matches", () => {
  assert.deepEqual(values(completeArgument(FILES, "re")), ["repo"]);
  assert.deepEqual(values(completeArgument(FILES, "s")), ["scripts/", "src/"]);
});

test("a directory prefix lists its direct entries", () => {
  assert.deepEqual(values(completeTrackedPath(FILES, "src/")), ["src/lib/", "src/app.ts", "src/zeta.ts"]);
  assert.deepEqual(values(completeTrackedPath(FILES, "src/l")), ["src/lib/"]);
  assert.deepEqual(values(completeTrackedPath(FILES, "src/lib/")), ["src/lib/more/", "src/lib/util.ts"]);
});

test("labels show the entry name and kind", () => {
  assert.deepEqual(completeTrackedPath(FILES, "src/l"), [{ value: "src/lib/", label: "lib/", description: "directory" }]);
});

test("a ./ prefix is kept", () => {
  assert.deepEqual(values(completeTrackedPath(FILES, "./src/a")), ["./src/app.ts"]);
});

test("the list is capped", () => {
  const many = Array.from({ length: 80 }, (_, index) => `file-${String(index).padStart(2, "0")}.txt`);
  assert.equal(completeArgument(many, "file-", 50).length, 50);
});

test("the tracked-file list is cached briefly per cwd", async () => {
  let now = 1_000;
  const { runner, calls } = recordingRunner({ git: () => ok("a.ts\0src/b.ts\0") });
  const completer = new TrackedPathCompleter({ runner, cacheMs: 5_000, now: () => now });

  assert.deepEqual(values(await completer.complete("/repo", "src/")), ["src/b.ts"]);
  assert.deepEqual(values(await completer.complete("/repo", "a")), ["a.ts"]);
  assert.equal(calls.length, 1);
  assert.deepEqual(calls[0]?.args, ["--no-optional-locks", "ls-files", "-z"]);

  now += 6_000;
  await completer.complete("/repo", "");
  assert.equal(calls.length, 2);
  await completer.complete("/other", "");
  assert.equal(calls.length, 3);
});

test("outside a repository only `repo` is offered", async () => {
  const { runner } = recordingRunner({ git: () => failed("not a git repository", 128) });
  const completer = new TrackedPathCompleter({ runner });
  assert.deepEqual(values(await completer.complete("/tmp", "")), ["repo"]);
  assert.equal(await completer.complete("/tmp", "x"), null);
});
