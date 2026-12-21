import { describe, expect, it } from "vitest";
import { edgeLayoutGeometry, makeGeometry, SIDE_ACROSS, sideFrame, sideThickness } from "../island/geometry";
import { DEFAULT_SETTINGS, SIDE_FIGURES } from "../island/settings";
import { resolve } from "../shared/prefs";
import { EXTRAS, HATS, seeded } from "./clawd/costume";
import { grid, MOTIONS, pose, RATE, spriteExtent } from "./clawd/sprite";
import { figureBox, sideSessions } from "./SessionsSide";
import type { Session } from "./types";

const session = (id: string, phase: Session["phase"], extra: Partial<Session> = {}) =>
  ({ id, phase, provider: "claude", phaseSince: 0, ...extra }) as Session;

describe("the side strip's figures", () => {
  // Draws every case pixel by pixel: seconds on CI, past the 5 s default on a
  // busy 4-core laptop. A slow machine shouldn't fail it; a wrong pixel does.
  it("covers every pixel a figure draws in any motion within its extent", { timeout: 60_000 }, () => {
    for (const look of [
      { hat: "none", eyewear: "none", extra: "none" },
      { hat: HATS[HATS.length - 1], eyewear: "none", extra: "none" },
      { hat: "none", eyewear: "none", extra: EXTRAS[EXTRAS.length - 1] },
    ] as const) {
      for (const character of ["clawd", "codex", "gemini"] as const) {
        const costume = { ...seeded("extent", null, character), ...look };
        const e = spriteExtent(costume, character);
        for (const motion of MOTIONS)
          for (let step = 0; step < RATE * 2; step += 3)
            grid(costume, pose(motion, step / RATE, 7n, { bubbles: false }), character).forEach((row, y) =>
              row.forEach((c, x) => {
                if (!c) return;
                expect(x).toBeGreaterThanOrEqual(e.x);
                expect(x).toBeLessThan(e.x + e.columns);
                expect(y).toBeGreaterThanOrEqual(e.y);
                expect(y).toBeLessThan(e.y + e.rows);
              }),
            );
      }
    }
  });

  it("fits every figure across the strip in whole device pixels, with at most half the room kept", () => {
    for (const dpr of [1, 1.25, 1.5, 2]) {
      for (const notchHeight of [20, 64]) {
        const geometry = edgeLayoutGeometry(
          {
            ...makeGeometry({
              screen: { width: 1920, height: 1080 },
              devicePixelRatio: dpr,
              silhouette: "notch",
              layout: "compact",
            }).input,
            notchHeight,
          },
          "right",
        );
        const frame = sideFrame(geometry, { width: sideThickness(notchHeight, dpr), height: 300 });
        for (const extra of EXTRAS) {
          const costume = { ...seeded("fit", null, "clawd"), extra };
          const box = figureBox(costume, "clawd", frame, dpr);
          expect(box.width).toBeLessThanOrEqual(frame.inner + SIDE_ACROSS + 0.001);
          expect(Math.abs(box.fit.pixel * dpr - Math.round(box.fit.pixel * dpr))).toBeLessThan(1e-9);
        }
      }
    }
  });

  it("stands up for waiting sessions first, then those at work, stopped and done; idle and hidden ones stay out", () => {
    const list = sideSessions([
      session("done", "finished"),
      session("idle", "idle"),
      session("work", "runningTool"),
      session("hidden", "generating", { quiet: { mode: "hide", byFolder: false } }),
      session("limit", "limited"),
      session("ask", "waitingPermission"),
      session("muted", "generating", { quiet: { mode: "mute", byFolder: false } }),
    ]);
    expect(list.map((s) => s.id)).toEqual(["ask", "work", "muted", "limit", "done"]);
  });

  it("moves by default, and settings.json holds only the three choices", () => {
    expect(DEFAULT_SETTINGS.sideFigures).toBe("moving");
    expect(SIDE_FIGURES).toEqual(["moving", "still", "off"]);
    expect(resolve({ island: { sideFigures: "still" } } as never).island.sideFigures).toBe("still");
    expect(resolve({ island: { sideFigures: "dancing" } } as never).island.sideFigures).toBe("moving");
  });
});
