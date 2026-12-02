import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { visibleWidth } from "@earendil-works/pi-tui";
import { CurrentSessionSearcher } from "../current-session-search.ts";
import { FinderOverlay } from "../finder-overlay.ts";
import type { SearchHit } from "../hits.ts";
import { assistantEntry, userEntry } from "./fixtures.ts";

const plainTheme = {
  fg: (_color: string, text: string) => text,
  bg: (_color: string, text: string) => text,
  bold: (text: string) => text,
  getBgAnsi: (_color: string) => "",
};

const KEYS = {
  down: "\u001b[B",
  tab: "\t",
  enter: "\r",
  escape: "\u001b",
  ctrlS: "\u0013",
};

function makeOverlay(initialQuery: string): { overlay: FinderOverlay; result: () => SearchHit | undefined | "open" } {
  let outcome: SearchHit | undefined | "open" = "open";
  const entries = [
    userEntry("u1", null, "Explain the index worker"),
    assistantEntry("a1", "u1", "The index worker runs SQLite off the main thread.", [{ name: "bash", arguments: { command: "ls worker" } }]),
    userEntry("u2", "a1", "And the picker?"),
  ];
  const overlay = new FinderOverlay({
    tui: { terminal: { rows: 30 }, requestRender() {} } as never,
    theme: plainTheme as never,
    keybindings: { matches: () => false } as never,
    done: (hit) => {
      outcome = hit;
    },
    scope: "current",
    initialQuery,
    current: new CurrentSessionSearcher({
      sessionFile: "/tmp/s.jsonl",
      sessionId: "s",
      cwd: "/work",
      entries,
      activeEntryIds: new Set(["u1", "a1", "u2"]),
    }),
    index: undefined,
    currentSessionFile: "/tmp/s.jsonl",
    homeDirectory: "/home/me",
  });
  return { overlay, result: () => outcome };
}

describe("FinderOverlay", () => {
  it("renders every line within the given width", () => {
    const { overlay } = makeOverlay("worker");
    for (const width of [60, 100, 160]) {
      const lines = overlay.render(width);
      assert.ok(lines.length >= 14);
      for (const line of lines) {
        assert.ok(visibleWidth(line) <= width, `line wider than ${width}: ${JSON.stringify(line)}`);
      }
    }
    overlay.dispose();
  });

  it("shows the match count and opens the selected hit with Enter", () => {
    const { overlay, result } = makeOverlay("worker");
    assert.match(overlay.render(100).join("\n"), /3 matches/u);
    overlay.handleInput(KEYS.down);
    overlay.handleInput(KEYS.enter);
    const hit = result();
    assert.ok(hit !== "open" && hit !== undefined);
    assert.equal(hit.entryId, "a1");
    assert.equal(overlay.queryText, "worker");
  });

  it("cycles the role filter with Tab", () => {
    const { overlay } = makeOverlay("worker");
    overlay.handleInput(KEYS.tab);
    const text = overlay.render(100).join("\n");
    assert.match(text, /\[user\]/u);
    assert.match(text, /1 match\b/u);
    overlay.dispose();
  });

  it("stays in the current scope when no index is available", () => {
    const { overlay } = makeOverlay("worker");
    overlay.handleInput(KEYS.ctrlS);
    const text = overlay.render(100).join("\n");
    assert.match(text, /Find in this session/u);
    assert.match(text, /not available/u);
    overlay.dispose();
  });

  it("closes with Escape and returns nothing", () => {
    const { overlay, result } = makeOverlay("");
    overlay.handleInput(KEYS.escape);
    assert.equal(result(), undefined);
  });
});
