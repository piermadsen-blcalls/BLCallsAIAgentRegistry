// MK-208 part 1: paid call admission on the Calls tab. The nightly agent grading reads the "are you
// being paid to call" question off the ASCND transcript (agent_call_evals.paid_* , migration 074);
// a yes becomes paid_admission_ended (not transferred, medium) or paid_admission_not_ended
// (transferred, high) in canoe_calls.flags once 075 is live. The page adds three Flag type options,
// the two badges, the counts line above the list and the "Paid call question" box in the drawer.
// On a Netlify Deploy Preview the flags are read off the eval row instead (stage C, before 075).
// The grader's side is in tests/agent-eval.test.js; the SQL side in supabase/tests/074_* and 075_*.
// index.html has no build step, so the code is lifted out of the page and run with stubs.
// Run: node --test tests/   Every call, caller and transcript here is made up.
process.env.TZ = 'America/Denver';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const html = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
function lift(decl) {
  const start = html.indexOf(decl);
  assert.ok(start >= 0, `${decl} not found in index.html`);
  let i = start + html.slice(start).search(/\)\s*\{/), depth = 0;
  i = html.indexOf('{', i);
  for (; i < html.length; i++) {
    if (html[i] === '{') depth++;
    else if (html[i] === '}' && --depth === 0) break;
  }
  return html.slice(start, i + 1);
}
const between = (a, b) => { const s = html.indexOf(a), e = html.indexOf(b, s); assert.ok(s >= 0 && e > s, `${a} .. ${b}`); return html.slice(s, e); };
const severityBlock = () => between('const FLAG_SEVERITY = {', '// A failed load, as HTML');
const paBlock = () => between('// ── PAID CALL QUESTION (MK-208)', '// ── CALL DRAWER');
// From after the page's `let paAvailable` so the switch is the context's own (a lifted let would shadow it).
const queryBlock = () => between('const paMissing', 'function crBuildQuery(');
function load(ctx, decls, names, blocks = []) {
  vm.runInNewContext(blocks.join(';\n') + ';\n' + decls.map(lift).join(';\n') + ';\n' + names.map(n => `this.${n} = ${n};`).join(' '), ctx);
  return ctx;
}
const plain = v => JSON.parse(JSON.stringify(v));
const unhtml = s => s.replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
const text = s => unhtml(s.replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
const esc = s => s == null ? '' : String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');
const PREVIEW = { hostname: 'deploy-preview-44--blcallsaiagentregistry.netlify.app' };
const LIVE = { hostname: 'blcallsaiagentregistry.netlify.app' };

test('markup: three Flag type options, the two correction buttons, the note slot, the drawer box, the tooltip', () => {
  const sel = html.slice(html.indexOf('id="cr-flag-filter"'), html.indexOf('</select>', html.indexOf('id="cr-flag-filter"')));
  assert.match(sel, /<option value="paid_admission_any">paid call admission \(either\)<\/option>\s*<option value="paid_admission_ended">paid call admission, call ended<\/option>\s*<option value="paid_admission_not_ended">paid call admission, call not ended<\/option>\s*$/);
  assert.equal((sel.match(/<option /g) || []).length, 12, 'the nine options before, plus three');
  assert.match(html, /<button class="correction-flag-btn" data-flag="paid_admission_ended">paid call admission, call ended<\/button>\s*<button class="correction-flag-btn" data-flag="paid_admission_not_ended">paid call admission, call not ended<\/button>/);
  assert.match(html, /<div class="pa-note" id="cr-pa-note" hidden><\/div>\s*<div id="cr-output">/, 'the line sits right above the list');
  assert.match(html, /<div id="drawer-paid-section">\s*<div class="drawer-section-title">Paid call question<\/div>\s*<div id="drawer-paid"><\/div>\s*<\/div>\s*<div>\s*<div class="drawer-section-title">Summary<\/div>/, 'between Compliance flags and Summary');
  assert.match(html, /id="cr-high-only"[^>]*title="Outbound dial, Facebook Marketplace, coached call, suspicious call, or paid call admission where the call was still transferred"/);
  assert.ok(!html.includes('· NEW'), 'no mock-only NEW tags');
});

test('labels, severity, badges and the strip list know the two flags; the alert whitelist does not', () => {
  const ctx = load({ location: LIVE }, ['function esc(', 'function labelOf(', 'function flagBadges('], ['flagBadges', 'callFlags', 'labelOf', 'PAID_FLAGS', 'FLAG_HELP', 'flagSeverity', 'HIGH_FLAGS'], [severityBlock()]);
  assert.equal(ctx.labelOf('paid_admission_ended'), 'paid call admission, call ended');
  assert.equal(ctx.labelOf('paid_admission_not_ended'), 'paid call admission, call not ended');
  assert.equal(ctx.labelOf('geo_mismatch'), 'geo mismatch', 'other labels unchanged');
  assert.equal(ctx.flagSeverity('paid_admission_not_ended'), 'high');
  assert.equal(ctx.flagSeverity('paid_admission_ended'), 'medium');
  assert.ok(plain(ctx.HIGH_FLAGS).includes('paid_admission_not_ended') && !plain(ctx.HIGH_FLAGS).includes('paid_admission_ended'));
  assert.deepEqual(plain(ctx.PAID_FLAGS), ['paid_admission_ended', 'paid_admission_not_ended']);
  const out = ctx.flagBadges(['geo_mismatch', 'paid_admission_ended', 'paid_admission_not_ended']);
  const order = [...out.matchAll(/class="flag-badge sev-(\w+) flag-(\w+)"/g)].map(m => `${m[1]}:${m[2]}`);
  assert.deepEqual(order, ['high:paid_admission_not_ended', 'medium:paid_admission_ended', 'info:geo_mismatch']);
  assert.match(out, /title="The agent asked if the caller was being paid to call\. The caller said yes, and the call was STILL transferred to an advertiser\.">paid call admission, call not ended</);
  assert.match(out, /title="The agent asked if the caller was being paid to call\. The caller said yes, and the call was not transferred\.">paid call admission, call ended</);
  assert.match(ctx.flagBadges(['geo_mismatch']), /title="Info severity">geo mismatch</, 'other tooltips unchanged');
  const types = html.match(/const CALLS_FLAG_TYPES = (\[[^\]]*\]);/)[1];
  assert.ok(types.includes("'paid_admission_ended'") && types.includes("'paid_admission_not_ended'"), 'strip breakdown + trend picker list them');
  const alertSrc = fs.readFileSync(path.join(__dirname, '..', 'scripts', 'alert.js'), 'utf8');
  const aiFlags = vm.runInNewContext('(' + alertSrc.match(/const AI_FLAGS = (\[[^\]]*\]);/)[1] + ')');
  assert.ok(!aiFlags.some(f => f.startsWith('paid_admission')), 'not in alert emails');
});

function filterCtx(values, location, extra = {}) {
  return load({
    location, paAvailable: true, crSortCol: 'created_at', crSortDir: -1,
    crDrpPickStart: '2026-12-01', crDrpPickEnd: '2026-12-07', crLinkScope: null, AGENTS: [], aliasesForAgent: () => [],
    crOutcomeGroupMembers: () => [], crSelectedVerticals: () => [], DASH_TZ: 'America/Denver', dashSel: { vertical: new Set(), publisher: new Set(), advertiser: new Set() },
    document: { getElementById: id => ({ value: values[id] ?? '', classList: { contains: () => false } }) }, ...extra,
  }, ['function dashAddDays(', 'function dashMtMidnight(', 'function dashMtRange(', 'function pgQuote(', 'function crSearchFilter(', 'function crBuildFilters(', 'function crBuildQuery('],
  ['crBuildFilters', 'crBuildQuery', 'paEmbed', 'paEvalTerm', 'paMissing', 'callFlags'], [severityBlock(), queryBlock()]);
}
const dq = s => decodeURIComponent(s);

test('live site: the three options filter on flags; the list query embeds the eval columns (left join)', () => {
  let ctx = filterCtx({ 'cr-flag-filter': 'paid_admission_any' }, LIVE);
  assert.match(dq(ctx.crBuildFilters()), /&or=\(flags\.cs\.\["paid_admission_ended"\],flags\.cs\.\["paid_admission_not_ended"\]\)/);
  assert.doesNotMatch(dq(ctx.crBuildFilters()), /agent_call_evals/);
  ctx = filterCtx({ 'cr-flag-filter': 'paid_admission_ended' }, LIVE);
  assert.match(dq(ctx.crBuildFilters()), /&flags=cs\.\["paid_admission_ended"\]/);
  ctx = filterCtx({ 'cr-flag-filter': 'paid_admission_not_ended' }, LIVE);
  assert.match(dq(ctx.crBuildFilters()), /&flags=cs\.\["paid_admission_not_ended"\]/);
  assert.doesNotMatch(dq(ctx.crBuildFilters(false)), /paid_admission/, 'the strip scope ignores flag picks, as before');
  const q = ctx.crBuildQuery(0);
  assert.match(q, /,compliance_reviewed,agent_call_evals\(paid_to_call,paid_taken_back,paid_quote,paid_question,paid_flag\)&created_at=/, 'left join: rows without an eval still come back');
  assert.match(q, /&order=created_at\.desc,id\.asc$/);
  ctx = filterCtx({ 'cr-flag-filter': 'geo_mismatch' }, LIVE);
  assert.match(dq(ctx.crBuildFilters()), /&flags=cs\.\["geo_mismatch"\]/, 'other options as before');
  ctx.paAvailable = false;
  assert.doesNotMatch(ctx.crBuildQuery(0), /agent_call_evals/, '074 not applied: the list loads without the columns');
  assert.equal(ctx.paEmbed('&x', 'paid_flag'), '');
  // paMissing: only the "no such column / relation" shapes for the eval columns.
  assert.ok(ctx.paMissing({ message: 'column agent_call_evals.paid_to_call does not exist (42703)' }));
  assert.ok(ctx.paMissing({ message: 'PGRST200 Could not find a relationship between canoe_calls and agent_call_evals' }));
  assert.ok(!ctx.paMissing({ message: 'canceling statement due to statement timeout (57014)' }));
  assert.ok(!ctx.paMissing({ message: 'column canoe_calls.our_outcome does not exist (42703)' }));
  assert.deepEqual(plain(ctx.callFlags({ flags: ['geo_mismatch'], agent_call_evals: { paid_flag: 'ended' } })), ['geo_mismatch'], 'live: flags only, never derived');
});

test('Deploy Preview: the options filter on the eval row with an inner embed; badges derive the flag from it', () => {
  let ctx = filterCtx({ 'cr-flag-filter': 'paid_admission_any' }, PREVIEW);
  assert.match(ctx.crBuildFilters(), /&agent_call_evals\.paid_flag=not\.is\.null/);
  assert.match(ctx.crBuildQuery(0), /,agent_call_evals!inner\(paid_to_call,paid_taken_back,paid_quote,paid_question,paid_flag\)&/);
  ctx = filterCtx({ 'cr-flag-filter': 'paid_admission_not_ended' }, PREVIEW);
  assert.match(ctx.crBuildFilters(), /&agent_call_evals\.paid_flag=eq\.not_ended/);
  ctx = filterCtx({ 'cr-flag-filter': 'paid_admission_ended' }, PREVIEW);
  assert.match(ctx.crBuildFilters(), /&agent_call_evals\.paid_flag=eq\.ended/);
  assert.doesNotMatch(dq(ctx.crBuildFilters()), /flags\.cs\.\["paid/);
  ctx = filterCtx({ 'cr-flag-filter': '' }, PREVIEW);
  assert.match(ctx.crBuildQuery(0), /,agent_call_evals\(paid_to_call,/, 'no pick: left join');
  assert.deepEqual(plain(ctx.callFlags({ flags: ['geo_mismatch'], agent_call_evals: { paid_flag: 'not_ended' } })), ['geo_mismatch', 'paid_admission_not_ended']);
  assert.deepEqual(plain(ctx.callFlags({ flags: ['paid_admission_ended'], agent_call_evals: { paid_flag: 'ended' } })), ['paid_admission_ended'], 'after 075: not twice');
  assert.deepEqual(plain(ctx.callFlags({ flags: [], agent_call_evals: null })), []);
  assert.deepEqual(plain(ctx.callFlags({ flags: [], agent_call_evals: [{ paid_flag: 'ended' }] })), ['paid_admission_ended'], 'an array-shaped embed too');
  for (const h of ['localhost', '127.0.0.1']) assert.match(filterCtx({ 'cr-flag-filter': 'paid_admission_any' }, { hostname: h }).crBuildFilters(), /agent_call_evals\.paid_flag/, h + ' counts as a preview');
  assert.doesNotMatch(filterCtx({ 'cr-flag-filter': 'paid_admission_any' }, { hostname: 'deploy-preview.example.com' }).crBuildFilters(), /agent_call_evals/, 'only Netlify previews');
});

function lineCtx(location, applied, fetch) {
  const els = {};
  const el = id => (els[id] ??= { hidden: false, innerHTML: '', textContent: '' });
  const ctx = load({ location, paAvailable: true, crLoadSeq: 1, crApplied: applied, sbFetch: fetch, console: { warn() {} }, document: { getElementById: el } },
    ['async function callsPaidLine(', 'function paNoteHtml('], ['callsPaidLine', 'paNoteHtml'], [severityBlock(), queryBlock()]);
  return { ctx, els };
}

test('the counts line: two counts under the table filters, the mock wording, hidden for every other option', async () => {
  const urls = [];
  let { ctx, els } = lineCtx(LIVE, { table: '&created_at=gte.x&flags=cs.%5B%22paid_admission_ended%22%5D', paid: true },
    async u => { urls.push(u); return [{ n: u.includes('not_ended') ? 2 : 7 }]; });
  await ctx.callsPaidLine(1);
  assert.equal(urls.length, 2);
  assert.ok(urls[0].startsWith('canoe_calls?select=n:count()&created_at=gte.x&flags=cs.%5B%22paid_admission_ended%22%5D&flags=cs.%5B%22paid_admission_ended%22%5D'), urls[0]);
  assert.ok(urls[1].endsWith('&flags=cs.%5B%22paid_admission_not_ended%22%5D'));
  assert.equal(els['cr-pa-note'].hidden, false);
  assert.equal(text(els['cr-pa-note'].innerHTML), '9 calls where the caller said yes to the paid call question: 7 ended, 2 still transferred. Open a call to see the question, the answer and what the agent did next.');
  assert.match(els['cr-pa-note'].innerHTML, /^<b>9<\/b> calls where .*: <b>7<\/b> ended, <b>2<\/b> still transferred\./);
  assert.equal(text(ctx.paNoteHtml(1, 0)), '1 call where the caller said yes to the paid call question: 1 ended, 0 still transferred. Open a call to see the question, the answer and what the agent did next.');

  ({ ctx, els } = lineCtx(LIVE, { table: '&t', paid: false }, async () => { throw new Error('not called'); }));
  await ctx.callsPaidLine(1);
  assert.equal(els['cr-pa-note'].hidden, true);

  ({ ctx, els } = lineCtx(LIVE, { table: '&t', paid: true }, async () => { throw new Error('boom'); }));
  await ctx.callsPaidLine(1);
  assert.equal(els['cr-pa-note'].hidden, true, 'a failed count hides the line rather than showing a stale one');

  const stale = lineCtx(LIVE, { table: '&t', paid: true }, async () => { stale.ctx.crLoadSeq = 2; return [{ n: 1 }]; });
  await stale.ctx.callsPaidLine(1);
  assert.equal(stale.els['cr-pa-note'].textContent, 'Counting…', 'a superseded load never writes');
});

test('the counts line on a preview counts through the eval row with an empty inner embed', async () => {
  const urls = [];
  const { ctx, els } = lineCtx(PREVIEW, { table: '&created_at=gte.x&agent_call_evals.paid_flag=not.is.null', paid: true }, async u => { urls.push(u); return [{ n: 3 }]; });
  await ctx.callsPaidLine(1);
  assert.deepEqual(urls, [
    'canoe_calls?select=n:count(),agent_call_evals!inner()&created_at=gte.x&agent_call_evals.paid_flag=not.is.null&agent_call_evals.paid_flag=eq.ended',
    'canoe_calls?select=n:count(),agent_call_evals!inner()&created_at=gte.x&agent_call_evals.paid_flag=not.is.null&agent_call_evals.paid_flag=eq.not_ended',
  ]);
  assert.match(text(els['cr-pa-note'].innerHTML), /^6 calls where .*: 3 ended, 3 still transferred\./);
});

test('the list falls back to a query without the eval columns when 074 is not applied, once', async () => {
  const els = { 'cr-output': { innerHTML: '' } };
  const fetched = [];
  const ctx = load({
    location: LIVE, paAvailable: true, crRows: [], crOffset: 0, crTotal: null, crPageSize: 25, crHasMore: false, crLoadSeq: 0, crApplied: null,
    crDrpPickStart: '2026-12-01', crDrpPickEnd: '2026-12-07', crSortCol: 'created_at', crSortDir: -1,
    crBuildFilters: (withFlags = true) => '&scope=' + (withFlags ? 'table' : 'strip'),
    loadOutcomeWeights: async () => ({}), ensureVerticals: async () => {}, crRender() {}, callsLoadSummary() {},
    crListOnly: () => true, dashFilterBody: () => ({}), loadErrorHtml: () => 'ERR', alert() {}, console: { warn() {} },
    document: { getElementById: id => els[id] || { value: '' } },
    sbFetch: async url => { fetched.push(url); if (fetched.length === 1) throw new Error('column agent_call_evals.paid_quote does not exist (42703)'); return [{ id: 'r1' }]; },
  }, ['function crBuildQuery(', 'async function crLoad('], ['crLoad'], [queryBlock()]);
  await ctx.crLoad(false);
  assert.equal(fetched.length, 2);
  assert.match(fetched[0], /agent_call_evals\(paid_to_call/);
  assert.doesNotMatch(fetched[1], /agent_call_evals/);
  assert.equal(ctx.paAvailable, false);
  assert.deepEqual(plain(ctx.crRows), [{ id: 'r1' }]);
  assert.notEqual(els['cr-output'].innerHTML, 'ERR', 'no error shown (the stubbed render leaves the loading line)');
  assert.equal(ctx.crApplied.paid, false);
  // Any other error still shows the load error, and does not loop.
  fetched.length = 0;
  ctx.sbFetch = async url => { fetched.push(url); throw new Error('timeout (57014)'); };
  await ctx.crLoad(false);
  assert.equal(fetched.length, 1);
  assert.equal(els['cr-output'].innerHTML, 'ERR');
});

function boxCtx() {
  return load({ location: LIVE }, ['function esc(', 'function nullMark('], ['paBoxHtml', 'paTranscriptHtml'], [severityBlock(), paBlock()]);
}
const Q = 'Before I connect you, is anyone paying you or offering you a reward to make this call?';
const call = (over = {}) => ({ id: 'c1', ivr_name: 'ASCND AI Agent - Pest - Outgoing', connect_duration: 0, agent_call_evals: { paid_to_call: 'no', paid_taken_back: false, paid_quote: null, paid_question: Q, paid_flag: null }, ...over });
const rows = h => [...h.matchAll(/<dt>([^<]*)<\/dt><dd[^>]*>([\s\S]*?)<\/dd>/g)].map(m => [m[1], text(m[2])]);

test('the drawer box: the mock rows for yes (ended / still transferred), no, unclear, not asked', () => {
  const ctx = boxCtx();
  const yesEnded = ctx.paBoxHtml(call({ connect_duration: 0, agent_call_evals: { paid_to_call: 'yes', paid_taken_back: false, paid_quote: 'Yeah, they give me a gift card after.', paid_question: Q, paid_flag: 'ended' } }));
  assert.match(yesEnded, /^<div class="pa-box yes-ok">/);
  assert.deepEqual(rows(yesEnded), [
    ['Agent asked', Q], ['Caller answered', '"Yeah, they give me a gift card after."'], ['Read as', 'Yes'], ['Call transferred?', 'No'],
    ['Result', 'Flag: paid call admission, call ended. The caller said yes and the call was not transferred.'],
  ]);
  assert.match(yesEnded, /<dd class="pa-ans">Yes<\/dd>/);
  assert.match(yesEnded, /<dd><b>Flag: paid call admission, call ended\.<\/b> The caller said yes/);

  const yesSent = ctx.paBoxHtml(call({ connect_duration: 236, agent_call_evals: { paid_to_call: 'yes', paid_taken_back: true, paid_quote: 'Yes.', paid_question: Q, paid_flag: 'not_ended' } }));
  assert.match(yesSent, /^<div class="pa-box yes-bad">/);
  assert.deepEqual(rows(yesSent).slice(1), [
    ['Caller answered', '"Yes." (later taken back; the first clear reply counts)'], ['Read as', 'Yes'], ['Call transferred?', 'Yes'],
    ['Result', 'Flag: paid call admission, call not ended. The caller said yes and the call was still transferred.'],
  ]);

  const no = ctx.paBoxHtml(call({ connect_duration: 158 }));
  assert.match(no, /^<div class="pa-box">/);
  assert.deepEqual(rows(no), [['Agent asked', Q], ['Caller answered', '-'], ['Read as', 'No'], ['Call transferred?', 'Yes'], ['Result', 'No flag.']]);

  const unclear = ctx.paBoxHtml(call({ connect_duration: 201, agent_call_evals: { paid_to_call: 'unclear', paid_taken_back: false, paid_quote: 'Sorry, what? My AC is broken.', paid_question: Q, paid_flag: null } }));
  assert.deepEqual(rows(unclear).slice(1, 3), [['Caller answered', '"Sorry, what? My AC is broken."'], ['Read as', 'Unclear']]);
  assert.match(unclear, /No flag\./);

  const notAsked = ctx.paBoxHtml(call({ connect_duration: 71, agent_call_evals: { paid_to_call: 'not_asked', paid_taken_back: false, paid_quote: null, paid_question: null, paid_flag: null } }));
  assert.deepEqual(rows(notAsked), [['Agent asked', 'The question was not reached on this call.'], ['Caller answered', '-'], ['Read as', 'Not asked'], ['Call transferred?', 'Yes'], ['Result', 'No flag.']]);
  assert.ok(!html.includes('This agent does not ask the question'), 'decision 3: no per-agent line');

  const quoted = ctx.paBoxHtml(call({ agent_call_evals: { paid_to_call: 'yes', paid_quote: 'He said <b>"20 bucks"</b>', paid_question: null, paid_flag: 'ended' } }));
  assert.match(quoted, /"He said &lt;b&gt;&quot;20 bucks&quot;&lt;\/b&gt;"/, 'escaped');
  assert.deepEqual(rows(quoted)[0], ['Agent asked', 'The agent asked whether the caller was being paid to call.'], 'no stored question: a plain line');
});

test('the drawer box: every call gets one (not checked yet, no AI agent transcript), except an eval row without the columns', () => {
  const ctx = boxCtx();
  const pending = ctx.paBoxHtml(call({ agent_call_evals: null }));
  assert.deepEqual(rows(pending), [['Agent asked', 'Not checked yet. The nightly grading reads the question on every AI agent call with a transcript.']]);
  const canoe = ctx.paBoxHtml(call({ ivr_name: 'Plumbing Main IVR', agent_call_evals: null }));
  assert.deepEqual(rows(canoe), [['Agent asked', 'This call has no AI agent transcript, so it cannot be checked.']]);
  const old = ctx.paBoxHtml(call({ agent_call_evals: { paid_to_call: null, paid_taken_back: null, paid_quote: null, paid_question: null, paid_flag: null } }));
  assert.deepEqual(rows(old), [['Agent asked', 'Not checked yet. This call was graded before the question was added; the back-fill fills it in.']]);
  assert.equal(ctx.paBoxHtml(call({ agent_call_evals: { verdict: 'good' } })), '', 'another tab\'s embed: the section hides');
  assert.equal(ctx.paBoxHtml({ id: 'x' }), ctx.paBoxHtml({ id: 'x', ivr_name: null }), 'no ivr: treated as no AI agent transcript');
});

test('the AI agent transcript under the box marks the question and the reply; nothing when the question was not read', () => {
  const ctx = boxCtx();
  const tx = `bot:Thanks for calling. ${Q}\nhuman:Yeah, they give me a gift card after.\nbot:Thanks for letting me know. I'm not able to connect this call.`;
  const c = call({ agent_call_evals: { paid_to_call: 'yes', paid_taken_back: false, paid_quote: 'Yeah, they give me a gift card after.', paid_question: Q, paid_flag: 'ended' } });
  const out = ctx.paTranscriptHtml(c, tx);
  assert.match(out, /^<details class="pa-tx"><summary>AI agent transcript<\/summary><div class="drawer-transcript">/);
  assert.ok(out.includes(`<mark>${esc(Q)}</mark>`), 'question marked');
  assert.ok(out.includes('<mark>Yeah, they give me a gift card after.</mark>'), 'reply marked');
  assert.ok(out.includes('I&#39;m not able to connect'), 'the rest is escaped');
  assert.equal(ctx.paTranscriptHtml(c, ''), '');
  assert.equal(ctx.paTranscriptHtml(c, null), '');
  assert.equal(ctx.paTranscriptHtml(call({ agent_call_evals: { paid_to_call: 'not_asked', paid_question: null, paid_quote: null } }), tx), '');
  assert.equal(ctx.paTranscriptHtml(call({ agent_call_evals: null }), tx), '');
  const noMatch = ctx.paTranscriptHtml(call({ agent_call_evals: { paid_to_call: 'no', paid_question: 'Something else entirely', paid_quote: null } }), tx);
  assert.ok(!noMatch.includes('<mark>') && noMatch.includes('gift card'), 'no exact match: shown unmarked');
});

test('the drawer fetches both transcripts and keeps the Canoe one where it was; the Calls tab CSV keeps raw flag keys', () => {
  const drawer = lift('function openCallDrawer(');
  assert.match(drawer, /select=transcription,ascnd_transcript`\)/);
  assert.match(drawer, /txEl\.textContent = \(r && r\[0\] && r\[0\]\.transcription\) \|\| 'No transcript available\.'/);
  assert.match(drawer, /paBoxHtml\(call\)/);
  assert.match(html, /const sel='id,created_at,publisher_name,[^`]*ascnd_transcript,called_from'\+ae\.sel;/, 'the Review tab query is untouched');
  assert.ok(!html.includes("AE_COLS = 'verdict,decision,decision_verdict,dropoff_stage,drop_reason,understanding,script,agent_flags,summary,top_issue,eval,paid"), 'Review tab columns unchanged');
});
