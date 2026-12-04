// 休息页逻辑：护眼倒计时 → 强制喝水登记
const q = new URLSearchParams(location.search);
const primary = q.get('primary') === '1';
const breakSec = Number(q.get('breakSec') || 20);
const today = Number(q.get('today') || 0);
const goal = Number(q.get('goal') || 2000);
const action = q.get('action') || 'lookFar';
const festival = q.get('festival') || 'none';
const frozen = q.has('t') ? Number(q.get('t')) : null;   // 截图用
const t0 = performance.now() - (frozen ?? 0) * 1000;
const $ = (id) => document.getElementById(id);

SoftBackground.start($('bg'), festival);
if (Cat.TAGS[festival]) { $('tag').textContent = Cat.TAGS[festival]; $('tag').hidden = false; }

if (!primary) {
  $('mini').hidden = false;
  const cat = Cat.mount($('cat-mini'), { size: 160, action: 'walk', festival, start: t0 });
  setInterval(() => {
    const t = (performance.now() - t0) / 1000;
    if (t >= breakSec) { cat.setAction('drink'); $('mini-text').textContent = '起来喝口水吧'; }
  }, 250);
} else {
  $('emergency').hidden = false;
  Cat.mount($('cat-eye'), { size: 256, action, festival, start: t0 });
  Cat.mount($('cat-water'), { size: 224, action: 'drink', festival, start: t0 });

  // 喝水页
  const reached = today >= goal;
  if (reached) {
    $('w-title').textContent = '今天的水喝够啦 🎉';
    $('w-sub').textContent = '起来走两步、伸个懒腰再回来～';
    $('skip').hidden = false;
  }
  $('w-bar').style.width = Math.min(100, today / goal * 100) + '%';
  $('w-label').textContent = reached ? `今天 ${today} / ${goal} ml · 达标 ✓` : `今天 ${today} / ${goal} ml · 还差 ${goal - today} ml`;
  let picked = null;
  const value = () => {
    if (picked) return picked;
    const v = parseInt($('custom').value.trim(), 10);
    return v > 0 && v <= 3000 ? v : null;
  };
  const refresh = () => {
    document.querySelectorAll('.chip').forEach((c) => c.classList.toggle('on', Number(c.dataset.ml) === picked));
    $('submit').disabled = value() === null;
  };
  [100, 200, 300, 500].forEach((ml) => {
    const b = document.createElement('button');
    b.className = 'chip'; b.dataset.ml = ml; b.textContent = `${ml} ml`;
    b.onclick = () => { picked = ml; $('custom').value = ''; refresh(); };
    $('chips').appendChild(b);
  });
  $('custom').addEventListener('input', () => { if ($('custom').value) picked = null; refresh(); });
  const submit = () => { const v = value(); if (v) window.rest.done(v); };
  $('submit').onclick = submit;
  $('custom').addEventListener('keydown', (e) => { if (e.key === 'Enter') submit(); });
  $('skip').onclick = () => window.rest.done(null);

  // 倒计时
  let phase = 'eye';
  const tick = () => {
    const t = (performance.now() - t0) / 1000;
    if (phase === 'eye') {
      const remain = Math.max(0, breakSec - t);
      $('num').textContent = Math.ceil(remain);
      $('arc').style.strokeDashoffset = 263.9 * (1 - Math.min(1, t / breakSec));
      $('cue').textContent = (t % 8) < 4 ? '吸气～' : '呼气～';
      if (t >= breakSec) {
        phase = 'water';
        $('eye').classList.add('hidden');
        setTimeout(() => { $('water').classList.remove('hidden'); $('custom').focus(); }, frozen === null ? 400 : 0);
      }
    }
    if (frozen === null) requestAnimationFrame(tick);
  };
  tick();
  if (phase === 'eye') requestAnimationFrame(() => $('eye').classList.remove('hidden'));

  // 紧急退出：长按 3 秒
  let holdTimer = null, holdStart = 0;
  const em = $('emergency');
  const anim = () => {
    if (!holdTimer) return;
    $('efill').style.transform = `scaleX(${Math.min(1, (performance.now() - holdStart) / 3000)})`;
    requestAnimationFrame(anim);
  };
  em.addEventListener('pointerdown', () => {
    holdStart = performance.now();
    holdTimer = setTimeout(() => window.rest.emergency(), 3000);
    anim();
  });
  const cancel = () => { clearTimeout(holdTimer); holdTimer = null; $('efill').style.transform = 'scaleX(0)'; };
  em.addEventListener('pointerup', cancel);
  em.addEventListener('pointerleave', cancel);
}

// 屏蔽右键和常见快捷键（真正的锁定在主进程）
addEventListener('contextmenu', (e) => e.preventDefault());
addEventListener('keydown', (e) => { if (e.key === 'Escape' || (e.altKey && e.key === 'F4')) e.preventDefault(); });
