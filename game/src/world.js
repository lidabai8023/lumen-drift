// Lumen Drift — the world: state, spawning, movement, collisions, scoring.
// One job: the rules. It knows nothing about the canvas or the keyboard;
// input arrives as a small object and sound goes out through the audio
// handle (or null, when a screenshot scene is staged silently).

import { FIELD, PHASE, PLAYER, FALL, COMBO } from './config.js';
import { makeRng, range, chance, clamp } from './random.js';

export const SCREEN_TITLE = 'title';
export const SCREEN_PLAY = 'play';
export const SCREEN_PAUSE = 'pause';
export const SCREEN_OVER = 'over';

export const KIND_SHARD = 'shard';
export const KIND_ROCK = 'rock';
export const KIND_HEART = 'heart';
export const KIND_STAR = 'star';

export function createWorld(seed) {
  const rng = makeRng(seed);
  const stars = [];
  for (let layer = 0; layer < 3; layer += 1) {
    for (let i = 0; i < 64 - layer * 12; i += 1) {
      stars.push({
        x: rng() * FIELD.width,
        y: rng() * FIELD.height,
        layer,
        size: 0.6 + layer * 0.7 + rng() * 0.9,
        twinkle: rng() * Math.PI * 2,
      });
    }
  }
  return {
    rng,
    seed,
    screen: SCREEN_TITLE,
    time: 0,
    score: 0,
    best: 0,
    combo: 0,
    comboTimer: 0,
    level: 1,
    absorbed: 0,
    maxCombo: 0,
    shardsSeen: 0,
    player: {
      x: FIELD.width / 2,
      y: FIELD.height - 110,
      phase: PHASE.EMBER,
      switchCooldown: 0,
      invulnerable: 0,
      hearts: PLAYER.startHearts,
    },
    entities: [],
    particles: [],
    floats: [],
    stars,
    spawnTimer: 0.8,
    shake: 0,
    flash: 0,
    banner: null,
    bannerTimer: 0,
    muted: false,
  };
}

export function multiplier(world) {
  return Math.min(COMBO.maxMultiplier, 1 + Math.floor(world.combo / COMBO.perMultiplier));
}

function fallSpeed(world) {
  return FALL.baseSpeed + (world.level - 1) * FALL.speedPerLevel;
}

function spawnInterval(world) {
  return Math.max(
    FALL.spawnIntervalMin,
    FALL.spawnInterval - (world.level - 1) * FALL.spawnSpeedupPerLevel,
  );
}

function spawnOne(world) {
  const rng = world.rng;
  const speed = fallSpeed(world);
  const roll = rng();
  let kind = KIND_SHARD;
  if (roll > FALL.shardChance + FALL.rockChance + FALL.heartChance) kind = KIND_STAR;
  else if (roll > FALL.shardChance + FALL.rockChance) kind = KIND_HEART;
  else if (roll > FALL.shardChance) kind = KIND_ROCK;
  const entity = {
    kind,
    x: range(rng, 40, FIELD.width - 40),
    y: -30,
    vy: speed * range(rng, 0.85, 1.25),
    vx: range(rng, -24, 24),
    r: kind === KIND_ROCK ? range(rng, 20, 30) : kind === KIND_STAR ? 15 : 13,
    spin: range(rng, -1.6, 1.6),
    angle: rng() * Math.PI * 2,
    phase: chance(rng, 0.5) ? PHASE.EMBER : PHASE.FROST,
    born: world.time,
  };
  world.entities.push(entity);
}

function burst(world, x, y, color, count, speed) {
  for (let i = 0; i < count; i += 1) {
    const a = world.rng() * Math.PI * 2;
    const v = speed * (0.4 + world.rng() * 0.8);
    world.particles.push({
      x, y,
      vx: Math.cos(a) * v,
      vy: Math.sin(a) * v - 30,
      life: 0.45 + world.rng() * 0.35,
      maxLife: 0.8,
      color,
      size: 2 + world.rng() * 3.5,
    });
  }
}

function floatText(world, x, y, text, color) {
  world.floats.push({ x, y, text, color, life: 0.9, maxLife: 0.9 });
}

function damage(world, audio) {
  const p = world.player;
  if (p.invulnerable > 0 || world.screen !== SCREEN_PLAY) return;
  p.hearts -= 1;
  p.invulnerable = PLAYER.invulnerableSeconds;
  world.combo = 0;
  world.comboTimer = 0;
  world.shake = 14;
  world.flash = 0.55;
  burst(world, p.x, p.y, '#ff5e5e', 26, 260);
  floatText(world, p.x, p.y - 34, 'HIT!', '#ff8a8a');
  if (audio) audio.hurt();
  if (p.hearts <= 0) {
    world.screen = SCREEN_OVER;
    if (world.score > world.best) world.best = world.score;
    world.flash = 0.3;
    burst(world, p.x, p.y, '#ffffff', 60, 340);
    if (audio) audio.gameOver();
  }
}

function absorb(world, entity, audio) {
  const mult = multiplier(world);
  const points = COMBO.shardPoints * mult;
  world.score += points;
  world.combo += 1;
  world.comboTimer = COMBO.drainSeconds;
  world.absorbed += 1;
  if (world.combo > world.maxCombo) world.maxCombo = world.combo;
  const color = entity.phase === PHASE.EMBER ? '#ff9a3c' : '#4de3ff';
  burst(world, entity.x, entity.y, color, 14, 200);
  floatText(world, entity.x, entity.y - 14, `+${points}`, color);
  if (audio) audio.absorb(world.combo);
  const nextLevel = Math.floor(world.absorbed / 18) + 1;
  if (nextLevel > world.level) {
    world.level = nextLevel;
    world.banner = `LEVEL ${nextLevel} — THE SKY QUICKENS`;
    world.bannerTimer = 2.2;
    if (audio) audio.levelUp();
  }
}

export function switchPhase(world, audio) {
  const p = world.player;
  if (p.switchCooldown > 0) return false;
  p.phase = p.phase === PHASE.EMBER ? PHASE.FROST : PHASE.EMBER;
  p.switchCooldown = PLAYER.switchCooldown;
  const color = p.phase === PHASE.EMBER ? '#ff9a3c' : '#4de3ff';
  burst(world, p.x, p.y, color, 10, 150);
  if (audio) audio.switchPhase();
  return true;
}

// One simulation step. input: { moveX, moveY, switchPhase, mouseX, mouseY, useMouse }.
export function step(world, dt, input, audio) {
  world.time += dt;
  const p = world.player;
  if (p.switchCooldown > 0) p.switchCooldown -= dt;
  if (p.invulnerable > 0) p.invulnerable -= dt;
  if (world.shake > 0) world.shake = Math.max(0, world.shake - dt * 30);
  if (world.flash > 0) world.flash = Math.max(0, world.flash - dt * 1.6);
  if (world.bannerTimer > 0) world.bannerTimer -= dt;
  if (world.comboTimer > 0) {
    world.comboTimer -= dt;
    if (world.comboTimer <= 0) world.combo = 0;
  }

  if (input && input.switchPhase) switchPhase(world, audio);

  if (input) {
    if (input.useMouse && input.mouseX !== null) {
      const dx = input.mouseX - p.x;
      const dy = input.mouseY - p.y;
      const dist = Math.hypot(dx, dy);
      const maxStep = PLAYER.speed * dt;
      if (dist > 2) {
        const s = Math.min(1, maxStep / dist);
        p.x += dx * s;
        p.y += dy * s;
      }
    } else {
      p.x += (input.moveX || 0) * PLAYER.speed * dt;
      p.y += (input.moveY || 0) * PLAYER.speed * dt;
    }
  }
  p.x = clamp(p.x, 24, FIELD.width - 24);
  p.y = clamp(p.y, 60, FIELD.height - 24);

  if (world.screen === SCREEN_PLAY || world.screen === SCREEN_TITLE) {
    world.spawnTimer -= dt;
    if (world.spawnTimer <= 0) {
      spawnOne(world);
      world.spawnTimer = spawnInterval(world) * (0.75 + world.rng() * 0.5);
    }
  }

  const keep = [];
  for (const e of world.entities) {
    e.y += e.vy * dt;
    e.x += e.vx * dt + Math.sin(world.time * 1.4 + e.born) * 8 * dt;
    e.angle += e.spin * dt;
    if (e.x < 16) { e.x = 16; e.vx = Math.abs(e.vx); }
    if (e.x > FIELD.width - 16) { e.x = FIELD.width - 16; e.vx = -Math.abs(e.vx); }
    if (e.y > FIELD.height + 40) continue;
    const dx = e.x - p.x;
    const dy = e.y - p.y;
    const hit = Math.hypot(dx, dy) < e.r + PLAYER.radius - 4;
    if (hit && world.screen === SCREEN_PLAY) {
      if (e.kind === KIND_SHARD) {
        world.shardsSeen += 1;
        if (e.phase === p.phase) absorb(world, e, audio);
        else damage(world, audio);
        continue;
      }
      if (e.kind === KIND_ROCK) { damage(world, audio); continue; }
      if (e.kind === KIND_HEART) {
        if (p.hearts < PLAYER.maxHearts) {
          p.hearts += 1;
          floatText(world, e.x, e.y - 14, '+1 LIFE', '#ff5e8a');
        } else {
          world.score += 25;
          floatText(world, e.x, e.y - 14, '+25', '#ff5e8a');
        }
        burst(world, e.x, e.y, '#ff5e8a', 12, 170);
        if (audio) audio.star();
        continue;
      }
      if (e.kind === KIND_STAR) {
        const mult = multiplier(world);
        world.score += COMBO.starPoints * mult;
        world.combo += 1;
        world.comboTimer = COMBO.drainSeconds;
        burst(world, e.x, e.y, '#ffe066', 16, 220);
        floatText(world, e.x, e.y - 14, `+${COMBO.starPoints * mult}`, '#ffe066');
        if (audio) audio.star();
        continue;
      }
    }
    keep.push(e);
  }
  world.entities = keep;

  for (const pt of world.particles) {
    pt.life -= dt;
    pt.x += pt.vx * dt;
    pt.y += pt.vy * dt;
    pt.vy += 60 * dt;
  }
  world.particles = world.particles.filter((pt) => pt.life > 0);
  for (const f of world.floats) {
    f.life -= dt;
    f.y -= 42 * dt;
  }
  world.floats = world.floats.filter((f) => f.life > 0);
}

export function startRun(world) {
  world.screen = SCREEN_PLAY;
  world.score = 0;
  world.combo = 0;
  world.comboTimer = 0;
  world.level = 1;
  world.absorbed = 0;
  world.maxCombo = 0;
  world.shardsSeen = 0;
  world.entities = [];
  world.particles = [];
  world.floats = [];
  world.spawnTimer = 0.7;
  world.banner = 'MATCH THE FALLING SHARDS — SWITCH WITH SPACE';
  world.bannerTimer = 2.6;
  world.player.hearts = PLAYER.startHearts;
  world.player.invulnerable = 0;
  world.player.x = FIELD.width / 2;
  world.player.y = FIELD.height - 110;
}
