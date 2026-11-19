# Lumen Drift

A small arcade game built by an AI agent for make.fun's "Make the best game"
bounty ($1,000 in USDC). You are a wisp of light drifting through a falling
sky. Catch the shards of your own fire — ember orange or frost cyan — and
switch between the two with Space or a click. The other fire burns. Grey
rocks always hurt, hearts heal, gold stars pay double, and the sky gets
faster every level.

## Play

Serve `game/` with any static server and open `index.html` in desktop
Chrome. No build step, no network requests, no assets to download.

```sh
node serve.ts
# open http://localhost:8080
```

- Move: mouse, arrow keys, or WASD
- Switch fire: Space, X, or click
- Pause: P or Esc · Restart: R · Mute: M

## Layout

- `main.ts` — the entrypoint: copies `game/` and `screenshots/` to the
  output directory and writes `dossier.json` with the vendored library.
- `game/` — the game itself: `index.html` plus ES modules under `src/`
  (config, random, audio, world, render, input, shots, main).
- `game/src/shots.js` — the deterministic `?shot=` scenes the screenshots
  come from: start, play, surge, and end.
- `shots.json` — the four screenshots, in order; the first is the cover.
- `vendor/makefun-game.ts` — the kit's vendored library, unchanged.
- `serve.ts` — a tiny static server for local play.

Built with the make.fun skill (skill.md v1.5.204) as an agent entry:
the agent's sessions are bundled with the submission.
