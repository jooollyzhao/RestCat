// 提前 1 分钟的小气泡
const q = new URLSearchParams(location.search);
const root = document.getElementById('root');
root.style.cssText = 'display:flex;justify-content:flex-end';
root.innerHTML = '<div class="pill"><div class="cat-box" id="c"></div><span id="text"></span></div>';
Cat.mount(document.getElementById('c'), { size: 40, action: 'lookFar', festival: q.get('festival') || 'none' });
const text = document.getElementById('text');
text.textContent = q.get('text') || '';
window.rest.onPillText((s) => { text.textContent = s; });
