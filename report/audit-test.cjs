const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const html = fs.readFileSync(__dirname + '/template.html', 'utf8');
const between = (start, end) => {
  const i = html.indexOf(start), j = html.indexOf(end, i);
  assert.ok(i >= 0 && j > i);
  return html.slice(i, j);
};
const metric = {wall: {fmt: x => x.toFixed(3), h: 'wall'}, cpu: {fmt: x => x.toFixed(3), h: 'cpu'}, mem: {fmt: x => x.toFixed(1), h: 'mem'}};
const rank = vm.runInNewContext(between('// Best program per language', '// Tooltip of a language') + '\nrank', {METRIC: metric});
const slowText = vm.runInNewContext(between('const failText =', 'function rank(') + '\nslowText');
const prog = (lang, v, extra = {}) => ({name: lang, lang, wall: v, cpu: v, mem: v, runs: 5, failed: 0, ...extra});
const zstd = {algo:'zstd', programs:[prog('java', 1, {note:"le niveau 1 n'est pas fait"}), prog('rust', 2)], slow:[]};
assert.ok(rank(zstd, 'wall').java.excluded);
assert.equal(rank({...zstd, programs:[prog('java', 1), prog('rust', 2)]}, 'wall').java.rank, 1);
assert.match(slowText({status:'timeout'}, {env:{MAX_TIME:'7'}}), /code 124.*7 s/);
assert.match(slowText({failed:'exit code 3'}, {}), /code de sortie 3.*non enregistrée/);
assert.match(slowText({}, {}), /inconnu.*non enregistrée/);
const elements = {};
const document = {getElementById: id => elements[id] ||= {}, querySelectorAll: () => []};
const rows = [
  {algo:'a', size:'', env:{MAX_TIME:'7'}, programs:[prog('rust', 2), prog('java', 3), prog('c', 4)], slow:[]},
  {algo:'b', size:'', env:{MAX_TIME:'10'}, programs:[prog('rust', 3), prog('c', 4)], slow:[{name:'java', lang:'java', status:'timeout'}]},
];
const context = {rank, slowText, document, D:{tables:{multi:rows}, maxTime:60}, LANGS:[['rust','Rust'],['java','Java'],['c','C']],
  state:{tbl:'multi', met:'wall', open:new Set(['multib'])}, METRIC:metric, TBL_NAME:{multi:'multi-thread'},
  esc:String, renderMethod:()=>{}, langTip:()=>'', srcLink:()=>'', progName:p=>p.name, localStorage:{setItem:()=>{}}, FOREIGN_MAX:50};
const render = between('function render() {', 'function facts()');
for (const met of ['wall', 'cpu', 'mem']) {
  context.state.met = met;
  vm.runInNewContext(render + '\nrender()', context);
  assert.match(elements.title.textContent, /Rust est/);
  assert.match(elements.pod.innerHTML, /Rust.*2\/2/);
  assert.match(elements.pod.innerHTML, /Java \*.*1\/2/);
  assert.match(elements.t.innerHTML, /Délai dépassé ou code 124 · limite déclarée : 10 s/);
  assert.doesNotMatch(elements.t.innerHTML, /compté 60 s/);
}
rows[1].programs = [prog('rust', 3)];
vm.runInNewContext(render + '\nrender()', context);
assert.match(elements.title.textContent, /Comparaison complète indisponible/);
console.log('audit ranking, status and partial coverage: ok');
