// Lumen Drift — tuning, palette and field constants.
// One job: every number the game balances on lives here, so tuning never
// means hunting through logic. The game runs in a logical field of 960x640
// and scales to whatever window it is served in.

export const FIELD = { width: 960, height: 640 };

export const PHASE = { EMBER: 'ember', FROST: 'frost' };

export const PALETTE = {
  ember: '#ff9a3c',
  emberHot: '#ffd23c',
  emberDeep: '#ff5e3a',
  frost: '#4de3ff',
  frostHot: '#a5f3ff',
  frostDeep: '#3a86ff',
  rock: '#8d93a5',
  rockDeep: '#565d70',
  heart: '#ff5e8a',
  star: '#ffe066',
  ink: '#0a0e22',
  inkSoft: '#141a38',
  hud: '#eef2ff',
  hudDim: '#9aa5c8',
};

export const PLAYER = {
  radius: 16,
  speed: 430,
  switchCooldown: 0.22,
  invulnerableSeconds: 1.25,
  startHearts: 3,
  maxHearts: 3,
};

export const FALL = {
  baseSpeed: 135,
  speedPerLevel: 18,
  spawnInterval: 0.46,
  spawnIntervalMin: 0.2,
  spawnSpeedupPerLevel: 0.05,
  shardChance: 0.62,
  rockChance: 0.22,
  heartChance: 0.05,
  starChance: 0.11,
};

export const COMBO = {
  perMultiplier: 8,
  maxMultiplier: 5,
  drainSeconds: 4,
  shardPoints: 10,
  starPoints: 50,
};

export const SHOT = {
  startSeconds: 5,
  playSeconds: 26,
  surgeSeconds: 70,
  endSeconds: 600,
};

export const KEYS = {
  left: ['ArrowLeft', 'KeyA'],
  right: ['ArrowRight', 'KeyD'],
  up: ['ArrowUp', 'KeyW'],
  down: ['ArrowDown', 'KeyS'],
  switchPhase: ['Space', 'KeyJ', 'KeyX'],
  pause: ['KeyP', 'Escape'],
  start: ['Enter', 'Space'],
  restart: ['KeyR', 'Enter', 'Space'],
  mute: ['KeyM'],
};
