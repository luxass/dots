// The one notification /gitbrowse shows: what happened, which remote, the
// URL, and every fallback. Warning level whenever there is something to note.

import type { BrowsePlan } from "./browse-plan.ts";
import type { Delivery } from "./deliver-url.ts";

export interface BrowseNotification {
  message: string;
  level: "info" | "warning";
}

type UrlPlan = Extract<BrowsePlan, { kind: "url" }>;

export function formatBrowseNotification(plan: UrlPlan, delivery: Delivery): BrowseNotification {
  const remote = `${plan.remoteName}, ${plan.remoteReason}`;
  const headline = {
    opened: `Opened in the browser (${remote}):`,
    copied: `Copied to the clipboard${delivery.reason ? ` (${delivery.reason})` : ""}; remote ${remote}:`,
    shown: `Could not open or copy the URL (${remote}):`,
  }[delivery.method];

  const notes = [...plan.notes, ...delivery.problems];
  const lines = [headline, plan.url, ...notes.map((note) => `• ${note}`)];
  return { message: lines.join("\n"), level: notes.length > 0 ? "warning" : "info" };
}
