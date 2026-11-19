// Lumen Drift — boot and the frame loop.
// One job: own the canvas, the clock and the screens. Live play runs on
// requestAnimationFrame; a ?shot= URL stages one deterministic scene and
// paints exactly one frame, which is how the screenshots are taken.

import { FIELD } from './config.js';
import { makeAudio } from './audio.js';
import { makeInput } from './input.js';
import { createWorld, step, startRun, SCREEN_TITLE, SCREEN_PLAY, SCREEN_PAUSE, SCREEN_OVER } from './world.js';
import { render } from './render.js';
import { stageShot, shotSeed } from './shots.js';

const canvas = document.getElementById('game');
const ctx = canvas.getContext('2d');

function fitCanvas() {
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  const scale = Math.min(window.innerWidth / FIELD.width, window.innerHeight / FIELD.height);
  canvas.width = Math.floor(FIELD.width * dpr);
  canvas.height = Math.floor(FIELD.height * dpr);
  canvas.style.width = `${Math.floor(FIELD.width * scale)}px`;
  canvas.style.height = `${Math.floor(FIELD.height * scale)}px`;
  ctx.setTransform(canvas.width / FIELD.width, 0, 0, canvas.height / FIELD.height, 0, 0);
}

function bestFromStorage() {
  try {
    return Number.parseInt(window.localStorage.getItem('lumen-drift-best') || '0', 10) || 0;
  } catch {
    return 0;
  }
}

function saveBest(score) {
  try {
    window.localStorage.setItem('lumen-drift-best', String(score));
  } catch {
    // Storage may be unavailable; the best score is a convenience, not the game.
  }
}

const params = new URLSearchParams(window.location.search);
const shot = params.get('shot');
const seed = shotSeed(params);

if (shot) {
  fitCanvas();
  const world = stageShot(shot, seed);
  world.best = bestFromStorage();
  if (world.screen === SCREEN_OVER) world.best = world.score;
  render(ctx, world);
  document.title = `Lumen Drift — ${shot}`;
} else {
  const audio = makeAudio();
  const input = makeInput(canvas);
  input.unlockAudioOnGesture(audio);
  const world = createWorld((Date.now() % 2147483647) >>> 0);
  world.best = bestFromStorage();
  let last = performance.now();
  let savedBest = world.best;

  fitCanvas();
  window.addEventListener('resize', fitCanvas);

  function frame(now) {
    const dt = Math.min(0.05, Math.max(0.0001, (now - last) / 1000));
    last = now;
    const intent = input.poll();
    if (intent.mute) {
      world.muted = audio.toggleMute();
    }
    if (world.screen === SCREEN_TITLE) {
      step(world, dt, { moveX: 0, moveY: 0, switchPhase: false, useMouse: false, mouseX: null, mouseY: null }, null);
      if (intent.start) {
        audio.start();
        startRun(world);
      }
    } else if (world.screen === SCREEN_PLAY) {
      if (intent.pause) {
        world.screen = SCREEN_PAUSE;
      } else {
        step(world, dt, intent, audio);
        if (world.score > savedBest) {
          savedBest = world.score;
          saveBest(savedBest);
        }
        if (world.screen === SCREEN_OVER) saveBest(world.best);
      }
    } else if (world.screen === SCREEN_PAUSE) {
      if (intent.pause || intent.start) world.screen = SCREEN_PLAY;
      if (intent.restart) {
        audio.start();
        startRun(world);
      }
    } else if (world.screen === SCREEN_OVER) {
      step(world, dt, { moveX: 0, moveY: 0, switchPhase: false, useMouse: false, mouseX: null, mouseY: null }, null);
      if (intent.restart) {
        audio.start();
        startRun(world);
      }
    }
    render(ctx, world);
    requestAnimationFrame(frame);
  }
  requestAnimationFrame(frame);
}
