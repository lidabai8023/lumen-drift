// Lumen Drift — keyboard, mouse and touch, reduced to game intent.
// One job: listen to the page and report what the player wants this frame:
// a move vector, an edge-triggered phase switch, and the menu keys. The
// world never sees a KeyboardEvent.

import { KEYS } from './config.js';

export function makeInput(canvas) {
  const keys = new Set();
  let mouseX = null;
  let mouseY = null;
  let mouseSeen = false;
  let switchQueued = false;
  let clickQueued = false;
  const pressed = new Set();

  function codeOf(e) { return e.code; }

  window.addEventListener('keydown', (e) => {
    if (['Space', 'ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'].includes(e.code)) {
      e.preventDefault();
    }
    if (!e.repeat) {
      pressed.add(e.code);
      if (KEYS.switchPhase.includes(e.code)) switchQueued = true;
    }
    keys.add(e.code);
  });
  window.addEventListener('keyup', (e) => keys.delete(e.code));
  window.addEventListener('blur', () => keys.clear());

  function point(e) {
    const rect = canvas.getBoundingClientRect();
    const scaleX = canvas.width / rect.width;
    const scaleY = canvas.height / rect.height;
    mouseX = (e.clientX - rect.left) * scaleX;
    mouseY = (e.clientY - rect.top) * scaleY;
    mouseSeen = true;
  }
  canvas.addEventListener('pointermove', point);
  canvas.addEventListener('pointerdown', (e) => {
    point(e);
    clickQueued = true;
    switchQueued = true;
  });
  canvas.addEventListener('touchstart', (e) => e.preventDefault(), { passive: false });

  function axis(neg, pos) {
    let v = 0;
    for (const c of neg) if (keys.has(c)) v -= 1;
    for (const c of pos) if (keys.has(c)) v += 1;
    return v;
  }

  return {
    // Call once per frame; returns the frame's intent and clears the edges.
    poll() {
      const moveX = axis(KEYS.left, KEYS.right);
      const moveY = axis(KEYS.up, KEYS.down);
      const useMouse = mouseSeen && moveX === 0 && moveY === 0;
      const out = {
        moveX,
        moveY,
        switchPhase: switchQueued,
        click: clickQueued,
        useMouse,
        mouseX,
        mouseY,
        start: KEYS.start.some((c) => pressed.has(c)) || clickQueued,
        restart: KEYS.restart.some((c) => pressed.has(c)) || clickQueued,
        pause: KEYS.pause.some((c) => pressed.has(c)),
        mute: KEYS.mute.some((c) => pressed.has(c)),
      };
      switchQueued = false;
      clickQueued = false;
      pressed.clear();
      return out;
    },
    unlockAudioOnGesture(audio) {
      const unlock = () => audio.unlock();
      window.addEventListener('pointerdown', unlock, { once: true });
      window.addEventListener('keydown', unlock, { once: true });
    },
  };
}
