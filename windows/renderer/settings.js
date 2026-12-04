// 设置页：工作时长 / 护眼时长 / 每日喝水目标 / 生日
const q = new URLSearchParams(location.search);
const welcome = q.get('welcome') === '1';
const root = document.getElementById('root');

(async () => {
  const s = await window.rest.getSettings();
  const days = (m) => [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1];
  root.innerHTML = `
    <div class="head">
      <div class="cat-box" id="c"></div>
      <div><h2>${welcome ? '你好呀，我是歇会儿 🐾' : '设置'}</h2>
      <p>${welcome ? '先定几个小目标，之后随时能在任务栏右下角的小猫 → 设置 里改' : '改完马上生效'}</p></div>
    </div>
    <div class="row"><span>连续工作多久提醒</span><div class="stepper" data-k="workMinutes" data-min="15" data-max="120" data-step="5" data-unit="分钟"></div></div>
    <div class="row"><span>每次护眼多久</span><div class="stepper" data-k="breakSeconds" data-min="10" data-max="120" data-step="5" data-unit="秒"></div></div>
    <div class="row"><span>每天喝水目标</span><div class="stepper" data-k="waterGoal" data-min="500" data-max="5000" data-step="100" data-unit="ml"></div></div>
    <div class="row"><label><input type="checkbox" id="hasB"> 我的生日（当天小猫会戴派对帽 🎂）</label>
      <span id="bsel"><select id="bm"></select> <select id="bd"></select></span></div>
    <div class="actions"><button class="btn" id="ok">${welcome ? '开始使用' : '好了'}</button></div>`;
  Cat.mount(document.getElementById('c'), { size: 72, action: 'wave', festival: Cat.festivalToday(s.hasBirthday ? { month: s.birthMonth, day: s.birthDay } : null) });

  const save = () => window.rest.saveSettings(s);
  document.querySelectorAll('.stepper').forEach((el) => {
    const k = el.dataset.k, min = +el.dataset.min, max = +el.dataset.max, step = +el.dataset.step;
    el.innerHTML = `<span></span><button>−</button><button>+</button>`;
    const [label, minus, plus] = el.children;
    const show = () => { label.textContent = `${s[k]} ${el.dataset.unit}`; };
    minus.onclick = () => { s[k] = Math.max(min, s[k] - step); show(); save(); };
    plus.onclick = () => { s[k] = Math.min(max, s[k] + step); show(); save(); };
    show();
  });

  const bm = document.getElementById('bm'), bd = document.getElementById('bd'), hasB = document.getElementById('hasB');
  for (let m = 1; m <= 12; m++) bm.add(new Option(`${m} 月`, m));
  const fillDays = () => {
    bd.innerHTML = '';
    for (let d = 1; d <= days(s.birthMonth); d++) bd.add(new Option(`${d} 日`, d));
    if (s.birthDay > days(s.birthMonth)) s.birthDay = days(s.birthMonth);
    bd.value = s.birthDay;
  };
  bm.value = s.birthMonth; fillDays();
  hasB.checked = s.hasBirthday;
  const toggle = () => { document.getElementById('bsel').style.visibility = s.hasBirthday ? 'visible' : 'hidden'; };
  toggle();
  hasB.onchange = () => { s.hasBirthday = hasB.checked; toggle(); save(); };
  bm.onchange = () => { s.birthMonth = +bm.value; fillDays(); save(); };
  bd.onchange = () => { s.birthDay = +bd.value; save(); };
  document.getElementById('ok').onclick = () => window.rest.closeSettings();
})();
