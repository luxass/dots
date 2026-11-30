import { join } from "node:path";

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

type RexEnvironment = Partial<Record<"REX_BIN_DIR" | "REX_BLOCK" | "REX_SESSION", string>>;

/** Open a fresh Pi session in a new tab of the current Rex session. */
export async function openWorktreeInRex(
	exec: ExtensionAPI["exec"],
	path: string,
	env: RexEnvironment = process.env,
): Promise<void> {
	if (!env.REX_BLOCK || !env.REX_SESSION) throw new Error("Open Pi inside Rex to launch a new Rex tab.");
	const binary = env.REX_BIN_DIR ? join(env.REX_BIN_DIR, "rex") : "rex";
	const result = await exec(binary, [
		"--autostart=false", "run", `--session=${env.REX_SESSION}`, `--cwd=${path}`, "--keep-open", "--", "pi",
	], { timeout: 15_000 });
	if (result.code !== 0) throw new Error("Rex could not open a new Pi tab. Make sure the current Rex session still exists.");
}
