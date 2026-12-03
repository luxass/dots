// End-to-end planning against real temporary Git repositories. Only ssh is
// faked; remote-tracking refs are written directly instead of fetching.

import assert from "node:assert/strict";
import { mkdtempSync, realpathSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { afterEach, test } from "node:test";
import { type BrowsePlan, type BrowseRequest, planBrowse } from "../browse-plan.ts";
import { GitBrowseError } from "../errors.ts";
import { createTestRepository, fakeFetch, ok, realRunner, recordingRunner, type TestRepository } from "./helpers.ts";

const HOME = "https://github.com/acme/widgets";

const cleanups: Array<() => void> = [];
afterEach(() => {
  for (const cleanup of cleanups.splice(0)) cleanup();
});

interface Fixture {
  repository: TestRepository;
  first: string;
  second: string;
}

/** main with two commits, pushed to a GitHub `origin` that main tracks. */
function fixture(): Fixture {
  const repository = createTestRepository();
  cleanups.push(repository.cleanup);
  repository.write("README.md");
  repository.write("src/app.ts");
  repository.write("src/lib/util.ts");
  repository.write("docs/guide.md");
  repository.write("docs/my guide.md");
  const first = repository.commit("first");
  repository.write("src/app.ts", "changed\n");
  const second = repository.commit("second");
  repository.git("tag", "v1.0", first);

  repository.git("remote", "add", "origin", "git@github.com:acme/widgets.git");
  repository.git("config", "branch.main.remote", "origin");
  repository.git("config", "branch.main.merge", "refs/heads/main");
  fakeFetch(repository, "origin", "main");
  repository.git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main");
  return { repository, first, second };
}

async function plan(repository: TestRepository, argument: string, extra: Partial<BrowseRequest> = {}): Promise<Extract<BrowsePlan, { kind: "url" }>> {
  const result = await planBrowse({ runner: realRunner, cwd: repository.root, argument, ...extra });
  assert.equal(result.kind, "url");
  return result as Extract<BrowsePlan, { kind: "url" }>;
}

async function rejects(repository: TestRepository, argument: string, pattern: RegExp, extra: Partial<BrowseRequest> = {}): Promise<void> {
  await assert.rejects(
    planBrowse({ runner: realRunner, cwd: repository.root, argument, ...extra }),
    (error) => error instanceof GitBrowseError && pattern.test(error.message),
  );
}

test("no argument opens the current branch's tree", async () => {
  const { repository } = fixture();
  const result = await plan(repository, "");
  assert.equal(result.url, `${HOME}/tree/main`);
  assert.equal(result.remoteName, "origin");
  assert.equal(result.remoteReason, "upstream remote");
  assert.deepEqual(result.notes, []);
});

test("`repo` opens the home page", async () => {
  const { repository } = fixture();
  assert.equal((await plan(repository, "repo")).url, HOME);
});

test("files, line ranges and directories", async () => {
  const { repository } = fixture();
  assert.equal((await plan(repository, "src/app.ts")).url, `${HOME}/blob/main/src/app.ts`);
  assert.equal((await plan(repository, "src/app.ts:7")).url, `${HOME}/blob/main/src/app.ts#L7`);
  assert.equal((await plan(repository, "src/app.ts:20-10")).url, `${HOME}/blob/main/src/app.ts#L10-L20`);
  assert.equal((await plan(repository, "src/lib")).url, `${HOME}/tree/main/src/lib`);
  assert.equal((await plan(repository, "src/lib/")).url, `${HOME}/tree/main/src/lib`);
  assert.equal((await plan(repository, '"docs/my guide.md"')).url, `${HOME}/blob/main/docs/my%20guide.md`);
  assert.equal((await plan(repository, ".")).url, `${HOME}/tree/main`);
});

test("paths are relative to pi's cwd, like a shell", async () => {
  const { repository } = fixture();
  const cwd = path.join(repository.root, "src");
  const inSrc = (argument: string) => planBrowse({ runner: realRunner, cwd, argument });
  assert.equal(((await inSrc("lib/util.ts")) as { url: string }).url, `${HOME}/blob/main/src/lib/util.ts`);
  assert.equal(((await inSrc("../README.md")) as { url: string }).url, `${HOME}/blob/main/README.md`);
  assert.equal(((await inSrc(path.join(repository.root, "docs"))) as { url: string }).url, `${HOME}/tree/main/docs`);
});

test("revisions open commit pages", async () => {
  const { repository, first, second } = fixture();
  assert.equal((await plan(repository, second.slice(0, 8))).url, `${HOME}/commit/${second}`);
  assert.equal((await plan(repository, "HEAD~1")).url, `${HOME}/commit/${first}`);
  assert.equal((await plan(repository, "v1.0")).url, `${HOME}/commit/${first}`);
  assert.deepEqual((await plan(repository, "HEAD")).notes, []);
});

test("a path wins over a revision with the same name", async () => {
  const { repository } = fixture();
  repository.git("tag", "docs");
  assert.equal((await plan(repository, "docs")).url, `${HOME}/tree/main/docs`);
});

test("a commit the remote lacks still opens, with a warning", async () => {
  const { repository } = fixture();
  repository.write("local.txt");
  const local = repository.commit("local only");
  const result = await plan(repository, "HEAD");
  assert.equal(result.url, `${HOME}/commit/${local}`);
  assert.match(result.notes.join("\n"), /not on any branch of origin.*may not exist yet/);
});

test("user errors: untracked paths, unknown text, lines on a directory", async () => {
  const { repository } = fixture();
  repository.write("scratch.txt");
  await rejects(repository, "scratch.txt", /does not track/);
  await rejects(repository, "scratch.txt:3", /does not track/);
  await rejects(repository, "missing.ts:3", /No tracked file named missing.ts/);
  await rejects(repository, "no-such-thing", /neither a tracked path nor a revision/);
  await rejects(repository, "src:3", /directory; line numbers need a file/);
  await rejects(repository, "../outside", /neither/);
});

test("an existing path outside the repository is named as such", async () => {
  const { repository } = fixture();
  const outside = realpathSync(mkdtempSync(path.join(tmpdir(), "pi-git-browse-outside-")));
  cleanups.push(() => rmSync(outside, { recursive: true, force: true }));
  await rejects(repository, outside, /outside this repository/);
});

test("arguments starting with - never reach Git as options", async () => {
  const { repository } = fixture();
  const { runner, calls } = recordingRunner();
  await assert.rejects(planBrowse({ runner, cwd: repository.root, argument: "--output=/tmp/x" }), /not supported/);
  for (const call of calls) {
    const separator = call.args.indexOf("--");
    const optionArgs = separator === -1 ? call.args : call.args.slice(0, separator);
    assert.ok(!optionArgs.includes("--output=/tmp/x"), `passed as option: git ${call.args.join(" ")}`);
  }
});

test("a tracked file whose name starts with - still works", async () => {
  const { repository } = fixture();
  repository.write("-dash.md");
  repository.commit("dash");
  fakeFetch(repository, "origin", "main");
  assert.equal((await plan(repository, "-dash.md")).url, `${HOME}/blob/main/-dash.md`);
});

test("branch names with slashes stay readable", async () => {
  const { repository } = fixture();
  repository.git("checkout", "--quiet", "-b", "feat/x");
  fakeFetch(repository, "origin", "feat/x");
  assert.equal((await plan(repository, "")).url, `${HOME}/tree/feat/x`);
  assert.equal((await plan(repository, "README.md")).url, `${HOME}/blob/feat/x/README.md`);
});

test("a branch with another name upstream uses the upstream name", async () => {
  const { repository } = fixture();
  repository.git("checkout", "--quiet", "-b", "dev");
  repository.git("config", "branch.dev.remote", "origin");
  repository.git("config", "branch.dev.merge", "refs/heads/develop");
  fakeFetch(repository, "origin", "develop");
  assert.equal((await plan(repository, "")).url, `${HOME}/tree/develop`);
});

test("a branch the remote lacks: home page, or the default branch for paths", async () => {
  const { repository } = fixture();
  repository.git("checkout", "--quiet", "-b", "local-work");

  const tree = await plan(repository, "");
  assert.equal(tree.url, HOME);
  assert.match(tree.notes.join("\n"), /local-work is not on origin.*home page/);

  const file = await plan(repository, "README.md");
  assert.equal(file.url, `${HOME}/blob/main/README.md`);
  assert.match(file.notes.join("\n"), /shows main, the remote's default branch/);

  repository.git("symbolic-ref", "--delete", "refs/remotes/origin/HEAD");
  const withoutDefault = await plan(repository, "README.md");
  assert.equal(withoutDefault.url, `${HOME}/blob/HEAD/README.md`);
  assert.match(withoutDefault.notes.join("\n"), /default branch is unknown, so this shows HEAD/);
});

test("detached HEAD uses the commit SHA", async () => {
  const { repository, first } = fixture();
  repository.git("checkout", "--quiet", "--detach", first);
  const tree = await plan(repository, "");
  assert.equal(tree.url, `${HOME}/tree/${first}`);
  assert.match(tree.notes.join("\n"), /Detached HEAD/);
  assert.equal((await plan(repository, "src/app.ts:2")).url, `${HOME}/blob/${first}/src/app.ts#L2`);
});

test("the push remote is preferred", async () => {
  const { repository } = fixture();
  repository.git("remote", "add", "fork", "https://github.com/me/widgets.git");
  repository.git("config", "branch.main.pushRemote", "fork");
  fakeFetch(repository, "fork", "main");
  const result = await plan(repository, "");
  assert.equal(result.url, "https://github.com/me/widgets/tree/main");
  assert.equal(result.remoteReason, "push remote");
});

test("several remotes and no rule: the user picks, or cancels", async () => {
  const { repository } = fixture();
  repository.git("remote", "rename", "origin", "github");
  repository.git("config", "--unset", "branch.main.remote");
  repository.git("remote", "add", "lab", "git@gitlab.com:acme/widgets.git");
  repository.git("remote", "add", "mirror", "/srv/git/widgets.git");
  fakeFetch(repository, "lab", "main");

  let offered: string[] = [];
  const picked = await plan(repository, "", {
    pickRemote: async (names) => {
      offered = names;
      return "lab";
    },
  });
  assert.deepEqual(offered, ["github", "lab"]);
  assert.equal(picked.url, "https://gitlab.com/acme/widgets/-/tree/main");
  assert.equal(picked.remoteReason, "picked");

  const cancelled = await planBrowse({ runner: realRunner, cwd: repository.root, argument: "", pickRemote: async () => undefined });
  assert.deepEqual(cancelled, { kind: "cancelled" });

  await rejects(repository, "", /Several remotes.*github, lab/);
});

test("no remotes, or only local ones, is a user error", async () => {
  const { repository } = fixture();
  repository.git("remote", "set-url", "origin", "/srv/git/widgets.git");
  await rejects(repository, "", /No remote has a web URL/);
  repository.git("remote", "remove", "origin");
  await rejects(repository, "", /no remotes/);
});

test("SSH config aliases are resolved with ssh -G", async () => {
  const { repository } = fixture();
  repository.git("remote", "set-url", "origin", "git@github-work:acme/widgets.git");
  const { runner, calls } = recordingRunner({ ssh: () => ok("user git\nhostname github.com\n") });
  const result = await planBrowse({ runner, cwd: repository.root, argument: "" });
  assert.deepEqual(result, { kind: "url", url: `${HOME}/tree/main`, remoteName: "origin", remoteReason: "upstream remote", notes: [] });
  assert.deepEqual(
    calls.filter((call) => call.command === "ssh"),
    [{ command: "ssh", args: ["-G", "github-work"] }],
  );
});

test("an unknown forge opens the home page and says why", async () => {
  const { repository } = fixture();
  repository.git("remote", "set-url", "origin", "https://code.example.com/acme/widgets.git");
  const result = await plan(repository, "src/app.ts");
  assert.equal(result.url, "https://code.example.com/acme/widgets");
  assert.match(result.notes.join("\n"), /No known web layout for code\.example\.com/);
  assert.deepEqual((await plan(repository, "repo")).notes, []);
});

test("outside a repository is a user error", async () => {
  const outside = realpathSync(mkdtempSync(path.join(tmpdir(), "pi-git-browse-plain-")));
  cleanups.push(() => rmSync(outside, { recursive: true, force: true }));
  await assert.rejects(planBrowse({ runner: realRunner, cwd: outside, argument: "" }), /Not inside a Git working tree/);
});
