// 录动图用：把页面时钟换成可手动推进的虚拟时钟（contextIsolation:false 下直接改主世界）
let vt = 0;
let cbs = [];
performance.now = () => vt;
window.requestAnimationFrame = (cb) => { cbs.push(cb); return cbs.length; };
window.__advance = (ms) => { vt += ms; const list = cbs; cbs = []; list.forEach((f) => f(vt)); };
window.rest = { done() {}, emergency() {}, getSettings: async () => ({}), saveSettings() {}, closeSettings() {}, logWater() {}, onPillText() {} };
