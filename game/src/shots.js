// Lumen Drift — the screenshot scenes behind ?shot=start|play|surge|end.
// One job: stage a real frame. Each scene plays the true rules forward from
// a fresh world for a fixed number of steps, steered by a small autopilot
// (chase the nearest shard of the phase it can reach, keep clear of rocks,
// switch phase to match the shard it is chasing), so the frame is what a
// short game really looks like — and the same seed always gives the same one.

import { FIELD, PHASE, SHOT, PLAYER } from './config.js';
import {
  createWorld, step, startRun, switchPhase,
  SCREEN_TITLE, SCREEN_PLAY, SCREEN_OVER,
  KIND_SHARD, KIND_ROCK,
} from './world.js';

const SAMPLE = 1 / 30;
const SAFE_MARGIN = 26;

function nearestThreat(world) {
  let rock = null;
  for (const e of world.entities) {
    if (e.kind !== KIND_ROCK) continue;
    if (e.y < world.player.y - 260 || e.y > world.player.y) continue;
    if (!rock || e.y > rock.y) rock = e;
  }
  return rock;
}

function nearestShard(world) {
  let shard = null;
  for (const e of world.entities) {
    if (e.kind !== KIND_SHARD) continue;
    if (e.y > world.player.y + 10) continue;
    if (!shard || e.y > shard.y) shard = e;
  }
  return shard;
}

// Returns { moveX, moveY, switchPhase } for this frame. horizon is how far
// ahead, in seconds, the pilot checks for a rock in the way; a short horizon
// is a hurried player, and a hurried player gets caught.
function autopilot(world, horizon) {
  const p = world.player;
  const shard = nearestShard(world);
  const rock = nearestThreat(world);
  let wantPhase = p.phase;
  let targetX = FIELD.width / 2;
  let targetY = FIELD.height - 140;
  if (shard) {
    wantPhase = shard.phase;
    targetX = shard.x;
    targetY = Math.min(shard.y + 30, FIELD.height - 60);
  }
  if (rock) {
    const rockLeft = rock.x < p.x;
    const escape = rockLeft ? FIELD.width - 90 : 90;
    const closing = (p.y - rock.y) / Math.max(1, rock.vy);
    if (closing < horizon) targetX = escape;
  }
  const dx = targetX - p.x;
  const dy = targetY - p.y;
  const moveX = dx > 14 ? 1 : dx < -14 ? -1 : 0;
  const moveY = dy > 14 ? 1 : dy < -14 ? -1 : 0;
  return {
    moveX,
    moveY,
    switchPhase: wantPhase !== p.phase,
    useMouse: false,
    mouseX: null,
    mouseY: null,
  };
}

function runFor(world, seconds, horizon, audio) {
  const steps = Math.floor(seconds / SAMPLE);
  for (let i = 0; i < steps; i += 1) {
    if (world.screen === SCREEN_OVER) break;
    step(world, SAMPLE, autopilot(world, horizon), audio);
  }
}

// Stage the named scene on a fresh world and return the screen to draw.
export function stageShot(name, seed) {
  const world = createWorld(seed);
  if (name !== 'play' && name !== 'surge' && name !== 'end') {
    runFor(world, SHOT.startSeconds, 0.7, null);
    world.screen = SCREEN_TITLE;
    return world;
  }
  startRun(world);
  if (name === 'play') {
    runFor(world, SHOT.playSeconds, 0.7, null);
  } else if (name === 'surge') {
    runFor(world, SHOT.surgeSeconds, 0.85, null);
  } else {
    runFor(world, SHOT.endSeconds, 0.22, null);
  }
  if (world.screen !== SCREEN_OVER && name === 'end') {
    // A hurried pilot should have fallen by now; force the ending frame by
    // letting the rocks have their way a little longer.
    runFor(world, 120, 0.1, null);
  }
  return world;
}

export function shotSeed(query) {
  const seed = Number.parseInt(query.get('seed') || '7', 10);
  return Number.isFinite(seed) ? seed : 7;
}

export { PLAYER, PHASE };
