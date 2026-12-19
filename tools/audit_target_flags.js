// 全卡牌目标限定审计 v2（源码级）：
//   1. 从各效果表源码抽取 卡id → op 标志（scope/bf_only/base_only/same_loc）
//   2. 对照 data/cards.json 官方描述的目标短语
//   3. 比港教训：描述无敌我限定但 scope 非 any；风箱教训：描述无「战场」限定但 bf_only=true
//   4. _target_ok 覆盖率：BattleSim 打开的 pending kind vs BattleScreen 处理的 kind
const fs = require('fs');

const cards = (() => {
  const d = JSON.parse(fs.readFileSync('data/cards.json', 'utf8'));
  return d.game ? d.game.cards : (d.cards || d);
})();
const byId = {};
for (const c of cards) byId[c.id] = c;

// ---- 1. 抽取效果表：卡 id → ops ----
const FILES = ['scripts/ExtraEffects.gd', 'scripts/RadEffects.gd', 'scripts/LegendEffects.gd',
  'scripts/EffectData.gd', 'scripts/EffectRuntime.gd', 'scripts/BattleSim.gd'];
const idRe = /"([a-z]{3}-[a-z0-9]+-\d+)":\s*\{/;
const results = [];   // {id, op, scope, bf_only, base_only, same_loc, file, line}
for (const f of FILES) {
  const src = fs.readFileSync(f, 'utf8').split('\n');
  let curId = null;
  let curIndent = 0;
  for (let i = 0; i < src.length; i++) {
    const line = src[i];
    const m = line.match(idRe);
    if (m && (line.trim().startsWith('"') || line.includes(': {'))) {
      curId = m[1];
      curIndent = line.indexOf('"');
    }
    if (!curId) continue;
    // 卡块结束：遇到下一个同级 key（新的卡 id 或文件段注释）
    const om = line.match(/"op":\s*"([a-z_0-9]+)"/);
    if (om) {
      // 向下收集本 op 对象的标志（到该行结束或后续 1-3 行的同语句延续）
      let blob = line;
      for (let k = 1; k <= 3 && i + k < src.length; k++) {
        const nx = src[i + k];
        if (idRe.test(nx) || nx.trim().startsWith('#')) break;
        blob += ' ' + nx.trim();
        if (nx.includes('}]') || nx.trim().endsWith('},') || nx.trim().endsWith('}')) break;
      }
      const scope = (blob.match(/"scope":\s*"([a-z_]+)"/) || [])[1] || '';
      const bf_only = /"bf_only":\s*true/.test(blob);
      const base_only = /"base_only":\s*true/.test(blob);
      const same_loc = /"same_loc":\s*true/.test(blob);
      results.push({ id: curId, op: om[1], scope, bf_only, base_only, same_loc,
        file: f.replace('scripts/', ''), line: i + 1 });
    }
  }
}
console.log('抽取 op 块：', results.length);

// ---- 2. 对照描述 ----
const flags = [];
let checked = 0;
const seen = new Set();
for (const r of results) {
  const c = byId[r.id];
  if (!c || !c.description) continue;
  const key = r.id + '|' + r.op + '|' + r.scope + '|' + r.bf_only;
  if (seen.has(key)) continue;
  seen.add(key);
  const desc = c.description.replace(/\n/g, ' ');
  // 只审指向单位的 op（名字里含 damage/buff/debuff/stun/destroy/bounce/ready/might/gain/banish/move_base）
  if (!/damage|buff|debuff|stun|destroy|bounce|ready|might|gain|banish|move_base|fleeing/.test(r.op)) continue;
  // 从描述找目标短语（取含「单位」的片段）
  const km = desc.match(/[^。；]*?(最多[两三一]|一名|任意数量的)[^。；]*?单位[^。；]*?/);
  const phrase = km ? km[0].trim() : null;
  if (!phrase) continue;
  checked++;
  const why = [];
  const has_enemy = phrase.includes('敌方');
  const has_own = phrase.includes('友方');
  const has_bf = phrase.includes('战场');
  const has_pos = phrase.includes('位置');
  if (has_enemy && r.scope && r.scope !== 'enemy' && r.scope !== 'any')
    why.push(`描述「敌方」→ 应 scope=enemy，实现 ${r.scope}`);
  if (has_own && r.scope && r.scope !== 'own' && r.scope !== 'any')
    why.push(`描述「友方」→ 应 scope=own，实现 ${r.scope}`);
  if (!has_enemy && !has_own && r.scope && r.scope !== 'any')
    why.push(`描述无敌我限定 → 应 any，实现 ${r.scope}（比港同类）`);
  if (has_bf && !r.bf_only)
    why.push('描述「战场」限定 → 未限 bf_only（可能过宽，需人工确认）');
  if (!has_bf && !has_pos && r.bf_only)
    why.push('描述无「战场」限定 → bf_only=true 排除基地单位（风箱同类）');
  if (has_pos && !r.same_loc && r.op === 'damage')
    why.push('描述「同一位置」→ 未实现 same_loc');
  if (why.length)
    flags.push({ id: r.id, name: c.name, op: r.op, scope: r.scope || '(默认)',
      bf_only: r.bf_only, phrase, why, file: r.file, line: r.line });
}
console.log('检查目标类 op：', checked, '，疑似：', flags.length);
for (const f of flags) {
  console.log(`  [${f.id}] ${f.name} · op=${f.op} scope=${f.scope} bf_only=${f.bf_only}`);
  console.log(`      描述片段：「${f.phrase}」`);
  for (const w of f.why) console.log('      ⚠ ' + w);
  console.log(`      @ ${f.file}:${f.line}`);
}
fs.writeFileSync('reports/audit_target_flags.json', JSON.stringify(flags, null, 2));

// ---- 3. _target_ok 覆盖率：BattleSim pending kinds vs BattleScreen 处理 ----
const simSrc = fs.readFileSync('scripts/BattleSim.gd', 'utf8');
const scrSrc = fs.readFileSync('scripts/BattleScreen.gd', 'utf8');
const kindRe = /"kind":\s*"([a-z_0-9]+)"/g;
const kinds = new Set();
for (const m of simSrc.matchAll(kindRe)) kinds.add(m[1]);
// pending_target 赋值块里带 "options" 的 kind → 走浮层，不需要 _target_ok
const withOptions = new Set();
for (const m of simSrc.matchAll(/pending_target\s*=\s*\{[^}]{0,400}/g)) {
  const blob = m[0];
  const km = blob.match(/"kind":\s*"([a-z_0-9]+)"/);
  if (km && blob.includes('"options"')) withOptions.add(km[1]);
}
// _target_ok 处理的 kind
const okSrc = scrSrc.slice(scrSrc.indexOf('func _target_ok'), scrSrc.indexOf('func _zone_of'));
const handled = new Set();
for (const m of okSrc.matchAll(/"([a-z_0-9]+)"/g)) handled.add(m[1]);
const missing = [];
for (const k of kinds) {
  if (handled.has(k)) continue;
  missing.push({ kind: k, via_options: withOptions.has(k) });
}
console.log('\n=== pending kind 覆盖率：共', kinds.size, '，_target_ok 未处理：', missing.length, '===');
for (const m of missing) {
  console.log(`  kind="${m.kind}"  ${m.via_options ? '→ 走浮层(options)，无需处理' : '⚠ 直接点选单位，落入兜底'}`);
}
fs.writeFileSync('reports/audit_target_kinds.json', JSON.stringify({ missing }, null, 2));
console.log('\n明细：reports/audit_target_flags.json · reports/audit_target_kinds.json');
