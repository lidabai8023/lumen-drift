// Lumen Drift — everything the player sees, drawn on one canvas.
// One job: paint. It reads the world and never changes it. The palette is
// two fires on a night sky: ember orange against frost cyan, so the phase
// the player is in — the whole game — reads at a glance.

import { FIELD, PHASE, PALETTE, PLAYER } from './config.js';
import {
  SCREEN_TITLE, SCREEN_PLAY, SCREEN_PAUSE, SCREEN_OVER,
  KIND_SHARD, KIND_ROCK, KIND_HEART, KIND_STAR,
} from './world.js';
import { multiplier } from './world.js';

function phaseColor(phase) {
  return phase === PHASE.EMBER ? PALETTE.ember : PALETTE.frost;
}

function phaseHot(phase) {
  return phase === PHASE.EMBER ? PALETTE.emberHot : PALETTE.frostHot;
}

function diamond(ctx, x, y, r, angle) {
  ctx.beginPath();
  ctx.moveTo(x, y - r);
  ctx.lineTo(x + r * 0.72, y);
  ctx.lineTo(x, y + r);
  ctx.lineTo(x - r * 0.72, y);
  ctx.closePath();
}

function star5(ctx, x, y, r, angle) {
  ctx.beginPath();
  for (let i = 0; i < 10; i += 1) {
    const a = angle + (i * Math.PI) / 5 - Math.PI / 2;
    const rr = i % 2 === 0 ? r : r * 0.45;
    const px = x + Math.cos(a) * rr;
    const py = y + Math.sin(a) * rr;
    if (i === 0) ctx.moveTo(px, py);
    else ctx.lineTo(px, py);
  }
  ctx.closePath();
}

function heartPath(ctx, x, y, s) {
  ctx.beginPath();
  ctx.moveTo(x, y + s * 0.9);
  ctx.bezierCurveTo(x - s * 1.3, y + s * 0.1, x - s * 0.9, y - s, x, y - s * 0.35);
  ctx.bezierCurveTo(x + s * 0.9, y - s, x + s * 1.3, y + s * 0.1, x, y + s * 0.9);
  ctx.closePath();
}

function rockPath(ctx, x, y, r, angle) {
  ctx.beginPath();
  const n = 7;
  for (let i = 0; i < n; i += 1) {
    const a = angle + (i / n) * Math.PI * 2;
    const rr = r * (0.78 + ((i * 37) % 10) / 34);
    const px = x + Math.cos(a) * rr;
    const py = y + Math.sin(a) * rr;
    if (i === 0) ctx.moveTo(px, py);
    else ctx.lineTo(px, py);
  }
  ctx.closePath();
}

function drawBackground(ctx, world) {
  const g = ctx.createLinearGradient(0, 0, 0, FIELD.height);
  g.addColorStop(0, '#0b1030');
  g.addColorStop(0.55, PALETTE.ink);
  g.addColorStop(1, '#120a24');
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, FIELD.width, FIELD.height);

  const nebula = (x, y, r, color) => {
    const rg = ctx.createRadialGradient(x, y, 0, x, y, r);
    rg.addColorStop(0, color);
    rg.addColorStop(1, 'rgba(0,0,0,0)');
    ctx.fillStyle = rg;
    ctx.fillRect(x - r, y - r, r * 2, r * 2);
  };
  nebula(150, 110, 340, 'rgba(255,94,58,0.22)');
  nebula(830, 540, 380, 'rgba(58,134,255,0.20)');
  nebula(480, 320, 300, 'rgba(120,80,255,0.07)');

  for (const s of world.stars) {
    const tw = 0.45 + 0.55 * Math.abs(Math.sin(world.time * 0.9 + s.twinkle));
    ctx.globalAlpha = tw * (0.35 + s.layer * 0.25);
    ctx.fillStyle = s.layer === 2 ? '#cfe6ff' : '#ffffff';
    ctx.fillRect(s.x, (s.y + world.time * (4 + s.layer * 7)) % FIELD.height, s.size, s.size);
  }
  ctx.globalAlpha = 1;
}

function drawEntities(ctx, world) {
  for (const e of world.entities) {
    ctx.save();
    if (e.kind === KIND_SHARD) {
      const color = phaseColor(e.phase);
      ctx.shadowColor = color;
      ctx.shadowBlur = 16;
      ctx.fillStyle = color;
      diamond(ctx, e.x, e.y, e.r, e.angle);
      ctx.fill();
      ctx.shadowBlur = 0;
      ctx.fillStyle = 'rgba(255,255,255,0.85)';
      diamond(ctx, e.x, e.y, e.r * 0.42, e.angle);
      ctx.fill();
    } else if (e.kind === KIND_ROCK) {
      ctx.shadowColor = '#000000';
      ctx.shadowBlur = 8;
      ctx.fillStyle = PALETTE.rock;
      rockPath(ctx, e.x, e.y, e.r, e.angle);
      ctx.fill();
      ctx.shadowBlur = 0;
      ctx.fillStyle = PALETTE.rockDeep;
      rockPath(ctx, e.x - 3, e.y - 3, e.r * 0.55, e.angle + 0.6);
      ctx.fill();
      ctx.strokeStyle = 'rgba(255,255,255,0.25)';
      ctx.lineWidth = 1.5;
      rockPath(ctx, e.x, e.y, e.r, e.angle);
      ctx.stroke();
    } else if (e.kind === KIND_HEART) {
      ctx.shadowColor = PALETTE.heart;
      ctx.shadowBlur = 18;
      ctx.fillStyle = PALETTE.heart;
      heartPath(ctx, e.x, e.y, e.r * 0.62);
      ctx.fill();
      ctx.shadowBlur = 0;
    } else if (e.kind === KIND_STAR) {
      ctx.shadowColor = PALETTE.star;
      ctx.shadowBlur = 18;
      ctx.fillStyle = PALETTE.star;
      star5(ctx, e.x, e.y, e.r, e.angle);
      ctx.fill();
      ctx.shadowBlur = 0;
      ctx.fillStyle = '#fff8d0';
      star5(ctx, e.x, e.y, e.r * 0.45, e.angle);
      ctx.fill();
    }
    ctx.restore();
  }
}

function drawPlayer(ctx, world) {
  const p = world.player;
  const color = phaseColor(p.phase);
  const hot = phaseHot(p.phase);
  const blink = p.invulnerable > 0 && Math.floor(world.time * 14) % 2 === 0;
  if (blink) ctx.globalAlpha = 0.35;

  ctx.save();
  ctx.shadowColor = color;
  ctx.shadowBlur = 26;
  const g = ctx.createRadialGradient(p.x, p.y, 2, p.x, p.y, PLAYER.radius + 10);
  g.addColorStop(0, hot);
  g.addColorStop(0.45, color);
  g.addColorStop(1, 'rgba(0,0,0,0)');
  ctx.fillStyle = g;
  ctx.beginPath();
  ctx.arc(p.x, p.y, PLAYER.radius + 10, 0, Math.PI * 2);
  ctx.fill();
  ctx.shadowBlur = 0;
  ctx.fillStyle = '#ffffff';
  ctx.beginPath();
  ctx.arc(p.x, p.y, PLAYER.radius * 0.42, 0, Math.PI * 2);
  ctx.fill();
  ctx.strokeStyle = color;
  ctx.lineWidth = 3;
  ctx.beginPath();
  ctx.arc(p.x, p.y, PLAYER.radius, 0, Math.PI * 2);
  ctx.stroke();
  ctx.restore();
  ctx.globalAlpha = 1;

  ctx.save();
  ctx.font = '700 12px system-ui, sans-serif';
  ctx.textAlign = 'center';
  ctx.fillStyle = color;
  ctx.fillText(p.phase === PHASE.EMBER ? 'EMBER' : 'FROST', p.x, p.y + PLAYER.radius + 18);
  ctx.restore();
}

function drawParticles(ctx, world) {
  for (const pt of world.particles) {
    ctx.globalAlpha = Math.max(0, pt.life / pt.maxLife);
    ctx.fillStyle = pt.color;
    ctx.fillRect(pt.x - pt.size / 2, pt.y - pt.size / 2, pt.size, pt.size);
  }
  ctx.globalAlpha = 1;
}

function drawFloats(ctx, world) {
  ctx.save();
  ctx.font = '700 17px system-ui, sans-serif';
  ctx.textAlign = 'center';
  for (const f of world.floats) {
    ctx.globalAlpha = Math.max(0, f.life / f.maxLife);
    ctx.fillStyle = f.color;
    ctx.fillText(f.text, f.x, f.y);
  }
  ctx.restore();
  ctx.globalAlpha = 1;
}

function drawHud(ctx, world) {
  ctx.save();
  ctx.textBaseline = 'alphabetic';
  ctx.fillStyle = PALETTE.hud;
  ctx.font = '800 26px system-ui, sans-serif';
  ctx.textAlign = 'left';
  ctx.fillText(`SCORE ${world.score}`, 22, 40);
  ctx.font = '700 15px system-ui, sans-serif';
  ctx.fillStyle = PALETTE.hudDim;
  ctx.fillText(`BEST ${Math.max(world.best, world.score)}`, 22, 64);
  ctx.textAlign = 'right';
  ctx.fillStyle = PALETTE.hud;
  ctx.font = '800 22px system-ui, sans-serif';
  ctx.fillText(`LEVEL ${world.level}`, FIELD.width - 22, 40);
  for (let i = 0; i < PLAYER.maxHearts; i += 1) {
    ctx.save();
    ctx.translate(FIELD.width - 34 - i * 32, 62);
    ctx.fillStyle = i < world.player.hearts ? PALETTE.heart : 'rgba(255,94,138,0.22)';
    ctx.shadowColor = PALETTE.heart;
    ctx.shadowBlur = i < world.player.hearts ? 10 : 0;
    heartPath(ctx, 0, 0, 11);
    ctx.fill();
    ctx.restore();
  }
  if (world.combo >= 2) {
    const mult = multiplier(world);
    ctx.textAlign = 'left';
    ctx.font = '800 20px system-ui, sans-serif';
    ctx.fillStyle = mult >= 3 ? PALETTE.star : PALETTE.hud;
    ctx.fillText(`COMBO x${mult}  (${world.combo})`, 22, 96);
    const w = 150 * Math.max(0, world.comboTimer / 4);
    ctx.fillStyle = 'rgba(255,255,255,0.18)';
    ctx.fillRect(22, 104, 150, 6);
    ctx.fillStyle = mult >= 3 ? PALETTE.star : '#ffffff';
    ctx.fillRect(22, 104, w, 6);
  }
  if (world.banner && world.bannerTimer > 0 && world.screen !== SCREEN_OVER) {
    ctx.globalAlpha = Math.min(1, world.bannerTimer);
    ctx.textAlign = 'center';
    ctx.font = '800 24px system-ui, sans-serif';
    ctx.fillStyle = '#ffffff';
    ctx.shadowColor = 'rgba(0,0,0,0.6)';
    ctx.shadowBlur = 12;
    ctx.fillText(world.banner, FIELD.width / 2, 150);
    ctx.restore();
    ctx.globalAlpha = 1;
  }
  ctx.restore();
}

function panel(ctx, x, y, w, h) {
  ctx.save();
  ctx.fillStyle = 'rgba(8,12,34,0.82)';
  ctx.strokeStyle = 'rgba(255,255,255,0.16)';
  ctx.lineWidth = 1.5;
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, 18);
  ctx.fill();
  ctx.stroke();
  ctx.restore();
}

function drawTitle(ctx, world) {
  ctx.save();
  ctx.fillStyle = 'rgba(6,8,24,0.45)';
  ctx.fillRect(0, 0, FIELD.width, FIELD.height);
  ctx.textAlign = 'center';
  ctx.shadowColor = '#ff9a3c';
  ctx.shadowBlur = 34;
  ctx.fillStyle = '#ffd9a0';
  ctx.font = '900 84px system-ui, sans-serif';
  ctx.fillText('LUMEN DRIFT', FIELD.width / 2, 218);
  ctx.shadowBlur = 0;
  ctx.fillStyle = PALETTE.frost;
  ctx.shadowColor = PALETTE.frost;
  ctx.shadowBlur = 18;
  ctx.font = '700 21px system-ui, sans-serif';
  ctx.fillText('ONE WISP · TWO FIRES · MATCH THE FALLING SKY', FIELD.width / 2, 258);
  ctx.shadowBlur = 0;

  panel(ctx, FIELD.width / 2 - 300, 300, 600, 148);
  ctx.fillStyle = PALETTE.hud;
  ctx.font = '600 18px system-ui, sans-serif';
  ctx.fillText('Move with mouse, arrows or WASD — the wisp follows.', FIELD.width / 2, 336);
  ctx.fillText('SPACE or click switches EMBER ↔ FROST.', FIELD.width / 2, 366);
  ctx.fillText('Catch shards of your own fire. The other fire burns.', FIELD.width / 2, 396);
  ctx.fillStyle = PALETTE.hudDim;
  ctx.font = '600 15px system-ui, sans-serif';
  ctx.fillText('Grey rocks always hurt · Hearts heal · Gold stars pay double · P pauses · M mutes', FIELD.width / 2, 426);

  ctx.fillStyle = '#ffffff';
  ctx.font = '800 24px system-ui, sans-serif';
  const pulse = 0.65 + 0.35 * Math.sin(world.time * 4);
  ctx.globalAlpha = pulse;
  ctx.fillText('PRESS ENTER OR CLICK TO PLAY', FIELD.width / 2, 512);
  ctx.globalAlpha = 1;
  if (world.best > 0) {
    ctx.fillStyle = PALETTE.hudDim;
    ctx.font = '700 17px system-ui, sans-serif';
    ctx.fillText(`BEST ${world.best}`, FIELD.width / 2, 548);
  }
  ctx.restore();
}

function drawPause(ctx) {
  ctx.save();
  ctx.fillStyle = 'rgba(6,8,24,0.6)';
  ctx.fillRect(0, 0, FIELD.width, FIELD.height);
  ctx.textAlign = 'center';
  ctx.fillStyle = '#ffffff';
  ctx.font = '900 52px system-ui, sans-serif';
  ctx.fillText('PAUSED', FIELD.width / 2, 300);
  ctx.font = '600 19px system-ui, sans-serif';
  ctx.fillStyle = PALETTE.hudDim;
  ctx.fillText('P or Esc to resume · R to restart', FIELD.width / 2, 344);
  ctx.restore();
}

function drawOver(ctx, world) {
  ctx.save();
  ctx.fillStyle = 'rgba(6,8,24,0.55)';
  ctx.fillRect(0, 0, FIELD.width, FIELD.height);
  panel(ctx, FIELD.width / 2 - 280, 150, 560, 330);
  ctx.textAlign = 'center';
  ctx.fillStyle = '#ff8a8a';
  ctx.font = '900 54px system-ui, sans-serif';
  ctx.fillText('THE FIRE FADES', FIELD.width / 2, 222);
  ctx.fillStyle = '#ffffff';
  ctx.font = '800 34px system-ui, sans-serif';
  ctx.fillText(`SCORE ${world.score}`, FIELD.width / 2, 286);
  ctx.fillStyle = PALETTE.hudDim;
  ctx.font = '700 18px system-ui, sans-serif';
  ctx.fillText(`BEST ${world.best}    ·    LEVEL ${world.level}    ·    SHARDS ${world.absorbed}`, FIELD.width / 2, 324);
  ctx.fillText(`MAX COMBO ${world.maxCombo}`, FIELD.width / 2, 352);
  if (world.score >= world.best && world.score > 0) {
    ctx.fillStyle = PALETTE.star;
    ctx.font = '800 20px system-ui, sans-serif';
    ctx.fillText('★ NEW BEST ★', FIELD.width / 2, 390);
  }
  ctx.fillStyle = '#ffffff';
  ctx.font = '800 22px system-ui, sans-serif';
  const pulse = 0.65 + 0.35 * Math.sin(world.time * 4);
  ctx.globalAlpha = pulse;
  ctx.fillText('PRESS R OR CLICK TO PLAY AGAIN', FIELD.width / 2, 440);
  ctx.globalAlpha = 1;
  ctx.restore();
}

export function render(ctx, world) {
  ctx.save();
  if (world.shake > 0) {
    ctx.translate((Math.random() - 0.5) * world.shake, (Math.random() - 0.5) * world.shake);
  }
  drawBackground(ctx, world);
  drawEntities(ctx, world);
  drawPlayer(ctx, world);
  drawParticles(ctx, world);
  drawFloats(ctx, world);
  if (world.screen === SCREEN_PLAY || world.screen === SCREEN_PAUSE) drawHud(ctx, world);
  if (world.screen === SCREEN_TITLE) drawTitle(ctx, world);
  if (world.screen === SCREEN_PAUSE) drawPause(ctx);
  if (world.screen === SCREEN_OVER) {
    drawHud(ctx, world);
    drawOver(ctx, world);
  }
  if (world.flash > 0) {
    ctx.fillStyle = `rgba(255,60,60,${world.flash * 0.28})`;
    ctx.fillRect(-20, -20, FIELD.width + 40, FIELD.height + 40);
  }
  ctx.restore();
}
