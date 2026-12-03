import assert from "node:assert/strict";
import { test } from "node:test";
import { GitBrowseError } from "../errors.ts";
import { chooseRemote, type RemoteChoice } from "../remote-choice.ts";

const origin = { name: "origin", url: "git@github.com:acme/widgets.git" };
const fork = { name: "fork", url: "git@github.com:me/widgets.git" };
const upstream = { name: "upstream", url: "https://gitlab.com/acme/widgets.git" };
const local = { name: "backup", url: "/srv/git/widgets.git" };

function chosenName(choice: RemoteChoice): string {
  assert.equal(choice.kind, "chosen");
  return choice.kind === "chosen" ? `${choice.remote.name} (${choice.reason})` : "";
}

test("the push remote wins over the upstream remote and origin", () => {
  assert.equal(chosenName(chooseRemote([origin, fork, upstream], { pushRemote: "fork", upstreamRemote: "upstream" })), "fork (push remote)");
});

test("the upstream remote wins over origin", () => {
  assert.equal(chosenName(chooseRemote([origin, upstream], { upstreamRemote: "upstream" })), "upstream (upstream remote)");
});

test("origin is used when the branch names no remote", () => {
  assert.equal(chosenName(chooseRemote([fork, origin], {})), "origin (default remote)");
});

test("the only web remote is used", () => {
  assert.equal(chosenName(chooseRemote([fork, local], {})), "fork (only remote)");
});

test("a configured remote without a web URL is skipped", () => {
  assert.equal(chosenName(chooseRemote([{ ...origin, url: "/srv/git/x" }, fork], { upstreamRemote: "origin" })), "fork (only remote)");
});

test("several remotes and no rule: ask", () => {
  const choice = chooseRemote([fork, upstream, local], { upstreamRemote: "missing" });
  assert.equal(choice.kind, "ask");
  assert.deepEqual(
    choice.kind === "ask" ? choice.candidates.map((candidate) => candidate.name) : [],
    ["fork", "upstream"],
  );
});

test("no remotes, or no web remotes, is a user error", () => {
  assert.throws(() => chooseRemote([], {}), (error) => error instanceof GitBrowseError && /no remotes/.test(error.message));
  assert.throws(() => chooseRemote([local], {}), (error) => error instanceof GitBrowseError && /web URL/.test(error.message));
});
