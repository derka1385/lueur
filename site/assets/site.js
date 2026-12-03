/* Lueur — site behaviour. Every scene is optional: a module runs only if its element is on the page. */
(() => {
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const root = document.documentElement;
  const gsap = window.gsap, ST = window.ScrollTrigger;
  const motion = !reduce && !!gsap && !!ST;
  root.classList.add('js', motion ? 'motion' : 'motion-off');

  /* ---------- On Windows, the lit download is the Windows one, and it comes first ---------- */
  if (/Windows/i.test(navigator.userAgent)) {
    document.querySelectorAll('.btn[data-os], .platform[data-os] .btn').forEach(b => {
      const win = (b.dataset.os ?? b.closest('.platform').dataset.os) === 'win';
      b.classList.toggle('lamp', win); b.classList.toggle('ghost', !win);
      if (win && b.dataset.os) b.parentElement.prepend(b);
    });
  }
  const $ = (s, c = document) => c.querySelector(s);
  const $$ = (s, c = document) => [...c.querySelectorAll(s)];

  /* ---------- Smooth scroll, synced with ScrollTrigger ---------- */
  let lenis = null;
  if (motion) {
    gsap.registerPlugin(ST);
    if (window.Lenis) {
      lenis = new Lenis({ lerp: 0.11, smoothWheel: true });
      lenis.on('scroll', ST.update);
      gsap.ticker.add(t => lenis.raf(t * 1000));
      gsap.ticker.lagSmoothing(0);
    }
  }
  $$('a[href^="#"]').forEach(a => a.addEventListener('click', e => {
    const target = $(a.getAttribute('href'));
    if (!target) return;
    e.preventDefault();
    if (lenis) lenis.scrollTo(target, { offset: -80, duration: 1.2 });
    else target.scrollIntoView({ behavior: reduce ? 'auto' : 'smooth' });
  }));

  /* ---------- The nav steps aside while you read, comes back when you scroll up ---------- */
  const nav = $('.nav');
  if (nav) {
    let last = scrollY;
    addEventListener('scroll', () => {
      const y = scrollY;
      nav.classList.toggle('away', y > 240 && y > last + 4);
      if (y < last - 4 || y < 240) nav.classList.remove('away');
      last = y;
    }, { passive: true });
  }

  /* ---------- Reveals ---------- */
  if (motion) {
    ST.batch('[data-reveal]', {
      start: 'top 88%',
      once: true,
      onEnter: els => gsap.to(els, { opacity: 1, y: 0, filter: 'blur(0px)', duration: 1, ease: 'expo.out', stagger: 0.07 }),
    });
    // Screens grow into place, then dim as they leave (only where marked).
    $$('[data-zoom]').forEach(el => {
      gsap.fromTo(el, { scale: 0.86 }, { scale: 1, ease: 'none', scrollTrigger: { trigger: el, start: 'top 95%', end: 'top 35%', scrub: true } });
      gsap.to(el, { opacity: 0.28, ease: 'none', scrollTrigger: { trigger: el, start: 'bottom 40%', end: 'bottom top', scrub: true } });
    });
  }

  /* ---------- The lamp demo ---------- */
  const stage = $('#stage');
  if (stage) lampDemo(stage);

  function lampDemo(stage) {
    const layers = $$('.paper', stage);
    const passage = [
      ['La mémoire chez Bergson\n\n', 'h'],
      ['Pour Bergson, '], ['la mémoire n\'est pas un tiroir', 'bleu'], [' où l\'on range des souvenirs. Elle est la durée elle-même : ce qui fait que le passé continue d\'agir dans le présent.\n\n'],
      ['Bergson distingue '], ['la mémoire-habitude', 'jaune'], [', qui répète un geste appris, et '], ['la mémoire pure', 'rouge'], [', qui garde chaque moment dans ce qu\'il a d\'unique.\n\n'],
      ['Quand j\'écris ce devoir, je ne fais pas que juxtaposer des idées : je les '], ['tisse', 'b'], [' ensemble. '], ['Le passé ne s\'efface pas, il se prolonge.', 'vert'], [' C\'est pourquoi chaque phrase que j\'écris garde un peu de lumière.'],
    ];
    const script = [];
    for (const [t, k] of passage) for (const ch of t) script.push({ ch, k: k || null });
    let text = [], charW = 10, lineH = 34, cols = 60, colX = 0, lastLine = 0;
    const esc = s => s.replace(/[&<>]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]));

    function measure() {
      const small = innerWidth < 640;
      const fs = small ? 14.5 : 17;
      lineH = small ? 30 : 34;
      stage.style.setProperty('--fs', fs + 'px');
      stage.style.setProperty('--lh', lineH + 'px');
      const probe = document.createElement('span');
      probe.style.cssText = `position:absolute;visibility:hidden;white-space:pre;font:400 ${fs}px var(--machine)`;
      probe.textContent = 'M'.repeat(50);
      stage.appendChild(probe);
      charW = probe.getBoundingClientRect().width / 50;
      probe.remove();
      const colW = Math.min(660, stage.clientWidth - 40);
      cols = Math.max(20, Math.floor(colW / charW));
      colX = Math.round((stage.clientWidth - cols * charW) / 2);
      stage.style.setProperty('--col-x', colX + 'px');
      stage.style.setProperty('--col-w', (cols * charW) + 'px');
    }
    function wrap() {
      const lines = [[]];
      let i = 0;
      while (i < text.length) {
        if (text[i].ch === '\n') { lines.push([]); i++; continue; }
        let j = i;
        while (j < text.length && text[j].ch !== ' ' && text[j].ch !== '\n') j++;
        while (j < text.length && text[j].ch === ' ') j++;
        let line = lines[lines.length - 1];
        const word = [];
        for (let k = i; k < j; k++) word.push(k);
        if (line.length && line.length + word.filter(k => text[k].ch !== ' ').length > cols) { lines.push([]); line = lines[lines.length - 1]; }
        line.push(...word);
        i = j;
      }
      return lines;
    }
    function render(glide) {
      const lines = wrap();
      const html = layer => lines.map(line => {
        let out = '', run = '', cls = null;
        const flush = () => { if (run) out += cls ? `<span class="${cls}">${esc(run)}</span>` : (layer === 2 ? `<span class="g">${esc(run)}</span>` : esc(run)); run = ''; };
        for (const k of line) {
          const st = text[k].k;
          let c = st === 'h' || st === 'b' ? 'b' : st ? `n c-${st}` : null;
          if (layer === 2 && c === 'b') c = 'g';
          if (c !== cls) { flush(); cls = c; }
          run += text[k].ch;
        }
        flush();
        return `<div class="line">${out || ' '}</div>`;
      }).join('');
      layers.forEach((el, i) => { el.innerHTML = html(i); });
      const L = lines.length - 1, C = Math.min(lines[L].length, cols);
      const railY = Math.round(stage.clientHeight * 0.48);
      stage.classList.toggle('glide', !!glide && !reduce);
      stage.style.setProperty('--rail-y', railY + 'px');
      stage.style.setProperty('--py', (railY - 16 - (L + 1) * lineH) + 'px');
      stage.style.setProperty('--lx', (colX + C * charW) + 'px');
      stage.style.setProperty('--ay', (railY - 14) + 'px');
      lastLine = L;
    }
    // Glued to the caret while typing; the carriage glides on a new line.
    const put = (item) => { const before = lastLine; text.push(item); render(false); if (lastLine !== before) render(true); };

    let auto = true, pos = 0, timer = 0, visible = true;
    function step() {
      if (!auto) return;
      if (!visible) { timer = setTimeout(step, 400); return; }
      if (pos >= script.length) { timer = setTimeout(restart, 5200); return; }
      put(script[pos++]);
      const ch = script[pos - 1].ch;
      timer = setTimeout(step, ch === '\n' ? 380 : /[.,:;]/.test(ch) ? 220 : ch === ' ' ? 55 : 30 + Math.random() * 55);
    }
    function restart() {
      if (!auto) return;
      layers.forEach(el => el.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 600, easing: 'ease-out' }));
      setTimeout(() => { text = []; pos = 0; render(true); step(); }, 560);
    }
    function takeOver() {
      if (!auto) return;
      auto = false; clearTimeout(timer);
      if (pos < script.length) { text = script.slice(); pos = script.length; }
      text.push({ ch: '\n', k: null }, { ch: '\n', k: null });
      render(true);
    }
    stage.addEventListener('keydown', e => {
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.key.length === 1) { takeOver(); put({ ch: e.key, k: null }); }
      else if (e.key === 'Enter') { takeOver(); put({ ch: '\n', k: null }); }
      else if (e.key === 'Backspace') { takeOver(); const b = lastLine; text.pop(); render(false); if (lastLine !== b) render(true); }
      else return;
      e.preventDefault();
    });
    stage.addEventListener('pointerdown', () => stage.focus({ preventScroll: true }));
    new IntersectionObserver(([e]) => { visible = e.isIntersecting; }).observe(stage);
    measure();
    if (reduce) { text = script.slice(); render(false); } else { render(false); setTimeout(step, 600); }
    let rt = 0;
    addEventListener('resize', () => { clearTimeout(rt); rt = setTimeout(() => { measure(); render(false); }, 80); });
  }

  /* ---------- Manifesto: scrolling is writing. Words light up; the lamp travels its rail. ---------- */
  const manifesto = $('.manifesto');
  if (manifesto) {
    const p = $('.scrub', manifesto);
    p.innerHTML = p.textContent.trim().split(/\s+/).map(w => `<span class="w">${w}</span>`).join(' ');
    if (motion) {
      const words = $$('.w', p), lamp = $('.track .lampe', manifesto), track = $('.track', manifesto);
      const tl = gsap.timeline({ scrollTrigger: { trigger: manifesto, start: 'top top', end: '+=160%', scrub: 0.6, pin: true } });
      tl.to(words, { opacity: 1, ease: 'none', stagger: 0.12, duration: 0.6 }, 0)
        .fromTo(lamp, { x: 0 }, { x: () => track.clientWidth - 30, ease: 'none', duration: tl.duration() || words.length * 0.12 }, 0);
    }
  }

  /* ---------- Light scene: ⌘L, three times ---------- */
  const scene = $('#light-scene');
  if (scene) {
    const steps = $$('.step-l', scene), shots = $$('.shot .layer', scene), cap = $('kbd.k', scene);
    const show = i => {
      steps.forEach((s, j) => s.dataset.on = String(j === i));
      shots.forEach((s, j) => s.dataset.on = String(j === i));
      if (cap && i > 0) { cap.classList.remove('press'); void cap.offsetWidth; cap.classList.add('press'); }
    };
    show(0);
    if (motion) {
      const mm = gsap.matchMedia();
      mm.add('(min-width: 861px)', () => {
        let current = 0;
        ST.create({ trigger: scene, start: 'top top', end: '+=220%', pin: true, scrub: true,
          onUpdate: self => { const i = Math.min(2, Math.floor(self.progress * 3)); if (i !== current) { current = i; show(i); } } });
      });
      mm.add('(max-width: 860px)', () => {
        steps.forEach((s, i) => ST.create({ trigger: s, start: 'top 65%', onEnter: () => show(i), onEnterBack: () => show(i) }));
      });
    }
  }

  /* ---------- Neons: a horizontal run; each tube flickers on as it reaches the centre ---------- */
  const neons = $('#neons');
  if (neons && $('.neon-track', neons)) {
    const track = $('.neon-track', neons), cards = $$('.neon-card', neons);
    if (motion) {
      const mm = gsap.matchMedia();
      mm.add('(min-width: 761px)', () => {
        const distance = () => track.scrollWidth - innerWidth + parseFloat(getComputedStyle(track).paddingLeft);
        const run = gsap.to(track, { x: () => -distance(), ease: 'none',
          scrollTrigger: { trigger: neons, start: 'top top', end: () => '+=' + distance(), scrub: 0.5, pin: true, invalidateOnRefresh: true } });
        cards.forEach(c => ST.create({ trigger: c, containerAnimation: run, start: 'left 70%', onEnter: () => c.classList.add('on') }));
      });
      mm.add('(max-width: 760px)', () => {
        cards.forEach(c => ST.create({ trigger: c, start: 'top 75%', onEnter: () => c.classList.add('on') }));
      });
    }
  }

  /* ---------- Bento: screens settle into their cards ---------- */
  if (motion) $$('.card .media').forEach(m => gsap.fromTo(m, { y: 40, opacity: 0.4 }, { y: 0, opacity: 1, ease: 'none', scrollTrigger: { trigger: m, start: 'top 100%', end: 'top 60%', scrub: true } }));

  /* ---------- Segmented toggles that swap screenshots ---------- */
  $$('[data-seg]').forEach(group => {
    const target = $(group.dataset.seg);
    const buttons = $$('button', group), layers = $$('.layer', target);
    buttons.forEach((b, i) => b.addEventListener('click', () => {
      buttons.forEach(o => o.setAttribute('aria-pressed', String(o === b)));
      layers.forEach((l, j) => l.dataset.on = String(j === i));
    }));
  });

  /* ---------- Neon bar demo ---------- */
  $$('.neondemo').forEach(demo => {
    const hl = $('.hl', demo);
    $$('.bar button', demo).forEach(b => b.addEventListener('click', () => {
      if (b.dataset.fmt) { b.setAttribute('aria-pressed', String(hl.classList.toggle(b.dataset.fmt))); return; }
      hl.className = hl.className.replace(/\bc-\w+/g, '').replace(/\boff\b/, '').trim();
      hl.classList.add(b.dataset.neon === 'off' ? 'off' : 'c-' + b.dataset.neon);
    }));
  });

  /* ---------- Feature index: a small lamp glides to the chapter you are reading ---------- */
  const fnav = $('.fnav');
  if (fnav) {
    const links = $$('a', fnav), dot = $('.dot', fnav);
    const mark = a => {
      links.forEach(l => l.setAttribute('aria-current', String(l === a)));
      dot.style.transform = `translateY(${a.offsetTop + a.offsetHeight / 2 - 3}px)`;
    };
    mark(links[0]);
    const io = new IntersectionObserver(entries => entries.forEach(e => {
      if (e.isIntersecting) { const a = links.find(l => l.getAttribute('href') === '#' + e.target.id); if (a) mark(a); }
    }), { rootMargin: '-45% 0px -50% 0px' });
    links.forEach(l => { const s = $(l.getAttribute('href')); if (s) io.observe(s); });
  }

  /* ---------- Typed headings ---------- */
  $$('[data-type]').forEach(el => {
    const full = el.textContent;
    if (reduce) return;
    el.textContent = ''; el.classList.add('typed');
    let i = 0;
    const tick = () => { el.textContent = full.slice(0, ++i); if (i < full.length) setTimeout(tick, /[ .,]/.test(full[i - 1]) ? 90 : 45); else setTimeout(() => el.classList.remove('typed'), 1800); };
    setTimeout(tick, 350);
  });

  /* ---------- The four sounds, the same synthesis as the app ---------- */
  let ctx = null, gain = null, analyser = null, src = null, playing = null;
  function noiseBuffer(kind, seconds) {
    const rate = ctx.sampleRate, n = Math.round(rate * seconds), buf = ctx.createBuffer(2, n, rate);
    for (let c = 0; c < 2; c++) {
      const out = buf.getChannelData(c);
      let seed = c ? 0x85EBCA6B : 0x9E3779B9;
      const rnd = () => { seed ^= seed << 13; seed >>>= 0; seed ^= seed >>> 17; seed ^= seed << 5; seed >>>= 0; return seed / 4294967296; };
      let brown = 0, b0 = 0, b1 = 0, b2 = 0, soft = 0, air = 0, hiss = 0, drop = 0, tone = 0, last = 0;
      for (let i = 0; i < n; i++) {
        const w = rnd() * 2 - 1, cc = .5 - .5 * Math.cos(2 * Math.PI * i / n), swell = cc * cc * (3 - 2 * cc);
        brown = (brown + .02 * w) / 1.02;
        b0 = .99765 * b0 + w * .0990460; b1 = .96300 * b1 + w * .2965164; b2 = .57000 * b2 + w * 1.0526913;
        const pink = (b0 + b1 + b2 + w * .1848) * .11;
        let v;
        if (kind === 0) v = brown * 3.2;
        else if (kind === 1) {
          soft += .3 * (pink - soft); hiss += .1 * (w - hiss);
          const gust = .8 + .2 * swell;
          if (rnd() < .00095 * gust * (48000 / rate)) { drop = .12 + .4 * rnd(); tone = .25 + .5 * rnd(); }
          drop *= .9955; last += tone * (w - last);
          v = soft * 1.25 * gust + (w - hiss) * .035 + last * drop * .9;
        } else if (kind === 3) { air += .22 * (w - air); soft += .22 * (air - soft); v = soft * .65; }
        else { soft += .18 * (pink - soft); v = brown * 2.5 * (.35 + .65 * swell) + soft * .8 * swell * swell; }
        out[i] = Math.max(-1, Math.min(1, v));
      }
    }
    return buf;
  }
  const listenButtons = $$('.listen button');
  listenButtons.forEach(b => b.addEventListener('click', () => {
    const kind = +b.dataset.noise;
    ctx = ctx || new (window.AudioContext || window.webkitAudioContext)();
    if (!gain) { gain = ctx.createGain(); gain.gain.value = 0; analyser = ctx.createAnalyser(); analyser.fftSize = 256; gain.connect(analyser); analyser.connect(ctx.destination); }
    const t = ctx.currentTime;
    if (src) { const old = src; gain.gain.cancelScheduledValues(t); gain.gain.setTargetAtTime(0, t, .15); setTimeout(() => old.stop(), 500); src = null; }
    listenButtons.forEach(o => o.setAttribute('aria-pressed', 'false'));
    if (playing === kind) { playing = null; return; }
    playing = kind;
    b.setAttribute('aria-pressed', 'true');
    src = ctx.createBufferSource();
    src.buffer = noiseBuffer(kind, kind === 2 ? 10.5 : 12);
    src.loop = true; src.connect(gain); src.start();
    gain.gain.setTargetAtTime(.45, ctx.currentTime + .05, .45);
  }));

  /* ---------- The sound scope: the rail with the song's ring, bars when a sound plays ---------- */
  $$('.scope').forEach(scope => {
    const canvas = $('canvas', scope), g = canvas.getContext('2d'), song = $('.song', scope);
    let p = 0.18, on = false, raf = 0;
    scope.style.setProperty('--p', (p * 100) + '%');
    const draw = () => {
      const dpr = devicePixelRatio || 1, w = canvas.clientWidth, h = canvas.clientHeight;
      if (canvas.width !== w * dpr) { canvas.width = w * dpr; canvas.height = h * dpr; }
      g.setTransform(dpr, 0, 0, dpr, 0, 0);
      g.clearRect(0, 0, w, h);
      const n = 56, base = 150, gap = 3, bw = (w - 44 - gap * (n - 1)) / n;
      const data = analyser && playing !== null ? new Uint8Array(analyser.frequencyBinCount) : null;
      if (data) analyser.getByteFrequencyData(data);
      const now = performance.now() / 1000;
      for (let i = 0; i < n; i++) {
        const v = data ? data[Math.floor(i * data.length / n * 0.7)] / 255 : (0.06 + 0.04 * Math.sin(now * 1.3 + i * 0.35));
        const bh = Math.max(2, v * 110);
        const x = 22 + i * (bw + gap);
        const grad = g.createLinearGradient(0, base - bh, 0, base);
        grad.addColorStop(0, 'rgba(153,186,255,.75)'); grad.addColorStop(1, 'rgba(153,186,255,.08)');
        g.fillStyle = grad;
        g.fillRect(x, base - bh - 6, bw, bh);
      }
      if (on && !reduce) raf = requestAnimationFrame(draw);
    };
    new IntersectionObserver(([e]) => {
      on = e.isIntersecting;
      cancelAnimationFrame(raf);
      if (on) draw();
      if (on && song && !song.dataset.done) {
        song.dataset.done = '1';
        const title = song.dataset.title;
        if (reduce) { song.textContent = title; return; }
        let i = 0;
        const tick = () => { song.textContent = title.slice(0, ++i); if (i < title.length) setTimeout(tick, 32); };
        tick();
      }
    }, { threshold: 0.3 }).observe(scope);
    if (!reduce) setInterval(() => { p = (p + .0025) % 1; scope.style.setProperty('--p', (p * 100) + '%'); }, 500);
  });

  /* ---------- Final call: the lamp switches on once ---------- */
  if (motion) $$('.final .lampe').forEach(l => gsap.fromTo(l, { opacity: 0, filter: 'brightness(.2)' }, {
    opacity: 1, filter: 'brightness(1)', duration: 1.2, ease: 'steps(6)', scrollTrigger: { trigger: l, start: 'top 80%', once: true } }));

  addEventListener('load', () => motion && ST.refresh());
})();
