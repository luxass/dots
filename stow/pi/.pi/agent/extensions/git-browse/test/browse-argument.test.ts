import assert from "node:assert/strict";
import { test } from "node:test";
import { normaliseLineRange, parseBrowseArgument } from "../browse-argument.ts";
import { GitBrowseError } from "../errors.ts";

test("no argument means the current branch", () => {
  assert.deepEqual(parseBrowseArgument(""), { kind: "current-branch" });
  assert.deepEqual(parseBrowseArgument("   "), { kind: "current-branch" });
});

test("`repo` means the repository home page", () => {
  assert.deepEqual(parseBrowseArgument("repo"), { kind: "repo-home" });
  assert.deepEqual(parseBrowseArgument(" repo "), { kind: "repo-home" });
});

test("a line suffix makes a file-with-lines argument", () => {
  assert.deepEqual(parseBrowseArgument("src/app.ts:12"), {
    kind: "file-lines",
    path: "src/app.ts",
    lines: { start: 12, end: 12 },
  });
  assert.deepEqual(parseBrowseArgument("src/app.ts:10-20"), {
    kind: "file-lines",
    path: "src/app.ts",
    lines: { start: 10, end: 20 },
  });
});

test("a reversed line range is normalised", () => {
  assert.deepEqual(parseBrowseArgument("a.ts:20-10"), { kind: "file-lines", path: "a.ts", lines: { start: 10, end: 20 } });
});

test("line 0 is rejected as a user error", () => {
  assert.throws(() => parseBrowseArgument("a.ts:0"), GitBrowseError);
  assert.throws(() => normaliseLineRange(3, 0), /start at 1/);
});

test("other text is a path or a revision", () => {
  assert.deepEqual(parseBrowseArgument("HEAD~2"), { kind: "path-or-revision", text: "HEAD~2" });
  assert.deepEqual(parseBrowseArgument("src/"), { kind: "path-or-revision", text: "src/" });
  // A colon without digits is not a line suffix.
  assert.deepEqual(parseBrowseArgument("notes:draft"), { kind: "path-or-revision", text: "notes:draft" });
});

test("surrounding quotes are removed", () => {
  assert.deepEqual(parseBrowseArgument('"docs/my guide.md"'), { kind: "path-or-revision", text: "docs/my guide.md" });
  assert.deepEqual(parseBrowseArgument("'a b.md:3'"), { kind: "file-lines", path: "a b.md", lines: { start: 3, end: 3 } });
});
