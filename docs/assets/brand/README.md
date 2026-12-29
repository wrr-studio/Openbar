# Brand assets

The README's pictures look like [openbar.run](https://openbar.run) because they are rendered from it: the site's own pages, served by its dev server, recorded in Chrome.

| File | Use |
| --- | --- |
| `openbar-hero.gif` | The README banner, a nine-second loop at 1280 × 720 (16:9): the site's headline with the Openbar lockup on top, then a Linux, a Mac and a Windows screen side by side, each with the island opening where it sits there, and the voxel agents above them. |
| `openbar-hero.png` | A still of the banner, with all three islands open. |
| `social-preview.png` | The repository's social preview, 1280 × 640: the top half of that still. |
| `../readme/download/*.png` | The download buttons for Mac, Windows and Linux: the site's white button with each system's mark and its current version, at 3×, on a transparent background. |
| `../readme/social/x.png` | The X button (follow @_Openbar_): the same button with the X mark and the handle. |
| `../readme/agents/agents.png`, `../readme/terminals/terminals.png` | The site's agents and terminals sections, every tile at once, at 2×. |
| `../readme/openbar-demo.gif` | The demo as it plays on the site: all six chapters with their tabs and captions. |

## Rendering them again

You need a checkout of openbar-site, the site's repository, with its packages installed (`bun install`), next to this repository or named by `SITE_DIR`, plus Node, Google Chrome, gifski, and Python 3 with Pillow and NumPy.

```sh
bash docs/assets/brand/source/site/build.sh            # or: hero | buttons | grids | demo
```

`build.sh` uses the site's dev server: one already running for that checkout, or one it starts on port 4399 and stops at the end (it refuses to start when something else holds that port). `SITE_URL` points it at another one. A production build won't do, because the demo screen exposes the controls the hero needs only in dev.

`render.mjs` opens the site's home page in Chrome through the site's own `playwright-core`, hides what a README can't use (the nav, the page's buttons, the demo's Pause button) and records. Anything that moves is recorded in Chrome's virtual time: the page's clock, timers and animations stand still between two frames, so no frame comes out late or missing on a slow machine. `Math.random` is seeded, so the agents usually wear the same outfits from one run to the next.

- `hero`: the site's hero with its headline and figures, and three of its demo screens (`/screen`) in place of the MacBook. Every screen runs the app's own island on sample sessions. `systems.mjs` gives two of them a Windows and a Linux desktop and puts the island in the taskbar and on the side edge; it patches two files as the dev server sends them, and `render.mjs` patches the figures' places in `buddies/index.ts` the same way. Each stops with an error if the code it looks for has changed. The islands open one after another and close together, and `frames.py loop` fades the frames rendered after the loop's end into its first ones, so the loop has no seam. `STILL=5` renders only the frame at five seconds.
- `buttons`: a copy of the site's download button with each mark, label and version. The versions come from `Resources/Info.plist`, `windows/src-tauri/tauri.conf.json` and `windows/src-tauri/tauri.linux.conf.json`, so run `build.sh buttons` after a version bump. The site's white glow under the button is left out, since it would end in a hard edge at the picture's border, and a hairline keeps the white button visible on GitHub's light theme. `build.sh` prints each button's size; the widths in README.md are about 0.92 of those.
- `grids`: the agents and terminals sections in the site's reduced-motion layout, which puts the terminals in rows instead of the rolling strip. When an agent or a terminal joins, add it to the site first, then run `build.sh grids`.
- `demo`: a first run times each chapter, which plays until the demo screen reports that it has played through (18 seconds at most). The second run records it, walking through the chapter's stretch of scroll in that time so the line in its tab fills as it does on the site. The chapters play at 1.5× speed (`DEMO_SPEED`) to keep the GIF near 8 MB, and its last frames fade back into the first.

The GIFs are encoded with gifski at the best quality that fits their budget (6.5 MB for the hero, a little over 8 MB for the demo). Its lossy mode is never used, because it leaves ghosts of faded parts behind. `frames.py check` then compares every GIF frame with its source frame and fails below 30 dB.

The marks in the pictures belong to their owners; [the terminal marks' sources](../readme/terminals/SOURCES.md) list where each terminal's mark comes from. The lettering is the site's: Mona Sans, Geist Mono and the Saira wordmark, under the SIL Open Font License.
