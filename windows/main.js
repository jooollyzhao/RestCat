// 喵歇 RestCat — Windows 版（Electron）。逻辑与 Mac 版一致：
// 键鼠活动累计计时；空闲/锁屏/睡眠 ≥ 3 分钟清零；麦克风/摄像头被占用 = 开会 → 推迟；
// 到点全屏护眼 → 强制登记喝水才放行；底部长按 3 秒紧急退出。
const { app, BrowserWindow, Tray, Menu, nativeImage, screen, powerMonitor, ipcMain, shell } = require('electron');
const path = require('path');
const fs = require('fs');
const { execFile } = require('child_process');

// 数据目录固定用英文名 RestCat，以后改中文名也不会丢数据；0.1.0 存在 %APPDATA%\歇会儿，首次启动搬过来
const LEGACY_DATA = path.join(app.getPath('appData'), '歇会儿');
app.setPath('userData', process.env.RESTCAT_DATA || path.join(app.getPath('appData'), 'RestCat'));   // RESTCAT_DATA：测试用隔离目录
if (!app.requestSingleInstanceLock()) { app.quit(); process.exit(0); }
app.setAppUserModelId('io.github.jooollyzhao.restcat');

// ---------------- 配置 / 数据 ----------------
const CFG = { restReset: 180, warnBefore: 60, meetingGrace: 30 };
const DEFAULTS = { workMinutes: 40, breakSeconds: 20, waterGoal: 2000, hasBirthday: false, birthMonth: 1, birthDay: 1, onboarded: false };
let DATA, SETTINGS_FILE, LOG_FILE, WATER_FILE;
let settings = { ...DEFAULTS };
const argNum = (name) => { const i = process.argv.indexOf(name); return i > 0 ? Number(process.argv[i + 1]) : null; };
const cliWork = argNum('--work-min'), cliBreak = argNum('--break-sec');
const workSecs = () => (cliWork ?? settings.workMinutes) * 60;
const breakSecs = () => cliBreak ?? settings.breakSeconds;

function initData() {
  DATA = app.getPath('userData');
  if (!process.env.RESTCAT_DATA && !fs.existsSync(DATA) && fs.existsSync(LEGACY_DATA)) {
    try { fs.cpSync(LEGACY_DATA, DATA, { recursive: true }); } catch { /* 搬不动就从头开始 */ }
  }
  fs.mkdirSync(DATA, { recursive: true });
  SETTINGS_FILE = path.join(DATA, 'settings.json');
  LOG_FILE = path.join(DATA, 'log.txt');
  WATER_FILE = path.join(DATA, 'water.csv');
  try { settings = { ...DEFAULTS, ...JSON.parse(fs.readFileSync(SETTINGS_FILE, 'utf8')) }; } catch { /* 首次 */ }
}
const saveSettings = () => fs.writeFileSync(SETTINGS_FILE, JSON.stringify(settings, null, 2));
const pad = (n) => String(n).padStart(2, '0');
const ymd = (d = new Date()) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
const hm = (d = new Date()) => `${pad(d.getHours())}:${pad(d.getMinutes())}`;
function log(s) { try { fs.appendFileSync(LOG_FILE, `${ymd()} ${hm()}:${pad(new Date().getSeconds())}  ${s}\n`); } catch { } }
function waterToday() {
  try {
    const d = ymd();
    return fs.readFileSync(WATER_FILE, 'utf8').split('\n').reduce((sum, line) => {
      const c = line.split(','); return c.length === 3 && c[0] === d ? sum + (parseInt(c[2], 10) || 0) : sum;
    }, 0);
  } catch { return 0; }
}
function addWater(ml) {
  if (!fs.existsSync(WATER_FILE)) fs.writeFileSync(WATER_FILE, 'date,time,ml\n');
  fs.appendFileSync(WATER_FILE, `${ymd()},${hm()},${ml}\n`);
  log(`喝水 ${ml} ml（今日 ${waterToday()} ml）`);
}

// ---------------- 节日（与 renderer/cat.js 同规则）----------------
const SPRING = ['2026-02-17', '2027-02-06', '2028-01-26', '2029-02-13', '2030-02-03'];
const MID_AUTUMN = ['2026-09-25', '2027-09-15', '2028-10-03', '2029-09-22', '2030-09-12'];
function festivalToday(d = new Date()) {
  const m = d.getMonth() + 1, day = d.getDate();
  const today = new Date(d.getFullYear(), d.getMonth(), d.getDate());
  const near = (list, b, a) => list.some((s) => { const [y, mm, dd] = s.split('-').map(Number); const diff = Math.round((today - new Date(y, mm - 1, dd)) / 864e5); return diff >= -b && diff <= a; });
  if (settings.hasBirthday && settings.birthMonth === m && settings.birthDay === day) return 'birthday';
  if (near(SPRING, 3, 7)) return 'springFestival';
  if (near(MID_AUTUMN, 2, 1)) return 'midAutumn';
  if ((m === 12 && day === 31) || (m === 1 && day <= 2)) return 'newYear';
  if (m === 12 && day <= 26) return 'christmas';
  if (m === 10 && day >= 25) return 'halloween';
  if (m === 2 && day === 14) return 'valentine';
  return 'none';
}

// ---------------- 会议检测（Windows 隐私记录：正在用麦克风/摄像头的程序）----------------
const CAP_KEY = 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\';
function regUsers(cap) {
  return new Promise((resolve) => {
    if (process.platform !== 'win32') return resolve([]);
    execFile('reg', ['query', CAP_KEY + cap, '/s'], { windowsHide: true, timeout: 4000 }, (err, out) => {
      if (err || !out) return resolve([]);
      const users = []; let key = null, start = null, stop = null;
      const flush = () => {
        if (key && start && start !== '0x0' && stop === '0x0') {
          const name = key.split('\\').pop().split('#').pop();
          if (!/restcat/i.test(name) && name !== 'NonPackaged') users.push(name);
        }
      };
      for (const line of out.split(/\r?\n/)) {
        if (line.startsWith('HKEY_')) { flush(); key = line.trim(); start = stop = null; continue; }
        const m = line.trim().match(/^(LastUsedTimeStart|LastUsedTimeStop)\s+REG_QWORD\s+(0x[0-9a-f]+)/i);
        if (m) { if (m[1] === 'LastUsedTimeStart') start = m[2].toLowerCase(); else stop = m[2].toLowerCase(); }
      }
      flush();
      resolve(users);
    });
  });
}
async function detectMeeting() {
  const mic = await regUsers('microphone');
  if (mic.length) return `麦克风使用中（${mic.join(', ')}）`;
  const cam = await regUsers('webcam');
  if (cam.length) return `摄像头使用中（${cam.join(', ')}）`;
  return null;
}

// ---------------- 状态 ----------------
let tray, timer;
let workSeconds = 0, lastTick = Date.now();
let locked = false, lockedAt = 0;
let lastMeetingSeen = 0, meetingReason = null, meetingChecking = false;
let manualPauseUntil = 0;
let inBreak = false, breakStart = 0, breakWins = [], allowClose = false;
let pillWin = null, pillText = '';
let settingsWin = null, waterWin = null;

function resetWork(why) {
  if (workSeconds > 60) log(`清零（${why}），此前连续 ${Math.floor(workSeconds / 60)} 分钟`);
  workSeconds = 0; hidePill();
}

function tick() {
  const now = Date.now();
  const dt = (now - lastTick) / 1000;
  lastTick = now;
  try {
    if (inBreak || locked) return;
    if (dt >= CFG.restReset) { resetWork('电脑休眠'); return; }
    if (manualPauseUntil) { if (now < manualPauseUntil) return; manualPauseUntil = 0; log('手动暂停结束'); }
    const idle = powerMonitor.getSystemIdleTime();
    if (idle >= CFG.restReset) { resetWork(`离开 ${Math.floor(idle / 60)} 分钟`); return; }
    workSeconds += Math.min(dt, 30);

    const W = workSecs();
    const nearDue = workSeconds >= W - CFG.warnBefore;
    if (!nearDue) { meetingReason = null; return; }
    if (!meetingChecking) {
      meetingChecking = true;
      detectMeeting().then((r) => { meetingReason = r; meetingChecking = false; });
    }
    if (meetingReason) {
      if (now - lastMeetingSeen > 60000) log(`会议推迟：${meetingReason}`);
      lastMeetingSeen = now; hidePill(); return;
    }
    const sinceMeeting = (now - lastMeetingSeen) / 1000;
    const due = workSeconds >= W;
    if (due && sinceMeeting >= CFG.meetingGrace) startBreak();
    else if (due) showPill(`会议结束啦，${Math.ceil(CFG.meetingGrace - sinceMeeting)} 秒后歇一下～`);
    else {
      const left = Math.round(W - workSeconds);
      showPill(left > 45 ? '1 分钟后歇一下眼睛，先收个尾～' : `${left} 秒后歇一下眼睛～`);
    }
  } finally { refreshTray(); }
}

// ---------------- 托盘 ----------------
function refreshTray() {
  if (!tray) return;
  const left = Math.max(0, workSecs() - workSeconds);
  const mins = Math.ceil(left / 60);
  let status;
  if (inBreak) status = '休息中';
  else if (manualPauseUntil) status = `已暂停到 ${hm(new Date(manualPauseUntil))}`;
  else if (meetingReason && workSeconds >= workSecs()) status = '会议中，休息已推迟';
  else status = `${mins} 分钟后休息`;
  tray.setToolTip(`喵歇 · ${status}`);
  const info = (label) => ({ label, enabled: false });
  const items = [
    info(`已连续工作 ${Math.floor(workSeconds / 60)} 分钟 · ${status}`),
    ...(meetingReason ? [info(`会议检测：${meetingReason}`)] : []),
    info(`今日喝水 ${waterToday()} / ${settings.waterGoal} ml`),
    { type: 'separator' },
    { label: '现在就休息一下', click: () => startBreak() },
    { label: '记一次喝水…', click: () => openWater() },
    manualPauseUntil
      ? { label: '恢复提醒', click: () => { manualPauseUntil = 0; lastTick = Date.now(); log('手动恢复'); refreshTray(); } }
      : { label: '我在开会：暂停 1 小时', click: () => { manualPauseUntil = Date.now() + 3600e3; hidePill(); log('手动暂停 1 小时'); refreshTray(); } },
    { label: '我刚休息过：重新计时', click: () => { resetWork('手动'); refreshTray(); } },
    { type: 'separator' },
    { label: '开机自动启动', type: 'checkbox', checked: app.getLoginItemSettings().openAtLogin,
      click: (mi) => { app.setLoginItemSettings({ openAtLogin: mi.checked }); } },
    { label: '设置…', click: () => openSettings(false) },
    { label: '查看记录', click: () => shell.openPath(LOG_FILE) },
    { label: '退出', click: () => { log('退出'); allowClose = true; app.quit(); } },
  ];
  tray.setContextMenu(Menu.buildFromTemplate(items));
}

// ---------------- 小提示气泡 ----------------
function showPill(text) {
  const wa = screen.getPrimaryDisplay().workArea;
  if (!pillWin) {
    const W = 420, H = 76;
    pillWin = new BrowserWindow({
      x: wa.x + wa.width - W, y: wa.y, width: W, height: H, frame: false, transparent: true, resizable: false,
      focusable: false, skipTaskbar: true, alwaysOnTop: true, show: false, hasShadow: false,
      webPreferences: { preload: path.join(__dirname, 'preload.js') },
    });
    pillWin.setIgnoreMouseEvents(true);
    pillWin.setAlwaysOnTop(true, 'floating');
    pillWin.loadFile(path.join(__dirname, 'renderer/pill.html'), { query: { text, festival: festivalToday() } });
    pillWin.once('ready-to-show', () => pillWin && pillWin.showInactive());
    pillText = text;
    return;
  }
  if (text !== pillText) { pillText = text; pillWin.webContents.send('pill:text', text); }
  if (!pillWin.isVisible()) pillWin.showInactive();
}
function hidePill() { if (pillWin) { pillWin.destroy(); pillWin = null; pillText = ''; } }

// ---------------- 全屏休息 ----------------
const EYE_ACTIONS = ['lookFar', 'wave', 'stretch', 'yawn', 'walk', 'tailPlay'];
function startBreak() {
  if (inBreak) return;
  inBreak = true; allowClose = false; breakStart = Date.now();
  hidePill();
  if (waterWin) { waterWin.destroy(); waterWin = null; }
  const action = EYE_ACTIONS[Math.floor(Math.random() * EYE_ACTIONS.length)];
  const festival = festivalToday();
  log(`开始休息（连续 ${Math.floor(workSeconds / 60)} 分钟）动作=${action} 节日=${festival}`);
  const primaryId = screen.getPrimaryDisplay().id;
  for (const d of screen.getAllDisplays()) {
    const primary = d.id === primaryId;
    const w = new BrowserWindow({
      ...d.bounds, frame: false, resizable: false, movable: false, minimizable: false, maximizable: false,
      skipTaskbar: true, alwaysOnTop: true, fullscreen: true, kiosk: primary, show: false, backgroundColor: '#FFF4E8',
      webPreferences: { preload: path.join(__dirname, 'preload.js') },
    });
    w.setAlwaysOnTop(true, 'screen-saver');
    w.setVisibleOnAllWorkspaces(true, { visibleOnFullScreen: true });
    w.setOpacity(0);
    w.on('close', (e) => { if (!allowClose) e.preventDefault(); });
    if (primary) w.on('blur', () => setTimeout(() => { if (inBreak && !w.isDestroyed()) { w.moveTop(); w.focus(); } }, 50));
    w.loadFile(path.join(__dirname, 'renderer/break.html'), {
      query: { primary: primary ? '1' : '0', breakSec: String(breakSecs()), today: String(waterToday()),
               goal: String(settings.waterGoal), action, festival },
    });
    w.once('ready-to-show', () => {
      w.show(); if (primary) w.focus();
      let a = 0; const iv = setInterval(() => { a += 0.06; if (w.isDestroyed()) return clearInterval(iv); w.setOpacity(Math.min(1, a)); if (a >= 1) clearInterval(iv); }, 25);
    });
    breakWins.push(w);
  }
  refreshTray();
}

function endBreak(why, ml) {
  if (!inBreak) return;
  const held = (Date.now() - breakStart) / 1000;
  if (why === '完成' && held < breakSecs()) return;
  if (ml) addWater(ml); else if (why === '完成') log('今日已达标，本次没喝');
  log(`结束休息：${why}（${Math.round(held)} 秒）`);
  allowClose = true;
  const ws = breakWins; breakWins = [];
  let a = 1;
  const iv = setInterval(() => {
    a -= 0.08;
    ws.forEach((w) => !w.isDestroyed() && w.setOpacity(Math.max(0, a)));
    if (a <= 0) {
      clearInterval(iv);
      ws.forEach((w) => !w.isDestroyed() && w.destroy());
      inBreak = false; workSeconds = 0; lastTick = Date.now(); allowClose = false;
      refreshTray();
    }
  }, 25);
}

// ---------------- 设置 / 补记喝水 ----------------
function openSettings(welcome) {
  if (settingsWin) { settingsWin.focus(); return; }
  settingsWin = new BrowserWindow({
    width: 470, height: 440, resizable: false, maximizable: false, title: '喵歇', autoHideMenuBar: true,
    backgroundColor: '#FFF6EF', icon: path.join(__dirname, 'assets/icon.png'),
    webPreferences: { preload: path.join(__dirname, 'preload.js') },
  });
  settingsWin.removeMenu();
  settingsWin.loadFile(path.join(__dirname, 'renderer/settings.html'), { query: { welcome: welcome ? '1' : '0' } });
  settingsWin.on('closed', () => { settingsWin = null; if (!settings.onboarded) { settings.onboarded = true; saveSettings(); } });
}
function openWater() {
  if (waterWin) { waterWin.focus(); return; }
  const wa = screen.getPrimaryDisplay().workArea;
  const W = 400, H = 210;
  waterWin = new BrowserWindow({
    x: Math.round(wa.x + (wa.width - W) / 2), y: Math.round(wa.y + (wa.height - H) / 2), width: W, height: H,
    frame: false, transparent: true, resizable: false, skipTaskbar: true, alwaysOnTop: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js') },
  });
  waterWin.loadFile(path.join(__dirname, 'renderer/water.html'), { query: { today: String(waterToday()), festival: festivalToday() } });
  waterWin.on('closed', () => { waterWin = null; });
}

ipcMain.on('break:done', (_e, ml) => endBreak('完成', ml));
ipcMain.on('break:emergency', () => endBreak('紧急退出'));
ipcMain.handle('settings:get', () => settings);
ipcMain.on('settings:save', (_e, s) => {
  for (const k of Object.keys(DEFAULTS)) if (k in s && k !== 'onboarded') settings[k] = s[k];
  saveSettings(); refreshTray();
});
ipcMain.on('settings:close', () => { settings.onboarded = true; saveSettings(); if (settingsWin) settingsWin.close(); });
ipcMain.on('water:log', (_e, ml) => { if (ml) addWater(ml); if (waterWin) waterWin.close(); refreshTray(); });

// ---------------- 截图自查（开发用）：--snap <dir> ----------------
async function snap(dir) {
  const shots = [
    ['break-eye', 'renderer/break.html', { primary: '1', breakSec: '20', today: '600', goal: '2000', action: 'lookFar', festival: 'christmas', t: '7.3' }, 1440, 900],
    ['break-water', 'renderer/break.html', { primary: '1', breakSec: '20', today: '600', goal: '2000', action: 'lookFar', festival: 'none', t: '23' }, 1440, 900],
    ['settings', 'renderer/settings.html', { welcome: '1' }, 470, 440],
    ['pill', 'renderer/pill.html', { text: '1 分钟后歇一下眼睛，先收个尾～', festival: 'none' }, 420, 76],
    ['water', 'renderer/water.html', { today: '600', festival: 'none' }, 400, 210],
  ];
  for (const [name, file, query, width, height] of shots) {
    const w = new BrowserWindow({ width, height, show: false, webPreferences: { preload: path.join(__dirname, 'preload.js'), offscreen: true } });
    await w.loadFile(path.join(__dirname, file), { query });
    await new Promise((r) => setTimeout(r, 1200));
    fs.writeFileSync(path.join(dir, `win-${name}.png`), (await w.webContents.capturePage()).toPNG());
    w.destroy();
  }
}

// ---------------- 启动 ----------------
app.on('second-instance', () => openSettings(false));
app.on('window-all-closed', (e) => e.preventDefault());   // 托盘常驻
app.whenReady().then(async () => {
  initData();
  const snapIdx = process.argv.indexOf('--snap');
  if (snapIdx > 0) { await snap(process.argv[snapIdx + 1]); app.exit(0); return; }
  if (process.platform === 'darwin') app.dock.hide();

  const icon = nativeImage.createFromPath(path.join(__dirname, 'assets/tray.png'));
  tray = new Tray(icon);
  tray.on('click', () => tray.popUpContextMenu());

  powerMonitor.on('lock-screen', () => { if (!locked) { locked = true; lockedAt = Date.now(); } });
  powerMonitor.on('suspend', () => { if (!locked) { locked = true; lockedAt = Date.now(); } });
  const unlock = () => {
    if (!locked) return;
    locked = false;
    const away = (Date.now() - lockedAt) / 1000;
    if (away >= CFG.restReset) resetWork(`锁屏/睡眠 ${Math.floor(away / 60)} 分钟`);
    lastTick = Date.now();
  };
  powerMonitor.on('unlock-screen', unlock);
  powerMonitor.on('resume', unlock);

  log(`启动  work=${workSecs()}s break=${breakSecs()}s`);
  timer = setInterval(tick, 5000);
  refreshTray();
  if (!settings.onboarded) setTimeout(() => openSettings(true), 600);
  if (process.argv.includes('--break-now')) setTimeout(startBreak, 1000);
  // 冒烟测试：开始休息 → 模拟登记 200 ml → 退出
  if (process.env.RESTCAT_AUTOTEST) {
    setTimeout(startBreak, 500);
    setTimeout(() => endBreak('完成', 200), 500 + (breakSecs() + 1.5) * 1000);
    setTimeout(() => { console.log('AUTOTEST', JSON.stringify({ water: waterToday(), wins: breakWins.length, inBreak })); app.exit(0); }, 500 + (breakSecs() + 3.5) * 1000);
  }
});
