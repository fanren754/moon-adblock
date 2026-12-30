import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { evaluate_playground, inspect_snapshot_hex, version } from '../web/engine.js';
import { presets, resources } from '../web/presets.js';

const manifest = readFileSync(new URL('../moon.mod', import.meta.url), 'utf8');
assert.equal(version(), manifest.match(/^version = "(.+)"$/m)[1]);
const run = input => JSON.parse(evaluate_playground(JSON.stringify(input)));
const inspect = hex => JSON.parse(inspect_snapshot_hex(hex));
const results = presets.map(run);
assert.equal(results.length, 5);
for (const result of results) {
  assert.equal(result.ok, true, result.error);
  const { snapshot } = result;
  assert.match(snapshot.header_hex, /^4d 41 44 42 00 01 00 00( [0-9a-f]{2}){4}$/);
  assert.ok(snapshot.bytes_length > 12);
  assert.ok(snapshot.roundtrip_ok && snapshot.bytes_identical &&
    snapshot.evidence_identical && snapshot.cosmetics_identical);
  assert.match(snapshot.bytes_hex, /^[0-9a-f]+$/);
  assert.equal(snapshot.bytes_hex.length, snapshot.bytes_length * 2);
  const { rule_count, network_rule_count, cosmetic_rule_count } = result.new_compile;
  assert.deepEqual(inspect(snapshot.bytes_hex), {
    ok: true, error: null, bytes_length: snapshot.bytes_length, header_hex: snapshot.header_hex,
    rule_count, network_rule_count, cosmetic_rule_count,
  });
  assert.equal(Object.keys(result.new_compile.stats).length, 13);
}

const [checkout, masks, css, frame, audit] = results;
for (const item of [checkout, masks, css, audit]) assert.equal(item.iframe, null);
assert.deepEqual(run({ ...presets[0], iframe_url: null, iframe_party_mode: null }), checkout);
assert.deepEqual(checkout.before_evidence, { decision: 'Allow', block_line: 1, allow_line: 2 });
assert.deepEqual(checkout.after_evidence, { decision: 'Block', block_line: 1, allow_line: null });
assert.equal(checkout.decision_changed, true);
assert.equal(masks.resolved_party, 'ThirdParty');
assert.equal(masks.before_evidence.decision, 'Block');
assert.equal(masks.after_evidence.decision, 'NoMatch');
assert.equal(run({ ...presets[1], psl_rules: 'uk' }).resolved_party, 'FirstParty');
assert.equal(css.page_policy_after.generichide, 1);
assert.deepEqual(css.cosmetics_after.active, [{ selector: '.local', line: 3 }]);
assert.deepEqual(css.cosmetics_after.exempted, [{ selector: '.account', hide_line: 4, allow_line: 5 }]);
assert.ok(css.cosmetic_changed && css.cosmetic_changes_text.includes('- L1 .banner'));
const empty = { document: null, elemhide: null, genericblock: null, generichide: null };
assert.deepEqual(run({ ...presets[3], iframe_party_mode: null }), frame);
assert.deepEqual(frame.iframe, {
  url: presets[3].iframe_url, resolved_party: 'ThirdParty',
  parent_policy_before: empty, parent_policy_after: { ...empty, genericblock: 5 },
  child_own_policy_before: empty, child_own_policy_after: { ...empty, generichide: 6 },
});
assert.equal(frame.resolved_party, 'ThirdParty');
assert.deepEqual(frame.page_policy_before, empty);
assert.deepEqual(frame.page_policy_after, { ...empty, genericblock: 5, generichide: 6 });
assert.equal(frame.before_evidence.decision, 'Block');
assert.equal(frame.after_evidence.decision, 'NoMatch');
assert.ok(frame.decision_changed && frame.cosmetic_changed);
assert.equal(frame.network_changes_text, 'request: Block (block L1) -> NoMatch');
assert.equal(frame.cosmetic_changes_text, presets[3].iframe_url + '\n  - L2 .ad-slot');
assert.deepEqual(frame.cosmetics_before.active, [{ selector: '.ad-slot', line: 2 }]);
assert.deepEqual(frame.cosmetics_after.active, []);
assert.deepEqual(frame.cosmetics_after.exempted, [{ selector: '.frame-note', hide_line: 3, allow_line: 4 }]);
assert.equal(audit.new_compile.complete, false);
assert.equal(audit.new_compile.stats.skipped_exceptions, 1);
assert.match(audit.new_compile.report_text, /\n  \| +\^/);
const bytes = Buffer.from(audit.snapshot.bytes_hex, 'hex');
for (const [offset, error] of [[12, 'ChecksumMismatch'], [0, 'InvalidMagic']]) {
  const copy = Buffer.from(bytes);
  copy[offset] ^= 1;
  assert.deepEqual(inspect(copy.toString('hex')), { ok: false, error });
}
assert.deepEqual(inspect('4D 41 44 42'), { ok: false, error: 'Truncated' });
for (const invalid of ['a', 'zz']) assert.deepEqual(inspect(invalid), { ok: false, error: 'InvalidHex' });
const rejected = run({ ...presets[4], strict_mode: true });
assert.ok(!rejected.ok && !rejected.snapshot && !rejected.after_evidence);
assert.equal(new Set(resources).size, 15);
for (const resource of resources) assert.ok(run({ ...presets[0], resource }).ok);
console.log('MoonBit ' + version() + ' passed all 5 presets, iframe inheritance, MADB inspection, 15 resource types and strict rejection.');
