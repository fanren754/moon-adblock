import { evaluate_playground, version } from './engine.js';
import { presets, resources } from './presets.js';

const words = {
  title: ['Browser Playground', '在线交互演练场'],
  subtitle: ['Compare filter lists and trace each decision to the rule that made it.', '对比两版过滤规则，追踪每次判定对应的原始行号。'],
  local: ['MoonBit engine · Local', 'MoonBit 引擎 · 本地运行'],
  privacy: ['Rules and requests stay in this browser.', '规则和请求仅在本地浏览器中处理。'],
  light: ['Switch to light theme', '切换为浅色主题'],
  dark: ['Switch to dark theme', '切换为深色主题'],
  checkout: ['Checkout regression', '结账防误拦回归'],
  masks: ['Ordered masks & PSL', '有序类型掩码与 PSL'],
  policy: ['Page policy & CSS', '页面豁免与 CSS 溯源'],
  audit: ['Subscription audit & MADB', '订阅体检与 MADB 快照'],
  rules: ['Filter lists', '过滤规则'],
  import: ['Import', '导入'],
  strict: ['Strict', '严格'],
  importHint: ['Audit skipped lines and replay the accepted rules', '审计跳过的行，用已接受的规则重放'],
  strictHint: ['Stop replay if either list has fatal diagnostics', '任何一版出现致命诊断时停止重放'],
  old: ['Old rules', '旧规则'],
  new: ['New rules', '新规则'],
  copy: ['Copy old → new', '复制旧规则 → 新规则'],
  request: ['Request context', '请求上下文'],
  target: ['Target URL', '目标 URL'],
  page: ['Page URL', '页面 URL'],
  resource: ['Resource type', '资源类型'],
  party: ['Party', '请求关系'],
  auto: ['Auto (PSL)', '自动 (PSL)'],
  psl: ['Public suffix rules (PSL)', '公共后缀规则 (PSL)'],
  network: ['Network decision', '网络判定'],
  before: ['Before', '变更前'],
  after: ['After', '变更后'],
  css: ['Page policy & CSS', '页面策略与 CSS'],
  active: ['Active', '生效'],
  exempt: ['Exempted', '已豁免'],
  none: ['No cosmetic matches.', '没有匹配的 CSS 规则。'],
  suppressed: ['Page policy disables element hiding.', '页面策略已禁用元素隐藏。'],
  diagnostics: ['List diagnostics', '列表诊断'],
  report: ['View compiler report', '查看编译报告'],
  skipped: ['Skipped exceptions can cause overblocking.', '跳过例外规则可能造成误拦。'],
  complete: ['Complete', '完整'],
  partial: ['Partial import', '部分导入'],
  rejected: ['Rejected', '编译失败'],
  lines: ['lines', '行'],
  net: ['network', '网络规则'],
  blank: ['Blank', '空行'],
  comments: ['Comment', '注释'],
  headers: ['Header', '列表头'],
  blocking: ['Block', '拦截'],
  allowing: ['Allow', '允许'],
  cosmetic_hiding: ['Hide', '隐藏'],
  cosmetic_allowing: ['Exempt', '豁免'],
  duplicates: ['Duplicate', '重复'],
  unsupported: ['Unsupported', '不支持'],
  invalid: ['Invalid', '无效'],
  snapshot: ['MADB v1 snapshot', 'MADB v1 快照'],
  verified: ['Round-trip verified', '往返校验通过'],
  failed: ['Replay mismatch', '重放不一致'],
  bytes: ['Bytes', '字节'],
  evidence: ['Evidence', '判定证据'],
  cosmetics: ['CSS provenance', 'CSS 溯源'],
  InvalidUrl: ['Enter a valid target URL with a scheme and host.', '请输入带协议和主机名的有效目标 URL。'],
  InvalidSourceUrl: ['Enter a valid page URL with a scheme and host.', '请输入带协议和主机名的有效页面 URL。'],
  'Strict compilation failed': ['Strict compilation failed. Fix the reported lines to resume replay.', '严格编译失败。请修正报告中的问题行后再重放。'],
  engineError: ['Evaluation failed. Check your inputs and try again.', '计算失败。请检查输入并重试。'],
};
const presetTitles = [
  ['Checkout Overblock Regression', '结账防误拦回归'],
  ['Ordered Masks & PSL', '有序类型掩码与 PSL'],
  ['Page Policy & CSS #@# Provenance', '页面豁免与 CSS #@# 溯源'],
  ['Subscription Audit & MADB v1 Snapshot', '订阅体检与 MADB v1 快照'],
];
const $ = id => document.getElementById(id);
const root = document.documentElement;
const state = {
  lang: navigator.language.startsWith('zh') ? 'zh' : 'en',
  theme: 'dark',
  preset: 0,
  mode: 'import',
  css_side: 'after',
  audit_side: 'new',
};
const translate = pair => pair[state.lang === 'zh' ? 1 : 0];
const t = key => words[key] ? translate(words[key]) : key;
const fields = ['old_rules', 'new_rules', 'url', 'source_url', 'resource', 'party_mode', 'psl_rules'];
let result;
let timer;

function element(name, text, className) {
  const node = document.createElement(name);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  return node;
}

function icon(name, color = '') {
  const ns = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(ns, 'svg');
  const use = document.createElementNS(ns, 'use');
  use.setAttribute('href', '#' + name);
  svg.setAttribute('aria-hidden', 'true');
  if (color) svg.classList.add(color);
  svg.append(use);
  return svg;
}

function select(id, value) {
  for (const button of $(id).children) {
    button.setAttribute('aria-pressed', String(button.value === value));
  }
}

function localize() {
  root.lang = state.lang;
  root.dataset.theme = state.theme;
  document.title = t('title') + ' · moon-adblock';
  for (const node of document.querySelectorAll('[data-t]')) node.textContent = t(node.dataset.t);
  for (const [i, button] of Array.from($('presets').children).entries()) {
    button.title = translate(presetTitles[i]);
    button.setAttribute('aria-label', button.title);
  }
  for (const [key, id] of Object.entries({ rules: 'mode', css: 'css_side', diagnostics: 'audit_side', psl: 'psl_rules' })) {
    $(id).setAttribute('aria-label', t(key));
  }
  for (const button of $('mode').children) button.title = t(button.value + 'Hint');
  const dark = state.theme === 'dark';
  $('theme').title = t(dark ? 'light' : 'dark');
  $('theme').setAttribute('aria-label', $('theme').title);
  $('theme').replaceChildren(icon(dark ? 'sun' : 'moon'));
  select('language', state.lang);
  if (result) render();
}

// Highlight punctuation only. The unmodified textarea is the engine input.
// Text nodes keep even HTML-like selectors and diagnostics inert.
function paint(area) {
  const surface = area.parentElement;
  const lines = area.value.split('\n');
  const gutter = surface.querySelector('.gutter');
  const syntax = surface.querySelector('.syntax');
  gutter.textContent = lines.map((_, i) => i + 1).join('\n');
  const fragment = document.createDocumentFragment();
  for (const line of lines) {
    if (/^\s*!/.test(line)) {
      fragment.append(element('span', line, 'comment'));
    } else {
      const parts = line.split(/(@@|\|\||\^|#@#.*|##.*|\$.*)/g);
      for (const part of parts) {
        if (!part) continue;
        let color;
        if (part.startsWith('#@#') || part === '@@') color = 'exempt';
        else if (part.startsWith('##')) color = 'hide';
        else if (part.startsWith('$')) color = 'opt';
        else if (part === '||' || part === '^') color = 'anchor';
        fragment.append(color ? element('span', part, color) : part);
      }
    }
    fragment.append('\n');
  }
  syntax.replaceChildren(fragment);
  sync(area);
}

function sync(area) {
  const [gutter, syntax] = area.parentElement.children;
  syntax.scrollTop = gutter.scrollTop = area.scrollTop;
  syntax.scrollLeft = area.scrollLeft;
}

function verdict(side, evidence) {
  const box = element('div', undefined, 'verdict');
  const badge = element('strong', evidence.decision, evidence.decision);
  badge.prepend(icon(evidence.decision));
  const lines = [];
  if (evidence.block_line != null) lines.push('block L' + evidence.block_line);
  if (evidence.allow_line != null) lines.push('allow L' + evidence.allow_line);
  box.append(element('small', t(side)), badge, element('code', lines.join(' · ') || '—'));
  return box;
}

function diff(id, changed, text) {
  $(id).classList.toggle('changed', changed);
  $(id).textContent = text;
}

function renderCSS() {
  select('css_side', state.css_side);
  const policy = result['page_policy_' + state.css_side];
  const css = result['cosmetics_' + state.css_side];
  $('controls').replaceChildren(...Object.entries(policy).map(([directive, line]) =>
    element('code', '$' + directive + (line ? ' L' + line : ''), line ? 'on' : '')));
  const selectors = $('selectors');
  selectors.replaceChildren();
  function row(kind, selector, evidence) {
    const node = element('div', undefined, 'selector ' + kind);
    node.append(element('span', t(kind)), element('code', selector), element('code', evidence));
    selectors.append(node);
  }
  for (const m of css.active) row('active', m.selector, 'hide L' + m.line);
  for (const m of css.exempted) {
    const hide = m.hide_line == null ? '' : 'hide L' + m.hide_line + ' → ';
    row('exempt', m.selector, hide + 'allow L' + m.allow_line);
  }
  if (!selectors.childElementCount) selectors.textContent = t(css.suppressed_by_policy ? 'suppressed' : 'none');
  diff('css_diff', result.cosmetic_changed, result.cosmetic_changes_text);
}

// Only physical-line categories contribute to the chart. Regex and skipped
// exception counts are overlapping subsets, reported separately by MoonBit.
const categories = {
  blocking: '--red', allowing: '--green', cosmetic_hiding: '--violet',
  cosmetic_allowing: '--blue', duplicates: '--muted', unsupported: '--amber',
  invalid: '#e84a88', headers: '#8ea1e1', comments: '#66939b', blank: '#889096',
};

function renderAudit() {
  select('audit_side', state.audit_side);
  const audit = result[state.audit_side + '_compile'];
  const stats = audit.stats;
  const warnings = [];
  for (const side of ['old', 'new']) {
    const skipped = result[side + '_compile'].stats.skipped_exceptions;
    if (skipped) warnings.push(t(side) + ' · skipped_exceptions = ' + skipped);
  }
  $('warning').hidden = !warnings.length;
  $('warning').textContent = [t('skipped'), ...warnings].join('\n');
  const label = audit.complete ? 'complete' : result.ok ? 'partial' : 'rejected';
  $('totals').replaceChildren(
    element('span', stats.lines + ' ' + t('lines') + ' · ' + audit.network_rule_count + ' ' + t('net') + ' · ' + audit.cosmetic_rule_count + ' CSS'),
    element('span', t(label), 'badge ' + (audit.complete ? 'good' : 'bad')),
  );
  $('chart').replaceChildren();
  $('legend').replaceChildren();
  for (const [key, color] of Object.entries(categories)) {
    if (!stats[key]) continue;
    const bar = element('div');
    const dot = element('i');
    bar.style.flexGrow = stats[key];
    bar.style.background = dot.style.background = color.startsWith('--') ? 'var(' + color + ')' : color;
    $('chart').append(bar);
    const label = element('span');
    label.append(dot, t(key), element('b', stats[key]));
    $('legend').append(label);
  }
  $('report_text').textContent = audit.report_text;
}

function renderSnapshot(data) {
  const ok = data.roundtrip_ok;
  $('verified').className = 'badge ' + (ok ? 'good' : 'bad');
  $('verified').replaceChildren(icon(ok ? 'Allow' : 'Block'), t(ok ? 'verified' : 'failed'));
  $('size').textContent = data.bytes_length + ' B';
  $('hex').textContent = data.header_hex;
  $('parity').replaceChildren(...['bytes', 'evidence', 'cosmetics'].map(key => {
    const span = element('span', t(key));
    const same = data[key + '_identical'];
    span.prepend(icon(same ? 'check' : 'Block', same ? 'good' : 'bad'));
    return span;
  }));
}

function render() {
  $('error').hidden = result.ok;
  $('error').textContent = result.ok ? '' : t(result.error);
  $('url').setAttribute('aria-invalid', String(result.error === 'InvalidUrl'));
  $('source_url').setAttribute('aria-invalid', String(result.error === 'InvalidSourceUrl'));
  $('resolved').textContent = result.resolved_party || '';
  $('diagnostics').hidden = !result.new_compile;
  for (const id of ['network', 'css', 'snapshot']) $(id).hidden = !result.ok;
  for (const side of ['old', 'new']) {
    const count = result[side + '_compile']?.stats.lines;
    $(side + '_count').textContent = count == null ? '' : count + ' ' + (state.lang === 'en' && count === 1 ? 'line' : t('lines'));
  }
  if (result.new_compile) renderAudit();
  if (!result.ok) return;
  $('decisions').replaceChildren(
    verdict('before', result.before_evidence), icon('arrow'), verdict('after', result.after_evidence),
  );
  diff('network_diff', result.decision_changed, result.network_changes_text);
  renderCSS();
  renderSnapshot(result.snapshot);
}

function evaluate() {
  clearTimeout(timer);
  const input = { strict_mode: state.mode === 'strict' };
  for (const key of fields) input[key] = $(key).value;
  const json = JSON.stringify(input);
  try {
    const start = performance.now();
    const output = evaluate_playground(json);
    const elapsed = performance.now() - start;
    $('time').value = elapsed < 0.01 ? '< 0.01 ms' : elapsed.toFixed(2) + ' ms';
    result = JSON.parse(output);
  } catch {
    result = { ok: false, error: 'engineError' };
  }
  if (result.new_compile) {
    if (!result.ok) state.audit_side = result.new_compile.complete ? 'old' : 'new';
    const hasDiagnostics = result[state.audit_side + '_compile'].diagnostics.length > 0;
    if (hasDiagnostics && !$('report').dataset.manual) $('report').open = true;
  }
  render();
}

function loadPreset(index) {
  const preset = presets[index];
  state.preset = index;
  state.mode = preset.strict_mode ? 'strict' : 'import';
  state.css_side = 'after';
  state.audit_side = 'new';
  $('report').open = false;
  delete $('report').dataset.manual;
  $('psl').open = index === 1;
  for (const key of fields) {
    const area = $(key);
    area.value = preset[key];
    if (key === 'old_rules' || key === 'new_rules') {
      area.scrollTop = area.scrollLeft = 0;
      paint(area);
    }
  }
  select('mode', state.mode);
  select('presets', String(index));
  evaluate();
}

for (const [index, button] of Array.from($('presets').children).entries()) {
  button.value = String(index);
  button.onclick = () => loadPreset(index);
}
for (const group of ['mode', 'css_side', 'audit_side']) {
  for (const button of $(group).children) button.onclick = () => {
    state[group] = button.value;
    select(group, button.value);
    if (group === 'mode') evaluate();
    else if (group === 'css_side') renderCSS();
    else renderAudit();
  };
}
$('report').querySelector('summary').onclick = () => { $('report').dataset.manual = 'true'; };
$('copy').onclick = () => {
  const area = $('new_rules');
  area.value = $('old_rules').value;
  area.scrollTop = area.scrollLeft = 0;
  paint(area);
  evaluate();
};
for (const resource of resources) $('resource').add(new Option(resource, resource));
for (const key of fields) {
  const input = $(key);
  const editor = key === 'old_rules' || key === 'new_rules';
  if (editor) input.onscroll = () => sync(input);
  input.oninput = () => {
    if (editor) paint(input);
    clearTimeout(timer);
    if (input.tagName === 'SELECT') evaluate();
    else timer = setTimeout(evaluate, 110);
  };
}
for (const button of $('language').children) button.onclick = () => {
  state.lang = button.value;
  localize();
};
$('theme').onclick = () => {
  state.theme = state.theme === 'dark' ? 'light' : 'dark';
  localize();
};
$('version').textContent = 'v' + version();
localize();
loadPreset(0);
