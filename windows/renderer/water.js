// 托盘菜单「记一次喝水」：平时自己补记
const q = new URLSearchParams(location.search);
const today = Number(q.get('today') || 0);
const root = document.getElementById('root');
root.innerHTML = `
  <div class="card">
    <div class="head" style="margin-bottom:14px">
      <div class="cat-box" id="c"></div>
      <div><h2 style="font-size:17px">喝了多少水呀？</h2><p>${today > 0 ? `今天已经喝了 ${today} ml` : '今天第一杯～'}</p></div>
    </div>
    <div class="chips" id="chips" style="gap:8px;margin-bottom:12px"></div>
    <div class="input-row" style="gap:8px">
      <input id="custom" placeholder="其他 ml" style="width:120px;height:34px;font-size:14px">
      <button class="btn" id="ok" style="height:34px;padding:0 16px;font-size:14px" disabled>记下</button>
      <button class="link" id="cancel" style="font-size:13px">算了</button>
    </div>
  </div>`;
Cat.mount(document.getElementById('c'), { size: 64, action: 'drink', festival: q.get('festival') || 'none' });
let picked = null;
const value = () => picked || (() => { const v = parseInt(document.getElementById('custom').value, 10); return v > 0 && v <= 3000 ? v : null; })();
const refresh = () => {
  document.querySelectorAll('.chip').forEach((c) => c.classList.toggle('on', Number(c.dataset.ml) === picked));
  document.getElementById('ok').disabled = !value();
};
[100, 200, 300, 500].forEach((ml) => {
  const b = document.createElement('button');
  b.className = 'chip'; b.dataset.ml = ml; b.textContent = `${ml} ml`;
  b.style.cssText = 'width:66px;height:34px;font-size:14px';
  b.onclick = () => { picked = ml; document.getElementById('custom').value = ''; refresh(); };
  document.getElementById('chips').appendChild(b);
});
document.getElementById('custom').addEventListener('input', () => { picked = null; refresh(); });
document.getElementById('ok').onclick = () => { const v = value(); if (v) window.rest.logWater(v); };
document.getElementById('cancel').onclick = () => window.rest.logWater(null);
