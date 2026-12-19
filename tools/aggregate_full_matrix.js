// 聚合 v10 全矩阵日志：pN -> 卡组对位，按 3 seed 合并，输出最弱/最强对位。
const fs = require('fs');
const DIR = 'data/ppo_std/v10_20261130/full_report';
const OUT = 'reports/ppo_v10_full_matrix_20261201';
const DECKS = ["腕豪","虚空遁地兽","沙漠死神","标准 · 皎月女神","虚空掠夺者","荒漠屠夫","傲之追猎者","山隐之焰","含羞蓓蕾","虚空之女","沙漠皇帝","愁云使者","痛苦之拥","标准 · 无极剑圣","黑暗之女","无双剑姬","标准 · 诡术妖姬"];
const PAIRS = [];
for (let i=0;i<DECKS.length;i++) for (let j=i+1;j<DECKS.length;j++) PAIRS.push([DECKS[i],DECKS[j]]);
const agg = PAIRS.map(() => ({w:0,l:0,d:0}));
let total = {w:0,l:0,d:0};
for (const f of fs.readdirSync(DIR).filter(x=>/^seed_\d+\.log$/.test(x)).sort()) {
  const txt = fs.readFileSync(`${DIR}/${f}`,'utf8');
  for (const m of txt.matchAll(/^  p(\d+): policy=(\d+) heur=(\d+) draws=(\d+)/gm)) {
    const i = Number(m[1]); if (!agg[i]) continue;
    agg[i].w += Number(m[2]); agg[i].l += Number(m[3]); agg[i].d += Number(m[4]);
    total.w += Number(m[2]); total.l += Number(m[3]); total.d += Number(m[4]);
  }
}
const rows = agg.map((a,i)=>({...a, i, a:PAIRS[i][0], b:PAIRS[i][1], wr:a.w/(a.w+a.l||1)}));
const rated = rows.filter(r=>r.w+r.l>=20).sort((x,y)=>x.wr-y.wr);
const overall = total.w/(total.w+total.l||1);
console.log(`OVERALL ${(overall*100).toFixed(2)}%  W=${total.w} L=${total.l} D=${total.d} pairs=${rated.length}`);
console.log('--- weakest 15 ---');
for (const r of rated.slice(0,15)) console.log(`${(r.wr*100).toFixed(1)}%  p${r.i} ${r.a} vs ${r.b}  (${r.w}-${r.l})`);
console.log('--- strongest 10 ---');
for (const r of rated.slice(-10).reverse()) console.log(`${(r.wr*100).toFixed(1)}%  p${r.i} ${r.a} vs ${r.b}  (${r.w}-${r.l})`);
fs.writeFileSync(OUT+'.json', JSON.stringify({overall, total, rows}, null, 1));
fs.writeFileSync(OUT+'.md', `# PPO v10 全矩阵\n\nOverall **${(overall*100).toFixed(2)}%** (${total.w}-${total.l}, draws ${total.d})\n\n| 对位 | 胜率 | 比分 |\n|---|---|---|\n` + rated.map(r=>`| p${r.i} ${r.a} vs ${r.b} | ${(r.wr*100).toFixed(1)}% | ${r.w}-${r.l} |`).join('\n')+'\n');
console.log('wrote', OUT+'.json/.md');
