/**
 * OGN 回合制战棋原型 · headless 整局回归
 *
 *   node tools/verify_proto.js          # 默认跑 5 局
 *   node tools/verify_proto.js 20       # 跑 20 局
 *
 * 从 proto/battle.html 抽取内联脚本，用最小 DOM stub 在 vm 里跑完整对局：
 * 玩家侧按「出 2 张 → 所有单位朝战场推进 → 结束回合」的朴素策略，
 * AI 侧按页面自身的 aiStep 分步执行。断言：
 *   - 每局都能在 50 轮内分出胜负（不卡死）
 *   - 单位坐标合法：战场行不含裂隙、双方各在自己半场、一格一单位
 *   - Hold / Conquer / Showdown 三类事件均有机会触发
 * 不验证画面，只验证规则内核。构建原型：python tools/build_ogn_proto.py
 */
const fs = require('fs');
const vm = require('vm');
const path = require('path');

const HTML = path.join(__dirname, '..', 'proto', 'battle.html');
const html = fs.readFileSync(HTML, 'utf8');
const js = html.slice(html.indexOf('<script>') + 8, html.lastIndexOf('</script>'));
if (!js.includes('const POOL')) throw new Error('battle.html 内联脚本提取失败');

function el() {
  return {innerHTML:'', textContent:'', value:'', disabled:false, style:{}, dataset:{},
    classList:{add(){}, remove(){}}, addEventListener(){}, scrollTop:0, scrollHeight:0,
    onclick:null, oninput:null, onchange:null, closest(){return null;}};
}

const SIM = `
var RESULT = (function(){
  function drain(){
    let n=0;
    while(__timers.length && n++<1500){ __timers.shift()(); }
    return n;
  }
  function playerTurn(){
    for(let k=0;k<2;k++){
      const p=S.ps[0];
      const i=p.hand.findIndex(cid=>canPlay(cid));
      if(i<0) break;
      let col=-1;
      for(let c=0;c<7;c++) if(c!==3 && !unitsAt(c,5).length){col=c;break;}
      if(col<0) break;
      playCard(i,col);
    }
    let guard=0;
    while(guard++<40){
      const u=S.units.find(x=>x.side===0 && !x.exhausted);
      if(!u) break;
      const rs=reachable(u);
      if(!rs.length){u.exhausted=true;continue;}
      const t=rs.find(x=>bfOf(x.c,x.r)!==null) || rs.sort((a,b)=>Math.abs(3-a.r)-Math.abs(3-b.r))[0];
      moveUnit(u.uid,t.c,t.r);
    }
    endTurn();
  }
  const rounds=[], bad=[];
  for(let i=0;i<50 && S.winner===null;i++){
    if(S.side!==0){ drain(); continue; }
    playerTurn(); drain();
    rounds.push({t:S.turn, me:S.ps[0].score, foe:S.ps[1].score, units:S.units.length});
    for(const u of S.units){
      if(u.row===3 && u.col===3) bad.push('unit on rift');
      if(u.side===0 && [3,4,5].indexOf(u.row)<0) bad.push('P0 invalid row '+u.row);
      if(u.side===1 && [1,2,3].indexOf(u.row)<0) bad.push('P1 invalid row '+u.row);
    }
    const occ={};
    for(const u of S.units){const k=u.col+','+u.row;occ[k]=(occ[k]||0)+1;if(occ[k]>1)bad.push('stack '+k);}
    if(bad.length>6) break;
  }
  const L=S.log.map(x=>x.m).join('\\n');
  return {
    winner:S.winner, turn:S.turn, score:[S.ps[0].score,S.ps[1].score], rounds:rounds.length,
    showdowns:(L.match(/Showdown/g)||[]).length,
    holds:(L.match(/据守 Hold/g)||[]).length,
    conquers:(L.match(/征服 Conquer/g)||[]).length,
    endRule:(L.match(/第 8 分条件不满足/g)||[]).length,
    bad:bad.slice(0,8)
  };
})();
`;

function runOnce() {
  const els = {}, timers = [];
  const ctx = {
    document:{getElementById:id => els[id] || (els[id] = el())},
    location:{protocol:'file:'}, console,
    setTimeout:f => {timers.push(f); return timers.length;},
    clearTimeout:() => {},
    __timers:timers
  };
  vm.createContext(ctx);
  vm.runInContext(js, ctx, {filename:'battle.inline.js'});
  vm.runInContext(SIM, ctx);
  return ctx.RESULT;
}

const games = Math.max(1, Math.min(100, parseInt(process.argv[2] || '5', 10)));
const all = [];
for (let i = 0; i < games; i++) all.push(runOnce());

all.forEach((r, i) => console.log(
  `#${i + 1}  winner=${r.winner}  T${r.turn}  score=${r.score.join(':')}  ` +
  `rounds=${r.rounds}  showdown=${r.showdowns}  hold=${r.holds}  conquer=${r.conquers}  ` +
  `endRule=${r.endRule}  bad=${r.bad.length}`));

const wins = [0, 0], turns = [];
let events = {showdown:0, hold:0, conquer:0, endRule:0}, bad = 0;
for (const r of all) {
  if (r.winner !== null) wins[r.winner]++;
  turns.push(r.turn);
  events.showdown += r.showdowns; events.hold += r.holds;
  events.conquer += r.conquers; events.endRule += r.endRule;
  bad += r.bad.length;
}
console.log(`\n汇总 ${games} 局：玩家胜 ${wins[0]} / AI 胜 ${wins[1]} / 未分胜负 ${games - wins[0] - wins[1]}，` +
  `回合 ${Math.min(...turns)}–${Math.max(...turns)}，事件合计 ${JSON.stringify(events)}，坐标违规 ${bad}`);

const fail = [];
if (wins[0] + wins[1] !== games) fail.push('存在未分胜负的对局（可能卡死）');
if (bad) fail.push('存在坐标/堆叠违规');
if (!events.showdown || !events.hold || !events.conquer) fail.push('有核心规则事件从未触发');
if (Math.max(...turns) > 20) fail.push('触发失败信号 B：单局 >20 回合');
if (fail.length) {console.error('FAIL: ' + fail.join('; ')); process.exit(1);}
console.log('PASS: 回合制链路、格子不变量、得分与战斗事件均正常');
