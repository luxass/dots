import assert from "node:assert/strict";
import { test } from "node:test";
import { detectForge, type Forge, type WebRef } from "../forges.ts";

const main: WebRef = { kind: "branch", name: "main" };
const feature: WebRef = { kind: "branch", name: "feat/x" };
const commit: WebRef = { kind: "commit", sha: "0123456789abcdef0123456789abcdef01234567" };
const sha = "0123456789abcdef0123456789abcdef01234567";

function forge(host: string): Forge {
  const found = detectForge(host);
  assert.ok(found, `no forge for ${host}`);
  return found;
}

test("hosts map to forges", () => {
  assert.equal(forge("github.com").name, "GitHub");
  assert.equal(forge("github.example.com").name, "GitHub");
  assert.equal(forge("gitlab.com").name, "GitLab");
  assert.equal(forge("gitlab.internal.example").name, "GitLab");
  assert.equal(forge("bitbucket.org").name, "Bitbucket");
  assert.equal(forge("git.sr.ht").name, "SourceHut");
  assert.equal(forge("codeberg.org").name, "Gitea/Forgejo");
  assert.equal(forge("gitea.example.com").name, "Gitea/Forgejo");
  assert.equal(forge("forgejo.example.com").name, "Gitea/Forgejo");
  assert.equal(forge("GitHub.com").name, "GitHub");
  assert.equal(detectForge("example.com"), undefined);
  assert.equal(detectForge("dev.azure.com"), undefined);
});

test("GitHub URLs", () => {
  const github = forge("github.com");
  assert.equal(github.treePath(main), "/tree/main");
  assert.equal(github.filePath(main, "src/app.ts"), "/blob/main/src/app.ts");
  assert.equal(github.filePath(main, "src/app.ts", { start: 10, end: 10 }), "/blob/main/src/app.ts#L10");
  assert.equal(github.filePath(main, "src/app.ts", { start: 10, end: 20 }), "/blob/main/src/app.ts#L10-L20");
  assert.equal(github.directoryPath(main, "src/lib"), "/tree/main/src/lib");
  assert.equal(github.commitPath(sha), `/commit/${sha}`);
  assert.equal(github.treePath(commit), `/tree/${sha}`);
});

test("GitLab URLs", () => {
  const gitlab = forge("gitlab.com");
  assert.equal(gitlab.treePath(main), "/-/tree/main");
  assert.equal(gitlab.filePath(main, "a.ts", { start: 10, end: 10 }), "/-/blob/main/a.ts#L10");
  assert.equal(gitlab.filePath(main, "a.ts", { start: 10, end: 20 }), "/-/blob/main/a.ts#L10-20");
  assert.equal(gitlab.directoryPath(main, "src"), "/-/tree/main/src");
  assert.equal(gitlab.commitPath(sha), `/-/commit/${sha}`);
});

test("Bitbucket URLs", () => {
  const bitbucket = forge("bitbucket.org");
  assert.equal(bitbucket.treePath(main), "/src/main");
  assert.equal(bitbucket.filePath(main, "a.ts"), "/src/main/a.ts");
  assert.equal(bitbucket.filePath(main, "a.ts", { start: 10, end: 10 }), "/src/main/a.ts#lines-10");
  assert.equal(bitbucket.filePath(main, "a.ts", { start: 10, end: 20 }), "/src/main/a.ts#lines-10:20");
  assert.equal(bitbucket.directoryPath(main, "src"), "/src/main/src/");
  assert.equal(bitbucket.commitPath(sha), `/commits/${sha}`);
});

test("SourceHut URLs", () => {
  const sourcehut = forge("git.sr.ht");
  assert.equal(sourcehut.treePath(main), "/tree/main");
  assert.equal(sourcehut.filePath(main, "a.ts", { start: 10, end: 10 }), "/tree/main/item/a.ts#L10");
  assert.equal(sourcehut.filePath(main, "a.ts", { start: 10, end: 20 }), "/tree/main/item/a.ts#L10-20");
  assert.equal(sourcehut.directoryPath(main, "src"), "/tree/main/item/src");
  assert.equal(sourcehut.commitPath(sha), `/commit/${sha}`);
});

test("Gitea and Forgejo URLs name the ref kind", () => {
  const gitea = forge("codeberg.org");
  assert.equal(gitea.treePath(main), "/src/branch/main");
  assert.equal(gitea.treePath(commit), `/src/commit/${sha}`);
  assert.equal(gitea.filePath(main, "a.ts", { start: 10, end: 20 }), "/src/branch/main/a.ts#L10-L20");
  assert.equal(gitea.filePath(commit, "a.ts", { start: 3, end: 3 }), `/src/commit/${sha}/a.ts#L3`);
  assert.equal(gitea.directoryPath(main, "src"), "/src/branch/main/src");
  assert.equal(gitea.commitPath(sha), `/commit/${sha}`);
});

test("refs and paths are encoded per segment, keeping slashes", () => {
  const github = forge("github.com");
  assert.equal(github.treePath(feature), "/tree/feat/x");
  assert.equal(github.filePath({ kind: "branch", name: "fix/#12" }, "docs/my guide?.md"), "/blob/fix/%2312/docs/my%20guide%3F.md");
});
