// 休息页背景：渐变 + 漂浮柔光 + 节日粒子（平时是泡泡）
(function () {
  const GRADIENTS = {
    christmas: ['#FFF6EE', '#FFE3DC', '#E3F0EA'],
    springFestival: ['#FFF3E6', '#FFDCD0', '#FFE9C9'],
    midAutumn: ['#F3EEFF', '#E6E2FA', '#FFF1DE'],
    halloween: ['#FFF1E3', '#FFE2CC', '#EBE1F7'],
  };
  const DEFAULT = ['#FFF4E8', '#FFE4DA', '#EDE6FF'];
  const fmod = (a, b) => ((a % b) + b) % b;

  function start(canvas, festival) {
    const ctx = canvas.getContext('2d');
    const dpr = window.devicePixelRatio || 1;
    function resize() { canvas.width = innerWidth * dpr; canvas.height = innerHeight * dpr; }
    resize(); addEventListener('resize', resize);
    const t0 = performance.now();
    const cols = GRADIENTS[festival] || DEFAULT;

    function blob(x, y, r, color) {
      const g = ctx.createRadialGradient(x, y, 0, x, y, r);
      g.addColorStop(0, color); g.addColorStop(1, 'rgba(255,255,255,0)');
      ctx.fillStyle = g; ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill();
    }

    function frame(now) {
      const t = (now - t0) / 1000;
      const w = canvas.width, h = canvas.height;
      const lg = ctx.createLinearGradient(0, 0, w, h);
      lg.addColorStop(0, cols[0]); lg.addColorStop(0.5, cols[1]); lg.addColorStop(1, cols[2]);
      ctx.fillStyle = lg; ctx.fillRect(0, 0, w, h);
      blob(w * (0.25 + 0.05 * Math.sin(t * 0.3)), h * (0.3 + 0.05 * Math.cos(t * 0.25)), w * 0.3, 'rgba(255,211,196,0.55)');
      blob(w * (0.78 + 0.04 * Math.cos(t * 0.27)), h * (0.72 + 0.05 * Math.sin(t * 0.33)), w * 0.28, 'rgba(217,232,255,0.6)');
      if (festival === 'midAutumn') {
        blob(w * 0.82, h * 0.2, 160 * dpr, 'rgba(255,224,138,0.7)');
        ctx.fillStyle = '#FFF3C4'; ctx.beginPath(); ctx.arc(w * 0.82, h * 0.2, 75 * dpr, 0, Math.PI * 2); ctx.fill();
      }
      for (let i = 0; i < 30; i++) {
        const seed = i * 0.6180339;
        const r = fmod(seed * 11, 1);
        const x = fmod(seed * 7.3, 1) * w + Math.sin(t * 0.8 + i) * 16 * dpr;
        const speed = (18 + fmod(seed * 13, 1) * 26) * dpr;
        const span = h + 80 * dpr;
        const prog = fmod(fmod(seed * 3.1, 1) * span + t * speed, span);
        const down = prog - 40 * dpr, up = span - prog - 40 * dpr;
        const sq = (size, color, y, rot = 0) => {
          ctx.save(); ctx.translate(x, y); ctx.rotate(rot); ctx.fillStyle = color;
          ctx.fillRect(-size / 2, -size / 2, size, size); ctx.restore();
        };
        if (festival === 'christmas') sq((6 + r * 8) * dpr, 'rgba(255,255,255,0.9)', down);
        else if (festival === 'springFestival') sq((6 + r * 8) * dpr, i % 3 === 0 ? '#F2C14E' : 'rgba(224,70,78,0.75)', up);
        else if (festival === 'newYear' || festival === 'birthday') {
          const c = ['#F2C14E', '#F4A3AF', '#86C7FA', '#9BD39B', '#C9A7F0'][i % 5];
          sq((6 + r * 7) * dpr, c, down, (t * 60 + i * 30) * Math.PI / 180);
        } else if (festival === 'halloween') sq((6 + r * 7) * dpr, i % 2 ? 'rgba(126,90,166,0.55)' : 'rgba(240,138,60,0.7)', up);
        else if (festival === 'valentine') {
          ctx.fillStyle = 'rgba(244,163,175,0.8)'; ctx.font = `${(12 + r * 16) * dpr}px sans-serif`; ctx.fillText('♥', x, up);
        } else if (i < 18) {
          const d = (8 + r * 22) * dpr;
          ctx.beginPath(); ctx.arc(x, up, d / 2, 0, Math.PI * 2);
          ctx.fillStyle = 'rgba(255,255,255,0.18)'; ctx.fill();
          ctx.strokeStyle = 'rgba(255,255,255,0.75)'; ctx.lineWidth = 1.5 * dpr; ctx.stroke();
        }
      }
      requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  }
  window.SoftBackground = { start };
})();
