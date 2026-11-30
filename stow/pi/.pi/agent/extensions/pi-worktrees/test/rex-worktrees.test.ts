import assert from "node:assert/strict";
import { test } from "node:test";

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

import { openWorktreeInRex } from "../rex-worktrees.ts";

const path = "/tmp/worktree with spaces; echo not-a-command";
const env = { REX_BIN_DIR: "/tmp/Rex Bin", REX_SESSION: "session:dev", REX_BLOCK: "block:pi" };

test("opens a new Pi tab in the current Rex session and passes paths as arguments", async () => {
	let called = false;
	const exec: ExtensionAPI["exec"] = async (file, args, options) => {
		called = true;
		assert.equal(file, "/tmp/Rex Bin/rex");
		assert.deepEqual(args, [
			"--autostart=false", "run", "--session=session:dev", `--cwd=${path}`, "--keep-open", "--", "pi",
		]);
		assert.equal(options?.timeout, 15_000);
		return { code: 0, stdout: "", stderr: "", killed: false, truncated: false };
	};
	await openWorktreeInRex(exec, path, env);
	assert.ok(called);
});

test("refuses to start Rex outside a Rex pane and reports a failed launch", async () => {
	await assert.rejects(openWorktreeInRex(async () => assert.fail("must not launch Rex"), path, {}), /inside Rex/);
	await assert.rejects(openWorktreeInRex(async () => ({
		code: 1, stdout: "", stderr: "private server details", killed: false, truncated: false,
	}), path, env), /could not open a new Pi tab/);
});
