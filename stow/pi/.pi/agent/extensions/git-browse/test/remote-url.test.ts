import assert from "node:assert/strict";
import { test } from "node:test";
import { needsSshHostLookup, parseRemoteUrl, toWebRepository } from "../remote-url.ts";
import { lookUpSshHostName, parseSshHostName } from "../ssh-host.ts";
import { failed, ok, recordingRunner } from "./helpers.ts";

function homeUrl(remoteUrl: string): string | undefined {
  const parsed = parseRemoteUrl(remoteUrl);
  return parsed ? toWebRepository(parsed).homeUrl : undefined;
}

test("HTTPS remotes drop credentials and .git, and keep a port", () => {
  assert.equal(homeUrl("https://github.com/acme/widgets.git"), "https://github.com/acme/widgets");
  assert.equal(homeUrl("https://user:secret@gitlab.example.com:8443/group/sub/repo.git/"), "https://gitlab.example.com:8443/group/sub/repo");
  assert.equal(homeUrl("https://token@github.com/acme/widgets"), "https://github.com/acme/widgets");
});

test("HTTP remotes stay HTTP", () => {
  assert.equal(homeUrl("http://gitea.local:3000/team/app.git"), "http://gitea.local:3000/team/app");
});

test("ssh:// and git+ssh:// become https and drop the SSH port", () => {
  assert.equal(homeUrl("ssh://git@github.com/acme/widgets.git"), "https://github.com/acme/widgets");
  assert.equal(homeUrl("ssh://git@gitlab.example.com:2222/group/repo.git"), "https://gitlab.example.com/group/repo");
  assert.equal(homeUrl("git+ssh://git@github.com/acme/widgets.git"), "https://github.com/acme/widgets");
});

test("git:// becomes https", () => {
  assert.equal(homeUrl("git://git.example.org/project.git"), "https://git.example.org/project");
});

test("scp-style remotes, with and without a user", () => {
  assert.equal(homeUrl("git@github.com:acme/widgets.git"), "https://github.com/acme/widgets");
  assert.equal(homeUrl("bitbucket.org:team/repo"), "https://bitbucket.org/team/repo");
  assert.equal(homeUrl("git@GitHub.com:acme/widgets/"), "https://github.com/acme/widgets");
  assert.equal(homeUrl("git@git.sr.ht:~user/project"), "https://git.sr.ht/~user/project");
});

test("Azure DevOps SSH remotes map to the _git web layout", () => {
  assert.equal(homeUrl("git@ssh.dev.azure.com:v3/org/project/repo"), "https://dev.azure.com/org/project/_git/repo");
  assert.equal(homeUrl("ssh://git@ssh.dev.azure.com/v3/org/My%20Project/repo"), "https://dev.azure.com/org/My%20Project/_git/repo");
  assert.equal(toWebRepository(parseRemoteUrl("git@ssh.dev.azure.com:v3/o/p/r")!).host, "dev.azure.com");
});

test("path segments are encoded", () => {
  assert.equal(homeUrl("git@example.com:team/my repo.git"), "https://example.com/team/my%20repo");
});

test("local paths, file:// and unknown schemes have no web URL", () => {
  for (const url of ["/srv/git/repo.git", "./relative/repo", "../repo", "file:///srv/git/repo.git", "C/x:y", "ftp://host/repo", "git@github.com:", ""]) {
    assert.equal(parseRemoteUrl(url), undefined, url);
  }
});

test("only dotless SSH hosts need an ssh config lookup", () => {
  assert.equal(needsSshHostLookup(parseRemoteUrl("git@github-work:acme/widgets.git")!), true);
  assert.equal(needsSshHostLookup(parseRemoteUrl("ssh://git@work-gitlab/group/repo")!), true);
  assert.equal(needsSshHostLookup(parseRemoteUrl("git@github.com:acme/widgets.git")!), false);
  assert.equal(needsSshHostLookup(parseRemoteUrl("git@localhost:repo")!), false);
  assert.equal(needsSshHostLookup(parseRemoteUrl("https://intranet/repo")!), false);
});

test("ssh -G output gives the real host name", () => {
  assert.equal(parseSshHostName("user git\nhostname github.com\nport 22\n"), "github.com");
  assert.equal(parseSshHostName("user git\n"), undefined);
});

test("the ssh alias lookup passes the alias as one plain argument", async () => {
  const { runner, calls } = recordingRunner({ ssh: () => ok("hostname gitlab.com\n") });
  assert.equal(await lookUpSshHostName(runner, "work-gitlab", "/"), "gitlab.com");
  assert.deepEqual(calls, [{ command: "ssh", args: ["-G", "work-gitlab"] }]);
});

test("aliases that look like options never reach ssh", async () => {
  const { runner, calls } = recordingRunner({ ssh: () => ok("hostname evil\n") });
  assert.equal(await lookUpSshHostName(runner, "-oProxyCommand=touch", "/"), undefined);
  assert.equal(calls.length, 0);
});

test("a failed ssh lookup returns undefined", async () => {
  const { runner } = recordingRunner({ ssh: () => failed() });
  assert.equal(await lookUpSshHostName(runner, "github-work", "/"), undefined);
});
