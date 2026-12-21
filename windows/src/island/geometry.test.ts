import { describe, expect, it } from "vitest";
import {
  activitySize,
  capsulePath,
  contentInsets,
  edgeLayoutGeometry,
  portraitEnd,
  portraitTextSize,
  stripEnds,
  notchMetrics,
  expandedHeight,
  expandedWidth,
  fitContent,
  hitShape,
  hoverPulse,
  makeGeometry,
  notchPath,
  peekSize,
  restingSize,
  restingWingWidth,
  SIDE_ACROSS,
  SIDE_FIGURE_COLUMNS,
  SIDE_MAX_THICKNESS,
  sideFigurePixel,
  sideFrame,
  sideStripSize,
  sideThickness,
} from "./geometry";

const screen = { width: 1920, height: 1080 };
const notch = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "notch", layout: "spacious" });
const capsule2x = makeGeometry({ screen, devicePixelRatio: 2, silhouette: "capsule", layout: "spacious" });
const capsule1x = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "capsule", layout: "spacious" });

describe("proportional content layout", () => {
  it("fits and centers the entire layout for wide, tall and small islands", () => {
    for (const width of [100, 200, 344, 600, 1000]) {
      for (const height of [48, 100, 146, 400, 800]) {
        const fit = fitContent({ width, height }, { width: 344, height: 146 });
        expect(fit.x).toBeGreaterThanOrEqual(-1e-10);
        expect(fit.y).toBeGreaterThanOrEqual(-1e-10);
        expect(344 * fit.scale + 2 * fit.x).toBeCloseTo(width);
        expect(146 * fit.scale + 2 * fit.y).toBeCloseTo(height);
      }
    }
  });

  it("honors custom height even for pages with a smaller natural height", () => {
    const geometry = makeGeometry({
      screen,
      devicePixelRatio: 1,
      silhouette: "notch",
      layout: "custom",
      customHeight: 500,
    });
    expect(expandedHeight(geometry, { hasRow: false, content: 146 })).toBe(500);
  });
});

describe("closed sizes (spec §1.4.1)", () => {
  it("capsule rests at 106 × 23.5 on 200% and 104 × 23 on 100%", () => {
    expect(restingSize(capsule2x)).toEqual({ width: 106, height: 23.5 });
    expect(restingSize(capsule1x)).toEqual({ width: 104, height: 23 });
  });

  it("simulated notch rests at 135 × 24, 223 with idle wings", () => {
    expect(restingSize(notch)).toEqual({ width: 135, height: 24 });
    expect(restingSize(notch, true)).toEqual({ width: 223, height: 24 });
  });

  it("grows each silhouette proportionally by just three percent on hover", () => {
    for (const geometry of [notch, capsule2x, capsule1x]) {
      const rest = restingSize(geometry);
      const hover = hoverPulse(geometry, rest);
      expect(hover.width / rest.width).toBeCloseTo(1.03);
      expect(hover.height / rest.height).toBeCloseTo(1.03);
    }
  });

  it("peeks at 340 × 86 hanging and 340 × 68 as a capsule", () => {
    expect(peekSize(notch)).toEqual({ width: 340, height: 86 });
    expect(peekSize(capsule2x)).toEqual({ width: 340, height: 68 });
  });
});

describe("open sizes (spec §1.4.2)", () => {
  it("lists are 560 × 328 hanging and 560 × 340 as a capsule", () => {
    expect(expandedWidth(notch)).toBe(560);
    expect(expandedHeight(notch, { hasRow: true })).toBe(328);
    expect(expandedHeight(capsule2x, { hasRow: true })).toBe(340);
  });

  it("music, timer and controls narrow to 400", () => {
    expect(expandedWidth(notch, { natural: 344 })).toBe(400);
  });

  it("compact preset is 480 × 244 hanging", () => {
    const compact = makeGeometry({ screen, devicePixelRatio: 1, silhouette: "notch", layout: "compact" });
    expect(expandedWidth(compact)).toBe(480);
    expect(expandedHeight(compact, { hasRow: true })).toBe(244);
  });

  it("the enlarged sessions page is 1180 × 864 on 1920 × 1080", () => {
    expect(expandedWidth(notch, { enlarged: true })).toBeCloseTo(1180, 0);
    expect(expandedHeight(notch, { hasRow: true, enlarged: true })).toBe(864);
  });
});

describe("outlines", () => {
  it("keep the same number of elements at every size so frames blend", () => {
    const count = (p: string) => p.split(/[MLCZ]/).length;
    expect(count(notchPath(135, 24))).toBe(count(notchPath(560, 328)));
    expect(count(capsulePath(106, 23.5, 2))).toBe(count(capsulePath(560, 340, 2)));
    expect(count(capsulePath(0, 0, 2))).toBe(count(capsulePath(560, 340, 2)));
  });

  it("hang from the top edge across the ears", () => {
    expect(notchPath(135, 24).startsWith("M0 0 L135 0")).toBe(true);
  });

  it("hit the body between the shoulders, from the very top", () => {
    const hit = hitShape(notch, { width: 560, height: 328 });
    expect(hit.rect).toEqual({ x: 14, y: 0, width: 532, height: 328 });
    expect(hit.bottomRadius).toBe(28);
    const cap = hitShape(capsule2x, { width: 106, height: 23.5 });
    expect(cap.rect.y).toBe(0);
    expect(cap.rect.height).toBeCloseTo(21.5, 5);
  });

  it("paint a notch where it hits, with the ears it flares out at the top", () => {
    const hit = hitShape(notch, { width: 560, height: 328 });
    expect(hit.painted).toEqual({ rect: hit.rect, topRadius: 0, bottomRadius: 28 });
    expect(hit.ears).toEqual({ width: 14, rise: 14 });
    // The ears are the ones the path draws: it comes up the side to `rise` and curves out to the corner.
    expect(notchPath(560, 328, notch.input)).toContain("L14 14");
    // A frame with no room for shoulders has no ears.
    expect(hitShape(notch, { width: 0, height: 0 }).ears).toBeUndefined();
  });

  it("paint a capsule without the strip above it that only the pointer reaches", () => {
    const cap = hitShape(capsule2x, { width: 106, height: 23.5 });
    const gap = capsule2x.floatingGap as number;
    expect(cap.painted.rect.y).toBe(gap);
    expect(cap.painted.rect.y + cap.painted.rect.height).toBeCloseTo(cap.rect.y + cap.rect.height, 5);
    expect(cap.painted.rect.x).toBe(cap.rect.x);
    expect(cap.painted.rect.width).toBe(cap.rect.width);
    // The painted capsule is round at the top too; the strip above it is square so a pointer pushed up still hits.
    expect(cap.painted.topRadius).toBe(cap.painted.bottomRadius);
    expect(cap.topRadius).toBe(0);
    expect(cap.ears).toBeUndefined();
  });
});

describe("custom island shape", () => {
  it("resizes the closed notch and preserves room for live activity wings", () => {
    const custom = makeGeometry({ ...notch.input, notchWidth: 260, notchHeight: 40 });
    expect(restingSize(custom)).toEqual({ width: 260, height: 40 });
    // The wings are as wide as the companion needs at this height, never narrower than a cover's.
    const wing = restingWingWidth(custom);
    expect(wing).toBeGreaterThanOrEqual(44);
    expect(restingSize(custom, true)).toEqual({ width: 260 + 2 * wing, height: 40 });
  });

  it("keeps the drawn contour and pointer area in sync", () => {
    const custom = makeGeometry({ ...notch.input, roundness: 0, shoulderWidth: 200, shoulderHeight: 150 });
    const size = { width: 560, height: 328 };
    const hit = hitShape(custom, size);
    expect(hit.rect).toEqual({ x: 28, y: 0, width: 504, height: 328 });
    expect(hit.bottomRadius).toBe(0);
    expect(notchPath(size.width, size.height, custom.input)).toContain("L532 328");
    expect(notchPath(size.width, size.height, custom.input)).toContain("L28 21");
    expect(hit.ears).toEqual({ width: 28, rise: 21 });
  });

  it("bounds extreme curves even on a zero-sized animation frame", () => {
    const contour = { roundness: 200, shoulderWidth: 300, shoulderHeight: 300 };
    for (const size of [
      { width: 0, height: 0 },
      { width: 10, height: 4 },
    ]) {
      expect(notchPath(size.width, size.height, contour)).not.toMatch(/NaN|Infinity/);
      const hit = hitShape(makeGeometry({ ...notch.input, ...contour }), size);
      expect(hit.rect.width).toBeGreaterThanOrEqual(0);
      expect(hit.bottomRadius).toBeGreaterThanOrEqual(0);
    }
  });

  it("applies capsule rounding to both the path and pointer area", () => {
    const custom = makeGeometry({ ...capsule1x.input, roundness: 0 });
    expect(hitShape(custom, restingSize(custom)).bottomRadius).toBe(0);
    expect(capsulePath(106, 24, 2, 0)).toContain("M4.5600000000000005 2");
  });
});

describe("content fits the configured silhouette", () => {
  it("preserves the default content spacing", () => {
    expect(contentInsets(notch, { width: 560, height: 328 })).toEqual({ horizontal: 28, bottom: 16 });
  });

  it("keeps content inside stretched sides and rounded bottom corners at every open width", () => {
    for (const width of [240, 360, 400, 600, 1180]) {
      for (const height of [140, 260, 640]) {
        const geometry = makeGeometry({ ...notch.input, shoulderWidth: 300, shoulderHeight: 300, roundness: 200 });
        const { horizontal, bottom } = contentInsets(geometry, { width, height });
        const { s, b } = notchMetrics(width, height, geometry.input);
        expect(horizontal).toBeGreaterThanOrEqual(s + 12);
        expect(width - 2 * horizontal).toBeGreaterThan(0);
        const dx = Math.max(0, s + b - horizontal);
        const dy = Math.max(0, b - bottom);
        expect(dx * dx + dy * dy).toBeLessThanOrEqual(b * b);
      }
    }
  });

  it("includes the capsule gap when reserving rounded bottom space", () => {
    const geometry = makeGeometry({ ...capsule1x.input, roundness: 200 });
    const insets = contentInsets(geometry, { width: 360, height: 260 });
    expect(insets.horizontal).toBe(42);
    expect(insets.bottom).toBe(30);
  });
});

describe("a notch on the bottom and side edges follows Notch fit", () => {
  const input = { ...notch.input, notchWidth: 265, notchHeight: 51 };

  it("keeps the top's geometry at the top and a capsule's for a capsule", () => {
    expect(edgeLayoutGeometry(notch.input, "top")).toEqual(notch);
    const floating = edgeLayoutGeometry(capsule1x.input, "left");
    expect(floating.edgeNotch).toBeUndefined();
    expect(floating.floatingGap).toBe(capsule1x.floatingGap);
  });

  it("keeps the top's notch on the bottom edge, at the same sizes", () => {
    for (const shoulderWidth of [20, 100, 300]) {
      for (const notchWidth of [100, 135, 400]) {
        const fit = { ...input, shoulderWidth, shoulderHeight: 300, notchWidth, notchHeight: 28 };
        const top = edgeLayoutGeometry(fit, "top");
        const bottom = edgeLayoutGeometry(fit, "bottom");
        expect(bottom).toEqual(top);
        expect(restingSize(bottom, true)).toEqual(restingSize(top, true));
        expect(activitySize(bottom, 40, 40)).toEqual(activitySize(top, 40, 40));
        expect(stripEnds(bottom)).toBe(0);
      }
    }
  });

  for (const edge of ["left", "right"] as const) {
    it(`takes its thickness and length from Notch fit on the ${edge} edge`, () => {
      const geometry = edgeLayoutGeometry(input, edge);
      expect(geometry.edgeNotch).toBe(true);
      expect(geometry.floatingGap).toBe(0);
      expect(geometry.floatingDrop).toBe(0);
      expect(geometry.stripHeight).toBe(51);
      expect(restingSize(geometry)).toEqual({ width: 265, height: 51 });
      // A short activity is as long as the resting island; a long one grows past it.
      expect(activitySize(geometry, 20, 40).width).toBe(265);
      expect(activitySize(geometry, 200, 400).width).toBeGreaterThan(400);
    });
  }

  it("keeps the content clear of ears of any length", () => {
    for (const shoulderWidth of [0, 100, 300]) {
      const geometry = edgeLayoutGeometry({ ...notch.input, shoulderWidth }, "right");
      const { s } = notchMetrics(1000, geometry.stripHeight, geometry.input);
      expect(stripEnds(geometry)).toBeCloseTo(s);
      // The activity's content (40 wide) plus its padding fits between the ears.
      const size = activitySize(
        edgeLayoutGeometry({ ...notch.input, shoulderWidth, notchWidth: 100 }, "right"),
        20,
        160,
      );
      expect(size.width - 2 * stripEnds(geometry)).toBeGreaterThanOrEqual(160 + 16);
    }
    expect(stripEnds(edgeLayoutGeometry({ ...notch.input, shoulderWidth: 0 }, "left"))).toBe(0);
    expect(stripEnds(notch)).toBe(0);
  });

  it("gives thicker upright strips more room and larger readings", () => {
    expect(portraitEnd(24)).toBe(13);
    expect(portraitEnd(64)).toBe(24);
    expect(portraitTextSize(24)).toBe(12);
    expect(portraitTextSize(51)).toBe(15);
    for (let thickness = 20; thickness < 64; thickness++) {
      expect(portraitEnd(thickness + 1)).toBeGreaterThanOrEqual(portraitEnd(thickness));
      expect(portraitTextSize(thickness + 1)).toBeGreaterThanOrEqual(portraitTextSize(thickness));
    }
  });
});

describe("a strip standing on a side edge keeps its content clear of the outline", () => {
  const sides = ["left", "right"] as const;

  it("is never thinner than a figure with even room needs, at any scale, and at most 64", () => {
    for (const dpr of [1, 1.25, 1.5, 1.75, 2, 2.5, 3]) {
      const least = sideThickness(0, dpr);
      const pixel = sideFigurePixel(dpr) / dpr;
      expect(least).toBeGreaterThanOrEqual(SIDE_FIGURE_COLUMNS * pixel + 2 * SIDE_ACROSS);
      expect(least).toBeLessThanOrEqual(SIDE_MAX_THICKNESS);
      // Notch fit only ever makes it thicker, up to the most a strip may be.
      expect(sideThickness(40, dpr)).toBe(Math.max(least, 40));
      expect(sideThickness(200, dpr)).toBe(SIDE_MAX_THICKNESS);
    }
  });

  it("thickens a thin notch and capsule on the side edges only", () => {
    const thin = { ...notch.input, notchHeight: 20, devicePixelRatio: 1.25 };
    for (const edge of sides) expect(edgeLayoutGeometry(thin, edge).stripHeight).toBe(sideThickness(20, 1.25));
    expect(edgeLayoutGeometry(thin, "bottom").stripHeight).toBe(20);
    const floating = { ...capsule1x.input, devicePixelRatio: 1.25 };
    const gap = makeGeometry(floating).floatingGap ?? 0;
    for (const edge of sides) {
      const g = edgeLayoutGeometry(floating, edge);
      expect(g.floatingGap).toBe(gap);
      expect(g.stripHeight - 2 * gap).toBe(sideThickness(makeGeometry(floating).stripHeight - 2 * gap, 1.25));
    }
  });

  it("starts the content past the ears and clear of rounded corners, with even room across", () => {
    for (const shoulderWidth of [0, 100, 300])
      for (const roundness of [0, 100, 200])
        for (const silhouette of ["notch", "capsule"] as const) {
          const geometry = edgeLayoutGeometry(
            { ...notch.input, silhouette, shoulderWidth, roundness, notchHeight: 64 },
            "right",
          );
          const size = sideStripSize(geometry, 120);
          const frame = sideFrame(geometry, size);
          expect(frame.inner).toBe(frame.body.thickness - 2 * SIDE_ACROSS);
          // Past a notch's ears or a capsule's shoulders, and at least the room across.
          expect(frame.end).toBeGreaterThanOrEqual(frame.body.ends + SIDE_ACROSS);
          // The content's corner, SIDE_ACROSS in, lies inside the rounded corner's circle.
          const r = Math.max(0, frame.body.farRadius - SIDE_ACROSS);
          const along = frame.end - frame.body.ends - SIDE_ACROSS;
          const across = frame.inner / 2 - (frame.body.thickness / 2 - SIDE_ACROSS - r);
          if (r > 0 && across > 0) expect(Math.hypot(Math.max(0, r - along), across)).toBeLessThanOrEqual(r + 0.01);
          expect(size.height).toBe(Math.max(Math.round(geometry.stripHeight * 1.4), Math.ceil(120 + 2 * frame.end)));
        }
  });

  it("draws figures in whole device pixels and grows them with a thicker strip", () => {
    for (const dpr of [1, 1.25, 1.5, 2]) {
      const thin = sideFrame(edgeLayoutGeometry({ ...notch.input, notchHeight: 20, devicePixelRatio: dpr }, "left"), {
        width: 0,
        height: 0,
      });
      const at = (t: number) =>
        sideFrame(edgeLayoutGeometry({ ...notch.input, notchHeight: t, devicePixelRatio: dpr }, "left"), {
          width: sideThickness(t, dpr),
          height: 200,
        });
      expect(Number.isInteger(Math.round(at(20).pixel * dpr * 1000) / 1000)).toBe(true);
      expect(at(20).pixel * SIDE_FIGURE_COLUMNS).toBeLessThanOrEqual(at(20).inner + 0.001);
      expect(at(64).pixel).toBeGreaterThanOrEqual(at(20).pixel);
      expect(thin.inner).toBe(0);
    }
  });
});

describe("Notch fit's width sets a side strip's length", () => {
  it("lengthens the upright strip with the notch's width, the content staying in its middle", () => {
    let last = 0;
    for (const notchWidth of [100, 135, 235, 400]) {
      const geometry = edgeLayoutGeometry({ ...notch.input, notchWidth }, "right");
      const size = sideStripSize(geometry, 60);
      expect(size.height).toBeGreaterThanOrEqual(notchWidth);
      expect(size.height).toBeGreaterThan(last);
      last = size.height;
    }
  });

  it.each(["left", "right"] as const)("applies capsule thickness adjustments on the %s edge", (edge) => {
    const size = (height: number) =>
      sideStripSize(edgeLayoutGeometry({ ...capsule1x.input, capsuleFit: { width: 0, height, drop: 0 } }, edge), 0);
    expect(size(4).width - size(-4).width).toBe(8);
  });

  it("follows Capsule fit's width the same way, and never cuts content short", () => {
    const narrow = sideStripSize(
      edgeLayoutGeometry({ ...capsule1x.input, capsuleFit: { width: -40, height: 0, drop: 0 } }, "left"),
      10,
    );
    const wide = sideStripSize(
      edgeLayoutGeometry({ ...capsule1x.input, capsuleFit: { width: 40, height: 0, drop: 0 } }, "left"),
      10,
    );
    expect(wide.height).toBeGreaterThan(narrow.height);
    const long = sideStripSize(edgeLayoutGeometry({ ...notch.input, notchWidth: 100 }, "right"), 500);
    expect(long.height).toBeGreaterThan(500);
  });
});
