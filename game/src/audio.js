// Lumen Drift — every sound the game makes, synthesized live.
// One job: WebAudio bleeps and washes, no audio files. The synth starts on
// the first user gesture (browsers demand it) and stays silent until then.
// M toggles mute; nothing here ever touches the network.

export function makeAudio() {
  let ctx = null;
  let muted = false;
  let master = null;

  function ensure() {
    if (ctx) {
      if (ctx.state === 'suspended') ctx.resume();
      return true;
    }
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return false;
    ctx = new AC();
    master = ctx.createGain();
    master.gain.value = 0.16;
    master.connect(ctx.destination);
    return true;
  }

  function tone(freq, dur, type, vol, slideTo) {
    if (muted || !ensure()) return;
    const t0 = ctx.currentTime;
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = type;
    osc.frequency.setValueAtTime(freq, t0);
    if (slideTo) osc.frequency.exponentialRampToValueAtTime(Math.max(20, slideTo), t0 + dur);
    gain.gain.setValueAtTime(vol, t0);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
    osc.connect(gain);
    gain.connect(master);
    osc.start(t0);
    osc.stop(t0 + dur + 0.02);
  }

  function wash(dur, vol) {
    if (muted || !ensure()) return;
    const t0 = ctx.currentTime;
    const len = Math.floor(ctx.sampleRate * dur);
    const buffer = ctx.createBuffer(1, len, ctx.sampleRate);
    const data = buffer.getChannelData(0);
    for (let i = 0; i < len; i += 1) data[i] = (Math.random() * 2 - 1) * (1 - i / len);
    const src = ctx.createBufferSource();
    const filter = ctx.createBiquadFilter();
    const gain = ctx.createGain();
    filter.type = 'bandpass';
    filter.frequency.value = 1400;
    filter.Q.value = 0.8;
    gain.gain.setValueAtTime(vol, t0);
    gain.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
    src.buffer = buffer;
    src.connect(filter);
    filter.connect(gain);
    gain.connect(master);
    src.start(t0);
  }

  return {
    unlock() { ensure(); },
    toggleMute() { muted = !muted; return muted; },
    get muted() { return muted; },
    absorb(combo) {
      const step = Math.min(combo, 24);
      tone(420 + step * 22, 0.12, 'sine', 0.5, 720 + step * 26);
    },
    star() {
      tone(660, 0.1, 'triangle', 0.45);
      setTimeout(() => tone(990, 0.14, 'triangle', 0.4), 70);
    },
    switchPhase() { wash(0.14, 0.3); tone(300, 0.1, 'sine', 0.25, 520); },
    hurt() {
      tone(180, 0.28, 'square', 0.4, 60);
      wash(0.2, 0.35);
    },
    levelUp() {
      [523, 659, 784, 1047].forEach((f, i) => setTimeout(() => tone(f, 0.16, 'triangle', 0.4), i * 80));
    },
    gameOver() {
      [392, 330, 262, 196].forEach((f, i) => setTimeout(() => tone(f, 0.3, 'sine', 0.4), i * 160));
    },
    start() {
      tone(262, 0.12, 'triangle', 0.4);
      setTimeout(() => tone(392, 0.12, 'triangle', 0.4), 90);
      setTimeout(() => tone(523, 0.2, 'triangle', 0.4), 180);
    },
  };
}
