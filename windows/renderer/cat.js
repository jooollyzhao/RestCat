// 像素小暹罗猫（与 Mac 版 cat.swift 同一套原型与动作），canvas 绘制
(function () {
  const N = 24;

  // ---------- 节日 ----------
  const SPRING = ['2026-02-17', '2027-02-06', '2028-01-26', '2029-02-13', '2030-02-03'];
  const MID_AUTUMN = ['2026-09-25', '2027-09-15', '2028-10-03', '2029-09-22', '2030-09-12'];
  const TAGS = {
    christmas: '🎄 圣诞限定', newYear: '🎉 新年限定', springFestival: '🧧 春节限定', midAutumn: '🥮 中秋限定',
    halloween: '🎃 万圣节限定', valentine: '💗 情人节限定', birthday: '🎂 生日快乐',
  };
  function festivalToday(birthday, d = new Date()) {
    const m = d.getMonth() + 1, day = d.getDate();
    const today = new Date(d.getFullYear(), d.getMonth(), d.getDate());
    const near = (list, before, after) => list.some((s) => {
      const [y, mm, dd] = s.split('-').map(Number);
      const diff = Math.round((today - new Date(y, mm - 1, dd)) / 86400000);
      return diff >= -before && diff <= after;
    });
    if (birthday && birthday.month === m && birthday.day === day) return 'birthday';
    if (near(SPRING, 3, 7)) return 'springFestival';
    if (near(MID_AUTUMN, 2, 1)) return 'midAutumn';
    if ((m === 12 && day === 31) || (m === 1 && day <= 2)) return 'newYear';
    if (m === 12 && day <= 26) return 'christmas';
    if (m === 10 && day >= 25) return 'halloween';
    if (m === 2 && day === 14) return 'valentine';
    return 'none';
  }

  // ---------- 调色板 ----------
  const PAL = {
    1: '#FEFEFE', 2: '#B69890', 3: '#4C3126', 4: '#8A6650', 5: '#F3D5CD', 7: '#F4A3AF', 8: '#120C0A',
    9: '#E0464E', 10: '#F2C14E', 12: '#F08A3C', 13: '#E4F3FF', 14: '#86C7FA', 15: '#C98B4A', 16: '#7E5AA6',
  };

  // ---------- 原型（i 从 6 开始，j 从 2 开始；画到网格 x=i-2, y=j+4）----------
  const BASE = [
    '..D.......D....', '.DMD.....DMD...', '.DMLDDDDDLMD...', '.DLWWWWWWWLD...', '.DWWLLLLLWWD...',
    'DWWLMMMMMLWWD..', 'DWWLKMMMKLWWD..', 'DWWLKMMMKLWWD..', 'DWWLMMDMMLWWD..', '.DWWLLLLLWWD...',
    '..DWWWWWWWD....', '.DWWWLLLWWWD...', '.DWWWWWWWWWD...', '.DWWWWWWWWWD...', '.DWDPPDPPDWD...',
    '..DDMMDMMDD....', '....DD.DD......',
  ];
  const CODE = { D: 3, M: 4, L: 2, W: 1, K: 8, P: 5 };
  const TAILS = [
    [[20, 11, 3], [21, 11, 3], [19, 12, 3], [20, 12, 4], [21, 12, 4], [22, 12, 3], [19, 13, 3], [20, 13, 2], [21, 13, 2], [22, 13, 3],
     [18, 14, 3], [19, 14, 1], [20, 14, 1], [21, 14, 3], [18, 15, 1], [19, 15, 1], [20, 15, 3], [18, 16, 3], [19, 16, 3]],
    [[21, 11, 3], [22, 11, 3], [20, 12, 3], [21, 12, 4], [22, 12, 4], [23, 12, 3], [20, 13, 3], [21, 13, 2], [22, 13, 2], [23, 13, 3],
     [18, 14, 3], [19, 14, 1], [20, 14, 1], [21, 14, 1], [22, 14, 3], [18, 15, 1], [19, 15, 1], [20, 15, 3], [21, 15, 3], [18, 16, 3], [19, 16, 3]],
    [[19, 11, 3], [20, 11, 3], [18, 12, 3], [19, 12, 4], [20, 12, 4], [21, 12, 3], [18, 13, 3], [19, 13, 2], [20, 13, 2], [21, 13, 3],
     [18, 14, 3], [19, 14, 1], [20, 14, 3], [18, 15, 1], [19, 15, 1], [20, 15, 3], [18, 16, 3], [19, 16, 3]],
  ];

  const EYE_ACTIONS = ['lookFar', 'wave', 'stretch', 'yawn', 'walk', 'tailPlay'];
  const ACTION_NAMES = { lookFar: '看远处', wave: '挥爪', stretch: '伸懒腰', yawn: '打哈欠', walk: '散步', tailPlay: '甩尾巴', drink: '喝水', cheer: '欢呼' };

  const fmod = (a, b) => ((a % b) + b) % b;

  function pose(a, t) {
    const p = { eyes: 'open', mouth: false, arms: 'none', tail: [0, 1, 0, 2][Math.floor(t * 1.6) % 4], hop: 0, walking: false };
    const blink = fmod(t, 3.7) < 0.16;
    if (a === 'lookFar') {
      const ph = fmod(t, 6); p.eyes = ph < 2 ? 'lookL' : ph < 3 ? 'open' : ph < 5 ? 'lookR' : 'open';
    } else if (a === 'wave') {
      p.arms = Math.floor(t * 4) % 2 === 0 ? 'waveA' : 'waveB'; p.eyes = fmod(t, 4) < 2 ? 'happy' : 'open';
    } else if (a === 'stretch') {
      const ph = fmod(t, 4.5); if (ph > 2) { p.arms = 'bothUp'; p.eyes = 'closed'; p.mouth = ph > 2.6 && ph < 4; }
    } else if (a === 'yawn') {
      const ph = fmod(t, 5); if (ph > 3 && ph < 4.6) { p.mouth = true; p.eyes = 'closed'; }
    } else if (a === 'walk') {
      p.walking = true; p.hop = Math.abs(Math.sin(t * 5)) * 0.35; p.tail = [0, 1, 0, 2][Math.floor(t * 5) % 4];
    } else if (a === 'tailPlay') {
      p.tail = [0, 1, 0, 2][Math.floor(t * 5) % 4]; p.eyes = 'lookR';
    } else if (a === 'drink') {
      const sip = fmod(t, 3) > 1.8; p.arms = sip ? 'cupSip' : 'cup'; p.eyes = sip ? 'happy' : 'open';
    } else if (a === 'cheer') {
      p.arms = 'bothUp'; p.eyes = 'happy'; p.hop = Math.max(0, Math.sin(fmod(t, 1) * Math.PI * 2));
    }
    if (blink && p.eyes === 'open') p.eyes = 'closed';
    return p;
  }

  function draw(ps, fest) {
    const g = new Uint8Array(N * N);
    const set = (x, y, c) => { if (x >= 0 && x < N && y >= 0 && y < N) g[y * N + x] = c; };
    const get = (x, y) => (x >= 0 && x < N && y >= 0 && y < N ? g[y * N + x] : 0);
    const s = (i, j, c) => set(i - 2, j + 4, c);
    const r = (i0, j0, i1, j1, c) => { for (let j = j0; j <= j1; j++) for (let i = i0; i <= i1; i++) s(i, j, c); };

    for (const [i, j, c] of TAILS[ps.tail]) s(i, j, c);
    BASE.forEach((line, row) => [...line].forEach((ch, col) => { if (CODE[ch]) s(col + 6, row + 2, CODE[ch]); }));

    const clearEyes = () => { for (const i of [10, 14]) { s(i, 8, 4); s(i, 9, 4); } };
    if (ps.eyes === 'lookL') { clearEyes(); [[10, 8], [10, 9], [13, 8], [13, 9]].forEach(([i, j]) => s(i, j, 8)); }
    if (ps.eyes === 'lookR') { clearEyes(); [[11, 8], [11, 9], [14, 8], [14, 9]].forEach(([i, j]) => s(i, j, 8)); }
    if (ps.eyes === 'closed' || ps.eyes === 'happy') { clearEyes(); [10, 11, 13, 14].forEach((i) => s(i, 9, 8)); }
    if (ps.eyes === 'happy') { s(8, 10, 7); s(16, 10, 7); }
    if (ps.mouth) { s(11, 11, 7); s(12, 11, 7); s(13, 11, 7); }

    const leftUp = (hi) => {
      if (hi) { s(7, 12, 1); s(6, 11, 1); r(4, 9, 5, 10, 4); }
      else { s(7, 12, 1); s(6, 12, 1); s(5, 11, 1); r(3, 10, 4, 11, 4); }
    };
    const rightUp = () => { s(17, 12, 1); s(18, 11, 1); r(19, 9, 20, 10, 4); };
    if (ps.arms === 'waveA') leftUp(true);
    if (ps.arms === 'waveB') leftUp(false);
    if (ps.arms === 'bothUp') { leftUp(true); rightUp(); }
    if (ps.arms === 'cup' || ps.arms === 'cupSip') {
      const j0 = ps.arms === 'cupSip' ? 10 : 12;
      r(10, j0, 14, j0 + 4, 3); r(11, j0, 13, j0 + 3, 13); r(11, j0 + 1, 13, j0 + 3, 14);
      s(9, j0 + 2, 4); s(15, j0 + 2, 4);
    }

    if (fest === 'christmas') {
      r(7, 4, 17, 4, 1); r(8, 3, 16, 3, 9); r(9, 2, 15, 2, 9); r(10, 1, 14, 1, 9); r(12, 0, 16, 0, 9); r(15, -1, 17, -1, 9);
      r(18, -2, 19, -1, 1);
    } else if (fest === 'newYear' || fest === 'birthday') {
      r(10, 3, 14, 3, 10); r(11, 2, 13, 2, 9); r(11, 1, 13, 1, 10); s(12, 0, 9); s(12, -1, 7); s(12, -2, 7);
    } else if (fest === 'halloween') {
      r(5, 3, 19, 3, 16); r(9, 2, 15, 2, 12); r(10, 1, 14, 1, 16); r(11, 0, 13, 0, 16); r(12, -1, 14, -1, 16); r(14, -2, 15, -2, 16);
    } else if (fest === 'springFestival') {
      r(8, 12, 16, 12, 9); s(10, 12, 10); s(14, 12, 10); r(15, 13, 15, 15, 9); s(15, 16, 10); r(16, 3, 17, 4, 9); s(16, 3, 10);
    } else if (fest === 'midAutumn') {
      r(2, 15, 5, 18, 15); s(3, 16, 10); s(4, 17, 10);
    } else if (fest === 'valentine') {
      [[18, 0], [19, 0], [21, 0], [22, 0], [17, 1], [18, 1], [19, 1], [20, 1], [21, 1], [22, 1], [23, 1],
       [18, 2], [19, 2], [20, 2], [21, 2], [22, 2], [19, 3], [20, 3], [21, 3], [20, 4]].forEach(([i, j]) => s(i, j, 9));
    }

    // 配件补描边
    const q = g.slice();
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
      if (get(x, y) !== 0) continue;
      if ([[1, 0], [-1, 0], [0, 1], [0, -1]].some(([dx, dy]) => { const c = get(x + dx, y + dy); return c !== 0 && c !== 3; })) q[y * N + x] = 3;
    }
    return q;
  }

  /** 把猫画到 canvas（canvas 的像素尺寸 = size*dpr） */
  function paint(canvas, action, festival, t) {
    const ps = pose(action, t);
    const g = draw(ps, festival);
    const ctx = canvas.getContext('2d');
    const W = canvas.width, s = W / N;
    ctx.clearRect(0, 0, W, W);
    ctx.save();
    const facingLeft = ps.walking && Math.cos(t * 0.5) < 0;
    if (facingLeft) { ctx.translate(W, 0); ctx.scale(-1, 1); }
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
      const c = g[y * N + x];
      if (!c) continue;
      ctx.fillStyle = PAL[c];
      ctx.fillRect(Math.floor(x * s), Math.floor(y * s), Math.ceil(s) + 1, Math.ceil(s) + 1);
    }
    ctx.restore();
    // 位移交给 CSS
    const cssSize = canvas.clientWidth || W;
    const dx = ps.walking ? Math.sin(t * 0.5) * cssSize * 0.45 : 0;
    canvas.style.transform = `translate(${dx}px, ${-ps.hop * cssSize * 0.1}px)`;
    return ps;
  }

  /** 创建一个动起来的猫：返回 { canvas, setAction } */
  function mount(el, { size, action = 'lookFar', festival = 'none', start = performance.now() } = {}) {
    const dpr = window.devicePixelRatio || 1;
    const c = document.createElement('canvas');
    c.width = c.height = Math.round(size * dpr);
    c.style.width = c.style.height = size + 'px';
    c.style.imageRendering = 'pixelated';
    el.appendChild(c);
    let act = action;
    const zz = document.createElement('div');
    zz.className = 'zz'; zz.textContent = 'z z';
    el.appendChild(zz);
    function frame(now) {
      const t = (now - start) / 1000;
      const ps = paint(c, act, festival, t);
      zz.style.opacity = ps.mouth ? 0.7 : 0;
      requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
    return { canvas: c, setAction: (a) => { act = a; } };
  }

  window.Cat = { festivalToday, TAGS, EYE_ACTIONS, ACTION_NAMES, mount, pose, draw };
})();
