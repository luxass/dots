// /gitbrowse: open the current Git repository, a file, or a commit on its
// forge (GitHub, GitLab, ...) in the web browser.
//
//   /gitbrowse                 the current branch's tree page
//   /gitbrowse repo            the repository home page
//   /gitbrowse <path>[:N[-M]]  a tracked file (optionally with lines) or directory
//   /gitbrowse <revision>      a commit page
//
// This file only wires pi to the modules; see README.md for the layout.

import { copyToClipboard, type ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { planBrowse } from "./browse-plan.ts";
import { createPiCommandRunner } from "./command-runner.ts";
import { deliverUrl } from "./deliver-url.ts";
import { GitBrowseError } from "./errors.ts";
import { formatBrowseNotification } from "./notification.ts";
import { TrackedPathCompleter } from "./path-completion.ts";

export default function gitBrowseExtension(pi: ExtensionAPI): void {
  const runner = createPiCommandRunner(pi);
  const completer = new TrackedPathCompleter({ runner });
  // Argument completion gets no context, so remember the session's cwd.
  let sessionCwd = process.cwd();

  pi.on("session_start", (_event, ctx) => {
    sessionCwd = ctx.cwd;
  });

  pi.registerCommand("gitbrowse", {
    description: "Open the repository, a file (path:N-M), or a commit in the browser",
    getArgumentCompletions: (prefix) => completer.complete(sessionCwd, prefix),
    handler: async (args, ctx) => {
      try {
        const plan = await planBrowse({
          runner,
          cwd: ctx.cwd,
          argument: args,
          pickRemote: ctx.hasUI ? (names) => ctx.ui.select("Open which remote?", names) : undefined,
        });
        if (plan.kind === "cancelled") {
          ctx.ui.notify("gitbrowse: no remote picked.", "info");
          return;
        }

        const delivery = await deliverUrl(plan.url, {
          runner,
          cwd: ctx.cwd,
          platform: process.platform,
          env: process.env,
          copyToClipboard,
        });
        const notification = formatBrowseNotification(plan, delivery);
        ctx.ui.notify(notification.message, notification.level);
      } catch (error) {
        // Expected failures carry a message written for the user; anything
        // else still gets a one-line message rather than a stack trace.
        const message = error instanceof Error ? error.message : String(error);
        ctx.ui.notify(error instanceof GitBrowseError ? `gitbrowse: ${message}` : `gitbrowse failed: ${message}`, "error");
      }
    },
  });
}
