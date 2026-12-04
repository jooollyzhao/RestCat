// 录 README 动图（开发用）：npx electron tools/record.js <输出目录> break,actions,festivals
// 每个片段用虚拟时钟逐帧推进再截图，帧序号连续，之后交给 ffmpeg 合成 GIF
const { app, BrowserWindow } = require('electron');
const path = require('path');
const fs = require('fs');

const out = process.argv[process.argv.length - 2];
const only = process.argv[process.argv.length - 1].split(',');
const FPS = 10;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const R = (f) => path.join(__dirname, '..', f);

const JOBS = {
  break: { size: [1200, 760], segments: [
    { file: R('renderer/break.html'), query: { primary: '1', breakSec: '8', today: '600', goal: '2000', action: 'stretch', festival: 'none' },
      seconds: 13.5, events: { 10.5: "document.querySelector('.chip[data-ml=\"300\"]').click()" } },
  ] },
  actions: { size: [320, 320], segments: ['lookFar', 'wave', 'stretch', 'yawn', 'walk', 'tailPlay', 'drink', 'cheer']
    .map((a) => ({ file: path.join(__dirname, 'actions.html'), query: { action: a }, seconds: a === 'walk' ? 4 : 2.6 })) },
  festivals: { size: [320, 320], segments: ['christmas', 'newYear', 'springFestival', 'midAutumn', 'halloween', 'valentine', 'birthday']
    .map((f) => ({ file: path.join(__dirname, 'actions.html'), query: { festival: f, action: 'cheer' }, seconds: 2.2 })) },
};

app.on('window-all-closed', () => {});   // 片段之间没有窗口时别退出
app.whenReady().then(async () => {
  for (const [name, job] of Object.entries(JOBS)) {
    if (!only.includes(name)) continue;
    const dir = path.join(out, name);
    fs.mkdirSync(dir, { recursive: true });
    let n = 0;
    for (const seg of job.segments) {
      const w = new BrowserWindow({ width: job.size[0], height: job.size[1], show: false, useContentSize: true,
        webPreferences: { preload: path.join(__dirname, 'clock-preload.js'), contextIsolation: false, offscreen: true } });
      w.webContents.setFrameRate(30);
      for (let k = 0; ; k++) {
        try { await w.loadFile(seg.file, { query: seg.query }); break; } catch (e) { if (k >= 3) throw e; await sleep(500); }
      }
      await sleep(300);
      const fired = new Set();
      for (let i = 0; i < seg.seconds * FPS; i++) {
        const t = i / FPS;
        for (const [at, js] of Object.entries(seg.events || {})) {
          if (t >= Number(at) && !fired.has(at)) { fired.add(at); await w.webContents.executeJavaScript(js); }
        }
        await w.webContents.executeJavaScript(`__advance(${i === 0 ? 0 : 1000 / FPS})`);
        await sleep(90);
        const img = await w.webContents.capturePage();
        fs.writeFileSync(path.join(dir, `f${String(n++).padStart(4, '0')}.png`), img.toPNG());
      }
      w.destroy();
    }
    console.log(name, n, 'frames');
  }
  app.exit(0);
});
