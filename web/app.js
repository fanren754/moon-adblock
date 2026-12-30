import { evaluate_playground, inspect_snapshot_hex, version } from './engine.js';
import { presets, resources } from './presets.js';

const words = {
  title: ['Browser Playground', '在线交互演练场'],
  subtitle: ['Compare filter lists and trace each decision to the rule that made it.', '对比两版过滤规则，追踪每次判定对应的原始行号。'],
  local: ['MoonBit engine · Local', 'MoonBit 引擎 · 本地运行'],
  privacy: ['Runs locally. Shared links include your rules and URLs.', '在本地运行。分享链接包含规则和网址。'],
  share: ['Share', '分享链接'],
  copied: ['Copied', '已复制'],
  shareHint: ['Copy a link containing all inputs', '复制包含所有输入的链接'],
  copyLink: ['Copy this link', '请复制此链接'],
  light: ['Switch to light theme', '切换为浅色主题'],
  dark: ['Switch to dark theme', '切换为深色主题'],
  checkout: ['Checkout regression', '结账防误拦回归'],
  masks: ['Ordered masks & PSL', '有序类型掩码与 PSL'],
  policy: ['Page policy & CSS', '页面豁免与 CSS 溯源'],
  inheritance: ['Iframe inheritance', '跨框架策略继承'],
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
  iframe: ['Child iframe', '子框架'],
  frameUrl: ['Iframe URL', '子框架 URL'],
  frameParty: ['Iframe party', '子框架关系'],
  parent: ['Parent', '父页面'],
  child: ['Child', '子框架'],
  merged: ['Merged', '合并策略'],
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
  tamper: ['Simulate 1-byte tamper', '模拟篡改 1 字节'],
  corruptMagic: ['Corrupt header magic', '篡改文件头魔数'],
  reset: ['Reset test', '重置测试'],
  download: ['Download .madb', '下载 .madb'],
  tooLarge: ['Inspection and download are available up to 64 KiB.', '篡改测试和下载仅适用于不超过 64 KiB 的快照。'],
  InvalidIframeUrl: ['Enter a valid iframe URL or leave it blank.', '请输入有效的子框架 URL 或留空。'],
  InvalidUrl: ['Enter a valid target URL with a scheme and host.', '请输入带协议和主机名的有效目标 URL。'],
  InvalidSourceUrl: ['Enter a valid page URL with a scheme and host.', '请输入带协议和主机名的有效页面 URL。'],
  'Strict compilation failed': ['Strict compilation failed. Fix the reported lines to resume replay.', '严格编译失败。请修正报告中的问题行后再重放。'],
  engineError: ['Evaluation failed. Check your inputs and try again.', '计算失败。请检查输入并重试。'],
};
const presetTitles = [
  ['Checkout Overblock Regression', '结账防误拦回归'],
  ['Ordered Masks & PSL', '有序类型掩码与 PSL'],
  ['Page Policy & CSS #@# Provenance', '页面豁免与 CSS #@# 溯源'],
  ['Iframe inheritance', '跨框架策略继承'],
  ['Subscription Audit & MADB v1 Snapshot', '订阅体检与 MADB v1 快照'],
];
const $ = id => document.getElementById(id);
const root = document.documentElement;
const state = {
  lang: navigator.language.startsWith('zh') ? 'zh' : 'en',
  theme: 'dark',
  mode: 'import',
  css_side: 'after',
  audit_side: 'new',
};
const translate = pair => pair[state.lang === 'zh' ? 1 : 0];
const t = key => words[key] ? translate(words[key]) : key;
const fields = ['old_rules', 'new_rules', 'url', 'source_url', 'resource', 'party_mode', 'psl_rules',
  'iframe_url', 'iframe_party_mode'];
const frameDefaults = { iframe_url: '', iframe_party_mode: 'auto' };
let result;
let timer;
let shareTimer;
let tamperStage = 0;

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
  $('share').title = t('shareHint');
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
  surface.classList.remove('highlight');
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
  const surface = area.parentElement;
  const [gutter, syntax] = surface.children;
  syntax.scrollTop = gutter.scrollTop = area.scrollTop;
  syntax.scrollLeft = area.scrollLeft;
  if (surface.classList.contains('highlight')) {
    surface.style.setProperty('--highlight-top', (Number(surface.dataset.lineTop) - area.scrollTop) + 'px');
  }
}

let highlightTimer;
function jumpToLine(area, line) {
  const lines = area.value.split('\n');
  if (line < 1 || line > lines.length) return;
  const start = line === 1 ? 0 : lines.slice(0, line - 1).join('\n').length + 1;
  const style = getComputedStyle(area);
  const height = parseFloat(style.lineHeight);
  const top = parseFloat(style.paddingTop) + (line - 1) * height;
  area.focus({ preventScroll: true });
  area.setSelectionRange(start, start + lines[line - 1].length);
  area.scrollTop = top - (area.clientHeight - height) / 2;
  area.scrollLeft = 0;
  area.scrollIntoView({ block: 'center' });
  clearTimeout(highlightTimer);
  document.querySelector('.surface.highlight')?.classList.remove('highlight');
  const surface = area.parentElement;
  surface.dataset.lineTop = top;
  surface.classList.add('highlight');
  sync(area);
  highlightTimer = setTimeout(() => surface.classList.remove('highlight'), 1200);
}

function lineChip(revision, text, line) {
  const button = element('button', text, 'chip');
  button.title = t(revision) + ' · L' + line;
  button.setAttribute('aria-label', t(revision) + ' · ' + text);
  button.onclick = () => jumpToLine($(revision + '_rules'), line);
  return button;
}

function chip(side, label, line) {
  return lineChip(side === 'before' ? 'old' : 'new', (label ? label + ' ' : '') + 'L' + line, line);
}

function verdict(side, evidence) {
  const box = element('div', undefined, 'verdict');
  const badge = element('strong', evidence.decision, evidence.decision);
  badge.prepend(icon(evidence.decision));
  const lines = element('div', undefined, 'chips');
  if (evidence.block_line) lines.append(chip(side, 'block', evidence.block_line));
  if (evidence.allow_line) lines.append(chip(side, 'allow', evidence.allow_line));
  if (!lines.childElementCount) lines.textContent = '—';
  box.append(element('small', t(side)), badge, lines);
  return box;
}

function diff(id, changed, text) {
  const node = $(id);
  node.classList.toggle('changed', changed);
  node.textContent = text;
  if (!changed) return;
  // Match only engine-formatted references, never line-like text in selectors.
  const network = id === 'network_diff';
  const pattern = network ? /(block|allow) L(\d+)/g : /^  ([-+]) L(\d+)/gm;
  const arrow = text.indexOf(' -> ');
  let start = 0;
  node.replaceChildren();
  for (const match of text.matchAll(pattern)) {
    const before = network ? match.index < arrow : match[1] === '-';
    const offset = network ? match.index : match.index + 4;
    node.append(text.slice(start, offset), chip(before ? 'before' : 'after', network ? match[1] : '', Number(match[2])));
    start = match.index + match[0].length;
  }
  node.append(text.slice(start));
}

function renderPolicy(side, policy) {
  const frame = result.iframe;
  const controls = $('controls');
  const lineage = $('lineage');
  controls.hidden = !!frame;
  lineage.hidden = !frame;
  controls.replaceChildren();
  lineage.replaceChildren();
  if (!frame) {
    for (const [name, line] of Object.entries(policy)) {
      controls.append(line ? chip(side, '$' + name, line) : element('code', '$' + name));
    }
    return;
  }
  for (const [label, source] of [
    ['parent', frame['parent_policy_' + side]],
    ['child', frame['child_own_policy_' + side]],
    ['merged', policy],
  ]) {
    const group = element('div');
    group.append(element('small', t(label)));
    for (const [name, line] of Object.entries(source)) {
      if (line) group.append(chip(side, '$' + name, line));
    }
    if (group.childElementCount === 1) group.append('—');
    if (lineage.childElementCount) lineage.append(icon('arrow'));
    lineage.append(group);
  }
}

function renderCSS() {
  const side = state.css_side;
  select('css_side', side);
  renderPolicy(side, result['page_policy_' + side]);
  const css = result['cosmetics_' + side];
  const selectors = $('selectors');
  selectors.replaceChildren();
  function row(kind, selector, hide, allow) {
    const node = element('div', undefined, 'selector ' + kind);
    const lines = element('div', undefined, 'chips');
    if (hide) lines.append(chip(side, 'hide', hide));
    if (hide && allow) lines.append('→');
    if (allow) lines.append(chip(side, 'allow', allow));
    node.append(element('span', t(kind)), element('code', selector), lines);
    selectors.append(node);
  }
  for (const m of css.active) row('active', m.selector, m.line);
  for (const m of css.exempted) row('exempt', m.selector, m.hide_line, m.allow_line);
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
  const report = $('report_text');
  const text = audit.report_text;
  report.replaceChildren();
  let start = 0;
  for (const match of text.matchAll(/^(\d+):(\d+): (Fatal|Warning)\[/gm)) {
    // Only LF separates report lines. Unicode separators can occur in excerpts.
    if (match.index > 0 && text[match.index - 1] !== '\n') continue;
    const [, line, column] = match;
    const location = line + ':' + column;
    report.append(text.slice(start, match.index), lineChip(state.audit_side, location, Number(line)));
    start = match.index + location.length;
  }
  report.append(text.slice(start));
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
  $('tamper').disabled = $('download').disabled = !data.bytes_hex;
  $('tamper').querySelector('span').textContent = t(['tamper', 'corruptMagic', 'reset'][tamperStage]);
  const output = $('inspection');
  output.textContent = data.bytes_hex ? '' : t('tooLarge');
  if (tamperStage && data.bytes_hex) {
    // Always start from the original. Byte 12 begins the MADB v1 payload.
    const hex = data.bytes_hex;
    const low = (tamperStage === 1 ? 12 : 0) * 2 + 1;
    const flipped = (parseInt(hex[low], 16) ^ 1).toString(16);
    const inspected = JSON.parse(inspect_snapshot_hex(hex.slice(0, low) + flipped + hex.slice(low + 1)));
    output.textContent = 'Engine::from_bytes -> ' + (inspected.ok ? 'Ok' : 'Err(' + inspected.error + ')');
  }
}

$('tamper').onclick = () => {
  tamperStage = (tamperStage + 1) % 3;
  renderSnapshot(result.snapshot);
};
$('download').onclick = () => {
  const { bytes_hex: hex, bytes_length: length } = result.snapshot;
  const bytes = new Uint8Array(length);
  for (let i = 0; i < length; i++) bytes[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  const link = element('a');
  link.href = URL.createObjectURL(new Blob([bytes], { type: 'application/octet-stream' }));
  link.download = 'moon-adblock-v' + version() + '.madb';
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 1000);
};

function render() {
  $('error').hidden = result.ok;
  $('error').textContent = result.ok ? '' : t(result.error);
  $('url').setAttribute('aria-invalid', String(result.error === 'InvalidUrl'));
  $('source_url').setAttribute('aria-invalid', String(result.error === 'InvalidSourceUrl'));
  $('iframe_url').setAttribute('aria-invalid', String(result.error === 'InvalidIframeUrl'));
  $('iframe_resolved').textContent = result.iframe?.resolved_party || '';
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

function readInputs() {
  const input = { strict_mode: state.mode === 'strict' };
  for (const key of fields) input[key] = $(key).value;
  return input;
}

function evaluate() {
  clearTimeout(timer);
  tamperStage = 0;
  const json = JSON.stringify(readInputs());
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

function loadInputs(input, index) {
  const preset = { ...frameDefaults, ...input };
  state.mode = preset.strict_mode ? 'strict' : 'import';
  state.css_side = 'after';
  state.audit_side = 'new';
  $('report').open = false;
  delete $('report').dataset.manual;
  $('psl').open = index === 1;
  $('iframe_box').open = !!preset.iframe_url.trim();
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

function sharedInputs() {
  if (!/^#s=[A-Za-z0-9_-]+$/.test(location.hash)) return null;
  try {
    const raw = atob(location.hash.slice(3).replaceAll('-', '+').replaceAll('_', '/'));
    const bytes = Uint8Array.from(raw, c => c.charCodeAt(0));
    const data = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
    if (typeof data?.strict_mode !== 'boolean') return null;
    const input = { ...frameDefaults, ...data };
    const modes = ['auto', 'first', 'third'];
    if (!fields.every(key => typeof input[key] === 'string') ||
        !resources.includes(input.resource) || !modes.includes(input.party_mode) ||
        !modes.includes(input.iframe_party_mode)) return null;
    return input;
  } catch {
    return null;
  }
}

$('share').onclick = async () => {
  const bytes = new TextEncoder().encode(JSON.stringify(readInputs()));
  let raw = '';
  for (const byte of bytes) raw += String.fromCharCode(byte);
  const encoded = btoa(raw).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
  location.hash = 's=' + encoded;
  try {
    await navigator.clipboard.writeText(location.href);
    const label = $('share').querySelector('span');
    label.textContent = t('copied');
    $('share').classList.add('copied');
    $('share').querySelector('use').setAttribute('href', '#check');
    clearTimeout(shareTimer);
    shareTimer = setTimeout(() => {
      label.textContent = t('share');
      $('share').classList.remove('copied');
      $('share').querySelector('use').setAttribute('href', '#link');
    }, 1800);
  } catch {
    window.prompt(t('copyLink'), location.href);
  }
};

for (const [index, button] of Array.from($('presets').children).entries()) {
  button.value = String(index);
  button.onclick = () => loadInputs(presets[index], index);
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
    else {
      // A pending edit invalidates the previous snapshot immediately.
      $('tamper').disabled = $('download').disabled = true;
      timer = setTimeout(evaluate, 110);
    }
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
const shared = sharedInputs();
const selected = shared ? presets.findIndex(preset =>
  fields.every(key => (preset[key] ?? frameDefaults[key]) === shared[key]) &&
  preset.strict_mode === shared.strict_mode) : 0;
loadInputs(shared || presets[0], selected);
