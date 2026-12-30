import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { evaluate_playground, version } from '../web/engine.js';
import { presets, resources } from '../web/presets.js';

const manifest = readFileSync(new URL('../moon.mod', import.meta.url), 'utf8');
assert.equal(version(), manifest.match(/^version = "(.+)"$/m)[1]);
const run = input => JSON.parse(evaluate_playground(JSON.stringify(input)));
const results = presets.map(run);
assert.equal(results.length, 4);
for (const result of results) {
  assert.equal(result.ok, true, result.error);
  const { snapshot } = result;
  assert.match(snapshot.header_hex, /^4d 41 44 42 00 01 00 00( [0-9a-f]{2}){4}$/);
  assert.ok(snapshot.bytes_length > 12);
  assert.ok(snapshot.roundtrip_ok && snapshot.bytes_identical &&
    snapshot.evidence_identical && snapshot.cosmetics_identical);
  assert.equal(Object.keys(result.new_compile.stats).length, 13);
}

const [checkout, masks, css, audit] = results;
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
assert.equal(audit.new_compile.complete, false);
assert.equal(audit.new_compile.stats.skipped_exceptions, 1);
assert.match(audit.new_compile.report_text, /\n  \| +\^/);
const rejected = run({ ...presets[3], strict_mode: true });
assert.ok(!rejected.ok && !rejected.snapshot && !rejected.after_evidence);
assert.equal(new Set(resources).size, 15);
for (const resource of resources) assert.ok(run({ ...presets[0], resource }).ok);
console.log('MoonBit ' + version() + ' passed all 4 presets, 15 resource types and strict rejection.');
