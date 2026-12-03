// The typewriter under your fingers, synthesised once (nothing to download). Same recipe as the Mac app:
// a type bar striking the platen for letters, a duller thud for space, a lighter tap for erasing,
// and for Enter the little bell and the carriage sliding back.
const Typewriter = (() => {
  let ctx = null, out = null, sounds = null, idle = 0;
  const prefs = { enabled: localStorage.getItem('tw.enabled') !== '0', volume: +(localStorage.getItem('tw.volume') ?? 0.4) };

  function rand(seed) { // mulberry32, in [-1, 1)
    let s = seed >>> 0;
    return () => { s = (s + 0x6D2B79F5) >>> 0; let t = s; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 2147483648 - 1; };
  }
  function buffer(seconds, sample) {
    const n = Math.floor(seconds * ctx.sampleRate), b = ctx.createBuffer(1, n, ctx.sampleRate), d = b.getChannelData(0);
    let peak = 0;
    for (let i = 0; i < n; i++) { d[i] = sample(i / ctx.sampleRate); peak = Math.max(peak, Math.abs(d[i])); }
    const g = peak > 0 ? 0.7 / peak : 1; // same loudness for every variant, with room to spare
    for (let i = 0; i < n; i++) d[i] *= g;
    return b;
  }
  // One key: a bright click, a short metallic ring, a low thump.
  function strike(seed, body, click = 1, pitch = 1) {
    const r = rand(seed * 7919);
    const ring = (1900 + 700 * Math.abs(r())) * pitch, ring2 = ring * (2.3 + 0.2 * r()), thump = (130 + 40 * r()) * pitch;
    const delay = 0.004 + 0.003 * Math.abs(r());
    let hp = 0, last = 0;
    return buffer(0.16, t => {
      const n = r(); hp = 0.85 * (hp + n - last); last = n;
      const tick = 0.35 * n * Math.exp(-t / 0.0015);
      if (t < delay) return tick;
      const u = t - delay;
      return tick + click * hp * Math.exp(-u / 0.004)
        + 0.22 * (Math.sin(2 * Math.PI * ring * u) + 0.5 * Math.sin(2 * Math.PI * ring2 * u)) * Math.exp(-u / 0.018)
        + body * 0.55 * Math.sin(2 * Math.PI * thump * u) * Math.exp(-u / 0.035);
    });
  }
  // Enter: a soft bell, then the carriage ratcheting back and knocking against its stop.
  function carriage(seed) {
    const r = rand(seed * 104729), slide = 0.34, stop = 0.06 + slide, teeth = [];
    for (let t = 0.06; t < stop; t += 0.011 + 0.03 * ((t - 0.06) / slide) ** 2) teeth.push(t);
    return buffer(1.4, t => {
      const n = r();
      let v = 0.18 * (Math.sin(2 * Math.PI * 2350 * t) + 0.35 * Math.sin(2 * Math.PI * 5870 * t)) * Math.exp(-t / 0.45);
      if (t > 0.06 && t < stop) v += 0.05 * n * Math.sin(Math.PI * (t - 0.06) / slide);
      for (const k of teeth) if (t >= k && t < k + 0.01) v += 0.3 * n * Math.exp(-(t - k) / 0.0012);
      if (t >= stop) { const u = t - stop; v += 0.9 * Math.sin(2 * Math.PI * 95 * u) * Math.exp(-u / 0.05) + 0.5 * n * Math.exp(-u / 0.004); }
      return v;
    });
  }
  function build() {
    ctx = new AudioContext({ latencyHint: 'interactive' });
    out = ctx.createGain(); out.gain.value = prefs.volume; out.connect(ctx.destination);
    sounds = {
      key: [1, 2, 3, 4, 5, 6, 7, 8].map(s => strike(s, 1)),
      space: [40, 41, 42, 43].map(s => strike(s, 1.8, 0.45, 0.7)),
      erase: [80, 81, 82, 83].map(s => strike(s, 0.5, 0.7, 1.25)),
      carriage: [120, 121].map(carriage),
    };
  }
  function play(kind) {
    if (!prefs.enabled) return;
    if (!ctx) build();
    if (ctx.state !== 'running') ctx.resume();
    const list = sounds[kind], src = ctx.createBufferSource(), gain = ctx.createGain(), pan = ctx.createStereoPanner();
    src.buffer = list[Math.floor(Math.random() * list.length)];
    gain.gain.value = 0.8 + Math.random() * 0.2;           // no two strikes alike
    pan.pan.value = (Math.random() * 2 - 1) * 0.12;
    src.connect(gain).connect(pan).connect(out);
    src.start();
    clearTimeout(idle);                                     // let the audio device sleep when you stop typing
    idle = setTimeout(() => ctx.suspend(), 20000);
  }
  // Which sound a key makes, or null for shortcuts and keys that don't type.
  function stroke(e) {
    if ((e.ctrlKey && !e.altKey) || e.metaKey) return null; // Ctrl+Alt is AltGr on Windows: it types @, {, €
    if (e.key === 'Enter') return e.repeat ? null : 'carriage';
    if (e.key === ' ') return 'space';
    if (e.key === 'Backspace' || e.key === 'Delete') return 'erase';
    return e.key.length === 1 ? 'key' : null;
  }
  function toggle() { prefs.enabled = !prefs.enabled; localStorage.setItem('tw.enabled', prefs.enabled ? '1' : '0'); return prefs.enabled; }
  return { play, stroke, toggle, get enabled() { return prefs.enabled; } };
})();
