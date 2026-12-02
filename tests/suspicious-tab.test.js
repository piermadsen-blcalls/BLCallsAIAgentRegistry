// The Suspicious tab (MK-195, MK-196, MK-199, MK-201): verdict chips and buttons per caller, the shared
// caller row (every call on record, states, the 30-day tail, the margin), the reason saved with a verdict
// and shown instead of today's sentence, Hide decided, the Transcript keywords search (AND, agent pick,
// highlighting), the Phone numbers search, the Blocked in Canoe tick, the Decided lists behind the
// Coached call / Unknown buttons, the Coached caller stats, and the CSV export built in the browser.
// The SQL side has its own tests (supabase/tests/069_* to 072_*). Run: node --test tests/
// Every number here is made up (555-010-xxxx).
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const html = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
// The tab's whole script section, run as is.
const SRC = html.slice(html.indexOf('// ── SUSPICIOUS TAB'), html.indexOf('// ── UTILITIES'));

const unhtml = s => s.replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
const text = s => unhtml(s.replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
const plain = x => JSON.parse(JSON.stringify(x));   // values made inside the vm context, compared here
const details = h => (h.match(/<details class="sus-row"/g) || []).length;
const tick = () => new Promise(r => setTimeout(r, 0));

function el(id, init = {}) {
  const classes = new Set(init.classes || []);
  return {
    id, innerHTML: '', textContent: '', value: init.value || '', style: { display: init.display ?? '' }, attrs: {}, dataset: {},
    classList: { contains: c => classes.has(c), toggle: (c, on) => { if (on === undefined) on = !classes.has(c); if (on) classes.add(c); else classes.delete(c); return on; } },
    setAttribute(k, v) { this.attrs[k] = v; },
    querySelector: () => null,
    insertAdjacentHTML(_, h) { this.innerHTML += h; },
  };
}
function page({ me = 'me@example.com', fetch } = {}) {
  const els = {
    'sus-days': el('sus-days', { value: '30' }),
    'sus-hidedec': el('sus-hidedec', { classes: ['active'] }), 'sus-cross': el('sus-cross', { classes: ['active'] }),
    'sus-pane-repeat': el('sus-pane-repeat'), 'sus-pane-keywords': el('sus-pane-keywords', { display: 'none' }),
    'sus-pane-phone': el('sus-pane-phone', { display: 'none' }), 'sus-pane-stats': el('sus-pane-stats', { display: 'none' }),
    'sus-ph-mode': el('sus-ph-mode', { value: 'ends' }), 'sus-ph-q': el('sus-ph-q'),
    'sus-view-queue': el('sus-view-queue'), 'sus-view-decided': el('sus-view-decided', { display: 'none' }),
    'sus-export': el('sus-export', { display: 'none' }),
  };
  const calls = [], alerts = [], warns = [];
  const ctx = {
    document: { getElementById: id => els[id] || (els[id] = el(id)), querySelectorAll: () => [], querySelector: () => null },
    esc: s => s == null ? '' : String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;'),
    jsStr: s => String(s).replace(/\\/g, '\\\\').replace(/'/g, "\\'"),
    nullMark: () => '<span class="null-mark">-</span>',
    labelOf: v => String(v ?? '').replace(/_/g, ' '),
    outcomeBadge: o => `<span class="outcome-badge">${o}</span>`,
    httpUrl: u => /^https?:\/\//i.test(String(u || '')) ? String(u) : '',
    pgQuote: v => '"' + String(v) + '"',
    loadErrorHtml: (thing, retry, err) => { if (err) warns.push(String(err && err.message || err)); return `<div class="load-error">Couldn't load ${thing}.</div>`; },
    getAuthUser: () => me,
    AGENTS: [{ ivrName: 'Pest IVR', name: 'Pest Pro' }, { ivrName: 'Roof IVR', name: 'Roof IVR' }],
    resolveIvrName: n => ({ 'Pest IVR old': 'Pest IVR' })[n] || n,
    alert: m => alerts.push(m),
    console: { warn: (...a) => warns.push(a.join(' ')) },
    sbFetch: async (p, o) => { calls.push([p, o && o.body ? JSON.parse(o.body) : null]); return fetch ? fetch(p, o) : []; },
    Promise, Date, JSON, Math, Set, Map, Number, parseInt, encodeURIComponent, String, Array, Object, RegExp,
  };
  vm.runInNewContext(SRC + `\nthis.api = { susVerdicts, susBlocks, susLiveWhy, susDecCounts, susCallLists, susVStateHtml, susChipsHtml, susVerdictHtml, susVote, susSetBlocked,
    susLoadRepeat, susRenderRepeat, susToggleHide, susStats, susLoadCalls, susMoney, currentSusSource, susFetchVerdicts, susLoadDecidedCounts,
    susRunSearch, susRenderKeywords, susRenderKwBar, susRemoveKw, susClearKw, susMark, susOpenCallRow, susKeywords,
    susRunPhone, susRenderPhone, susClearPhone, susPhoneModeChanged, susDigits,
    susCallerRow, susWhyBox, susSavedWhy, susEarliestReason, susVerdictRows,
    susLoadCoached, susRenderStats, susTally, susShowDecided, susLoadDecided, susRenderDecided, susDecidedSub,
    susCsv, susCsvCell, susCsvName, susStamp, suspiciousInit, susReload,
    kw: v => { susKw = v; }, getKw: () => susKw, searched: () => susSearched, phoneSearched: () => susPhoneSearched, view: () => susDecidedView,
    set: (k, v) => { if (k === "repeat") susRepeatRows = v; if (k === "coached") susCoachedCalls = v; if (k === "decided") susDecidedRows = v; if (k === "kw") susKwRows = v; if (k === "phone") susPhoneRows = v; } };`, ctx);
  return { ...ctx.api, els, calls, alerts, warns };
}
const rpc = (p, name) => p.calls.filter(c => c[0] === 'rpc/' + name);

// A caller record as suspicious_caller_stats / the list RPCs return it (every connected call on record).
const REASON_A = 'This number has made 4 connected calls on record across 4 different ZIPs (10001, 30301, 60601, 75201) in 4 states (GA, IL, NY, TX), 2 verticals (Pest, Roofing), 2 publishers (A, B). 3 of those calls were in the last 30 days. Over the last 30 days its calls brought in $106 from advertisers and cost $70 in publisher payouts: a margin of $36.';
const callerA = { caller: '5550100021', called_from: '+15550100021', calls: 4, calls_30d: 3, distinct_zips: 4, zips: ['10001', '30301', '60601', '75201'], distinct_states: 4, states: ['GA', 'IL', 'NY', 'TX'],
  verticals: ['Pest', 'Roofing'], publishers: ['A', 'B'], first_call: '2026-10-01T15:00:00Z', last_call: '2026-11-19T15:00:00Z', call_ids: ['c4', 'c3', 'c2', 'c1'],
  payin_30d: '105.50', payout_30d: '70', margin_30d: '35.50', reason: REASON_A, total: 450 };

test('chips: Needs verdict, You: <verdict>, Decided · n, 1/2 decided, All decided; a ticked caller carries the Blocked in Canoe marker', () => {
  const p = page();
  assert.equal(text(p.susVStateHtml(['5550100001'])), 'Needs verdict');
  p.susVerdicts['5550100001'] = [{ decided_by: 'me@example.com', verdict: 'coached' }];
  assert.equal(text(p.susVStateHtml(['5550100001'])), 'You: Agree');
  p.susVerdicts['5550100001'].push({ decided_by: 'luke@example.com', verdict: 'unknown' });
  assert.equal(text(p.susVStateHtml(['5550100001'])), 'You: Agree · 2');
  p.susVerdicts['5550100002'] = [{ decided_by: 'luke@example.com', verdict: 'not_coached' }];
  assert.equal(text(p.susVStateHtml(['5550100002'])), 'Decided · 1');
  assert.equal(text(p.susVStateHtml(['5550100002', '5550100003'])), '1/2 decided');
  assert.equal(text(p.susVStateHtml(['5550100001', '5550100002'])), 'All decided');
  assert.equal(text(p.susChipsHtml(['5550100001'])), 'You: Agree · 2', 'no tick: no marker');
  p.susBlocks['5550100001'] = { blocked_by: 'luke@example.com', blocked_at: '2026-11-20T10:00:00Z' };
  assert.match(p.susChipsHtml(['5550100001']), /sus-vstate done">You: Agree · 2<\/span><span class="sus-bchip yes" title="Ticked as blocked in Canoe by luke@example.com">✓ Blocked in Canoe<\/span>/);
  assert.equal(text(p.susChipsHtml(['5550100001', '5550100002'])), 'All decided', 'a many-caller row has no marker');
});

test('buttons: counts per verdict, yours pressed, the team listed, the Blocked in Canoe? box (unticked, then who and when); no number = no verdict', () => {
  const p = page();
  p.susVerdicts['5550100001'] = [{ decided_by: 'me@example.com', verdict: 'coached' }, { decided_by: 'luke@example.com', verdict: 'coached' }];
  const h = p.susVerdictHtml('5550100001', 'call-1');
  assert.match(h, /class="sus-vbtn active" aria-pressed="true" title="Your verdict. Click again to remove it."[^>]*>Agree<span class="ct">2<\/span>/);
  assert.match(text(h), /Disagree Unknown 2 verdicts on this caller Blocked in Canoe\?$/);
  assert.match(unhtml(h), /title="me@example.com: Agree, luke@example.com: Agree"/);
  assert.match(h, /<label class="sus-block" [^>]*><input type="checkbox" onchange="susSetBlocked\('5550100001',this.checked\)"> Blocked in Canoe\?<\/label>$/, 'starts unticked');
  p.susBlocks['5550100001'] = { blocked_by: 'luke@example.com', blocked_at: '2026-11-20T10:00:00Z' };
  const t = p.susVerdictHtml('5550100001', 'call-1');
  assert.match(t, /<label class="sus-block on" [^>]*><input type="checkbox" checked onchange=/);
  assert.match(text(t), /Blocked in Canoe\? ticked by luke@example.com · Nov 20/);
  assert.match(text(p.susVerdictHtml(null, 'call-2')), /cannot get a verdict/);
  assert.doesNotMatch(p.susVerdictHtml(null, 'call-2'), /sus-vbtn|sus-block/);
});

test('the why box: the live sentence until anyone decides, then the reason saved with the earliest verdict, labelled with who, what and when', () => {
  const p = page();
  p.susLiveWhy['5550100021'] = REASON_A;
  assert.equal(p.susWhyBox('5550100021'), `<div class="sus-why"><b>Why it's here:</b> ${REASON_A}</div>`);
  p.susVerdicts['5550100021'] = [
    { decided_by: 'me@example.com', verdict: 'unknown', decided_at: '2026-11-25T12:00:00Z', reason: 'Later reason.', reason_saved_at: '2026-11-25T12:00:00Z' },
    { decided_by: 'luke@example.com', verdict: 'coached', decided_at: '2026-11-20T12:00:00Z', reason: 'This number has made 2 connected calls on record. 2 of those calls were in the last 30 days. Over the last 30 days its calls brought in $50 from advertisers and cost $10 in publisher payouts: a margin of $40.', reason_saved_at: '2026-11-20T12:00:00Z' },
    { decided_by: 'old@example.com', verdict: 'not_coached', decided_at: '2026-11-01T12:00:00Z', reason: null, reason_saved_at: null },
  ];
  const h = p.susWhyBox('5550100021');
  assert.match(h, /^<div class="sus-why"><b>Why it was flagged<\/b> <span class="sus-saved">\(saved when luke@example.com decided Agree on Nov 20\)<\/span><b>:<\/b> This number has made 2 connected calls on record\./, 'the earliest verdict that has a reason, whatever the verdict');
  assert.doesNotMatch(h, /Later reason|4 connected calls/);
  assert.equal(p.susSavedWhy('5550100021').decided_by, 'luke@example.com');
  p.susVerdicts['5550100021'] = [];
  assert.match(p.susWhyBox('5550100021'), /Why it's here:<\/b> This number has made 4 connected calls/, 'every verdict removed: back to the live sentence');
  assert.equal(p.susSavedWhy('5550100099'), null);
  assert.equal(p.susWhyBox('5550100099'), `<div class="sus-why"><b>Why it's here:</b> </div>`, 'no row rendered for it yet: an empty live box, never an error');
});

test('voting saves per caller through the RPC with the open sub-tab or the Decided list as its source, keeps the reason the RPC saved, repaints; your verdict again removes it; the counts and stats reload; a failure changes nothing', async () => {
  let fail = false;
  const saved = { caller: '5550100001', decided_by: 'me@example.com', verdict: 'coached', decided_at: '2026-12-01T10:00:00Z', reason: 'Saved at vote time.', reason_saved_at: '2026-12-01T10:00:00Z' };
  const p = page({ fetch: p => { if (fail) throw new Error('Supabase 401'); if (p === 'rpc/coached_verdict_set') return saved; return p.startsWith('coached_verdicts?verdict') ? [{ caller: '5550100001', verdict: 'coached' }] : null; } });
  assert.equal(p.currentSusSource(), 'repeat');
  p.els['sus-pane-phone'].style.display = '';
  p.els['sus-pane-repeat'].style.display = 'none';
  assert.equal(p.currentSusSource(), 'phone');
  p.els['sus-pane-phone'].style.display = 'none'; p.els['sus-pane-keywords'].style.display = '';
  assert.equal(p.currentSusSource(), 'keywords');
  await p.susVote('5550100001', 'coached', 'call-1');
  assert.deepEqual(p.calls[0], ['rpc/coached_verdict_set', { p_caller: '5550100001', p_verdict: 'coached', p_source: 'keywords', p_call_id: 'call-1' }]);
  assert.deepEqual(plain(p.susVerdicts['5550100001']), [saved], 'the row the RPC returned, reason included');
  assert.match(p.susWhyBox('5550100001'), /saved when me@example.com decided Agree on Dec 1\)<\/span><b>:<\/b> Saved at vote time\./);
  await tick();
  assert.ok(p.calls.some(c => c[0].startsWith('coached_verdicts?verdict=in.(coached,unknown)')), 'the Decided counts reload');
  assert.ok(rpc(p, 'suspicious_coached_calls').length, 'the coached calls (stats, export) reload');
  assert.equal(p.els['sus-dec-ct-coached'].textContent, '1');
  p.susShowDecided('coached');
  assert.equal(p.currentSusSource(), 'decided');
  await p.susVote('5550100001', 'unknown', 'call-1');
  assert.equal(rpc(p, 'coached_verdict_set').at(-1)[1].p_source, 'decided');
  assert.deepEqual(plain(p.susVerdicts['5550100001'].map(r => r.verdict)), ['unknown'], 'one verdict per person: changed, not added (the verdict is the one clicked; the reason is the RPC\'s)');
  assert.equal(p.susVerdicts['5550100001'][0].reason, 'Saved at vote time.');
  await p.susVote('5550100001', 'unknown', 'call-1');   // your own verdict again removes it
  assert.deepEqual(rpc(p, 'coached_verdict_clear').at(-1), ['rpc/coached_verdict_clear', { p_caller: '5550100001' }]);
  assert.deepEqual(plain(p.susVerdicts['5550100001']), []);
  fail = true;
  await p.susVote('5550100001', 'coached', 'call-1');
  assert.deepEqual(plain(p.susVerdicts['5550100001']), [], 'unchanged after a failed save');
  assert.equal(p.alerts.length, 1);
  const out = page({ me: null });
  await out.susVote('5550100001', 'coached', 'call-1');
  assert.equal(out.calls.length, 0, 'signed out: nothing sent');
  const old = page({ fetch: () => null });   // an RPC that returns nothing (pre-072): the verdict still lands, without a reason
  await old.susVote('5550100001', 'coached', 'call-1');
  assert.equal(old.susVerdicts['5550100001'][0].reason, null);
  assert.match(old.susWhyBox('5550100001'), /Why it's here:/);
});

test('Blocked in Canoe: tick and untick through the RPCs, recorded as you, now; a failure leaves it as it was; signed out: nothing sent', async () => {
  let fail = false;
  const p = page({ fetch: () => { if (fail) throw new Error('Supabase 401'); return null; } });
  await p.susSetBlocked('5550100001', true);
  assert.deepEqual(p.calls.at(-1), ['rpc/canoe_block_set', { p_caller: '5550100001' }]);
  assert.equal(p.susBlocks['5550100001'].blocked_by, 'me@example.com');
  assert.ok(Date.now() - new Date(p.susBlocks['5550100001'].blocked_at) < 5000);
  await p.susSetBlocked('5550100001', false);
  assert.deepEqual(p.calls.at(-1), ['rpc/canoe_block_clear', { p_caller: '5550100001' }]);
  assert.equal(p.susBlocks['5550100001'], null);
  fail = true;
  await p.susSetBlocked('5550100001', true);
  assert.equal(p.susBlocks['5550100001'], null, 'unchanged after a failed save');
  assert.equal(p.alerts.length, 1);
  const out = page({ me: null });
  await out.susSetBlocked('5550100001', true);
  assert.equal(out.calls.length, 0);
  assert.equal(out.alerts.length, 1);
});

test('verdicts (with their saved reasons) and ticks load together, 100 callers a request', async () => {
  const p = page({ fetch: path => path.startsWith('canoe_blocks') ? [{ caller: '5550100002', blocked_by: 'luke@example.com', blocked_at: '2026-11-20T10:00:00Z' }] : [{ caller: '5550100001', decided_by: 'luke@example.com', verdict: 'coached', decided_at: '2026-11-20T10:00:00Z', reason: 'R.', reason_saved_at: '2026-11-20T10:00:00Z' }] });
  await p.susFetchVerdicts(['5550100001', '5550100002', '5550100001', null]);
  assert.deepEqual(p.calls.map(c => c[0]), ['coached_verdicts?caller=in.(5550100001,5550100002)&select=caller,decided_by,verdict,decided_at,reason,reason_saved_at', 'canoe_blocks?caller=in.(5550100001,5550100002)&select=caller,blocked_by,blocked_at']);
  assert.equal(p.susVerdicts['5550100001'].length, 1); assert.deepEqual(plain(p.susVerdicts['5550100002']), []);
  assert.equal(p.susSavedWhy('5550100001').reason, 'R.');
  assert.equal(p.susBlocks['5550100001'], null); assert.equal(p.susBlocks['5550100002'].blocked_by, 'luke@example.com');
  await p.susFetchVerdicts(['5550100001']);
  assert.equal(p.calls.length, 2, 'fetched once');
});

test('money: whole dollars with a sign', () => {
  const p = page();
  assert.equal(p.susMoney(1234.56), '$1,235');
  assert.equal(p.susMoney(-12.4), '-$12');
  assert.equal(p.susMoney('45'), '$45');
  assert.equal(p.susMoney(null), '$0');
});

test('the caller row: every call on record, states, the 30-day tail only when some calls are older, the badge, the margin, the live why, one Decide on the newest call', () => {
  const p = page();
  const h = p.susCallerRow(callerA);
  const summary = h.slice(0, h.indexOf('</summary>'));
  assert.match(summary, /<span class="sus-sev sus-sev-hot">4 ZIPs<\/span>/);
  assert.match(text(summary), /\+15550100021 Pest, Roofing 4 calls across 4 ZIPs \(4 states\), 2 verticals and 2 publishers · 3 of those calls in the last 30 days last Nov 19/);
  assert.match(summary, /<span class="sus-margin" title="Last 30 days, every call from this number: \$106 from advertisers minus \$70 to publishers">\$36 margin \/ 30d<\/span>/);
  assert.match(summary, /data-suskeys="5550100021"/);
  assert.match(h, new RegExp(`<span data-suswhy="5550100021"><div class="sus-why"><b>Why it's here:</b> ${REASON_A.replace(/[$().]/g, '\\$&')}</div></span>`), 'the live sentence from the RPC');
  assert.equal(p.susLiveWhy['5550100021'], REASON_A);
  assert.match(h, /data-susv="5550100021" data-suscall="c4"/, 'the newest call is the one a verdict cites');
  assert.equal((h.match(/data-susv=/g) || []).length, 1);
  assert.match(h, /data-suscalls="\d+"/);
  assert.deepEqual(plain(p.susCallLists.at(-1)), { ids: ['c4', 'c3', 'c2', 'c1'], total: 4, shown: 0 });
  const fresh = p.susCallerRow({ ...callerA, caller: '5550100022', called_from: '+15550100022', calls: 2, calls_30d: 2, distinct_zips: 1, zips: ['30301'], distinct_states: 1, states: ['GA'], verticals: ['Pest'], publishers: ['A'], margin_30d: '-5', payin_30d: '0', payout_30d: '5', call_ids: ['d2', 'd1'] });
  assert.match(fresh, /sus-sev-warm">repeat</);
  assert.match(text(fresh.slice(0, fresh.indexOf('</summary>'))), /2 calls across 1 ZIP \(1 state\), 1 vertical and 1 publisher last Nov 19/, 'no tail when every call is recent');
  assert.match(fresh, /<span class="sus-margin neg" title="[^"]*">-\$5 margin \/ 30d<\/span>/);
  const one = p.susCallerRow({ ...callerA, caller: '5550100023', calls: 1, calls_30d: 1, distinct_zips: 1, zips: ['30301'], distinct_states: 1, states: ['GA'], verticals: ['Pest'], publishers: ['A'], call_ids: ['e1'] });
  assert.match(one, /sus-sev-warm">1 call</);
  assert.match(text(one), /1 call across 1 ZIP \(1 state\), 1 vertical and 1 publisher/);
  const none = p.susCallerRow({ caller: '5550100024', calls: 0, calls_30d: 0, distinct_zips: 0, zips: [], distinct_states: 0, states: [], verticals: [], publishers: [], call_ids: [], last_call: null, margin_30d: 0, reason: 'Zero.' });
  assert.match(text(none), /5550100024 0 calls across 0 ZIPs \(0 states\), 0 verticals and 0 publishers no connected calls \$0 margin/, 'a caller with nothing connected still renders');
  const dressed = p.susCallerRow(callerA, { sev: '<span class="sus-sev sus-sev-hot">coached</span>', extra: ' · luke: Agree', right: '<i>R</i>' });
  assert.match(dressed, /sus-sev-hot">coached<\/span>/); assert.match(text(dressed), /in the last 30 days · luke: Agree/); assert.match(dressed, /<\/span><i>R<\/i><\/div>/);
  assert.doesNotMatch(dressed, /data-suskeys/, 'the Decided lists put their tick chip where the verdict chip goes');
});

test('repeat callers: the RPC order is kept (most ZIPs, most calls, highest margin, most recent), capped lists say so, awaiting a verdict counts repeat callers only; calls load 25 at a time with a button for more', async () => {
  const loser = { ...callerA, caller: '5550100022', called_from: '+15550100022', calls: 2, calls_30d: 2, distinct_zips: 1, zips: ['30301'], payin_30d: '0', payout_30d: '5', margin_30d: '-5',
    call_ids: Array.from({ length: 50 }, (_, i) => 'l' + i), calls: 80, reason: 'Loser.' };
  const p = page({ fetch: path => {
    if (path.startsWith('rpc/suspicious_repeat_callers')) return [loser, callerA];   // the RPC's order, on purpose "wrong" by ZIPs: the page must not re-sort
    if (path.startsWith('coached_verdicts') || path.startsWith('canoe_blocks')) return [];
    if (path.startsWith('canoe_calls?id=in.')) return decodeURIComponent(path).match(/"[^"]+"/g).map(q => ({ id: q.slice(1, -1), called_from: '+15550100021', created_at: '2026-11-19T15:00:00Z', result: 'connected' }));
    return [];
  } });
  await p.susLoadRepeat();
  const h = p.els['sus-repeat'].innerHTML;
  assert.match(text(h), /Showing the 2 strongest of 450 numbers \(most ZIPs first, then most calls, then the highest margin\)/);
  assert.ok(h.indexOf('+15550100022') < h.indexOf('+15550100021'), 'the RPC order is kept');
  assert.equal((h.match(/data-susv="5550100021"/g) || []).length, 1, 'one Decide for the caller');
  assert.match(text(h), /4 calls across 4 ZIPs \(4 states\), 2 verticals and 2 publishers · 3 of those calls in the last 30 days/);
  assert.match(text(h), /Why it's here: This number has made 4 connected calls on record/);
  assert.equal(p.els['sus-stat-repeat'].innerHTML, '450');
  assert.equal(p.els['sus-stat-await'].innerHTML, '2');
  assert.equal(rpc(p, 'suspicious_repeat_callers')[0][1].cross_only, true);
  p.susVerdicts['5550100021'] = [{ decided_by: 'luke@example.com', verdict: 'not_coached', decided_at: '2026-11-20T10:00:00Z', reason: 'Saved.', reason_saved_at: '2026-11-20T10:00:00Z' }]; p.susRenderRepeat();
  assert.equal(details(p.els['sus-repeat'].innerHTML), 1, 'decided caller hidden'); assert.equal(p.els['sus-stat-await'].innerHTML, '1');
  assert.match(text(p.els['sus-repeat'].innerHTML), /1 decided row is hidden/);
  p.susToggleHide(p.els['sus-hidedec']);
  assert.equal(details(p.els['sus-repeat'].innerHTML), 2, 'toggle restores it');
  assert.match(text(p.els['sus-repeat'].innerHTML), /Why it was flagged \(saved when luke@example.com decided Disagree on Nov 20\) : Saved\./, 'a decided caller shows its saved reason');

  // the first group's calls (the 80-call loser): 25 of the newest 50, then 25 more, then the note that 30 older ones are not on the page
  const n = parseInt(p.els['sus-repeat'].innerHTML.match(/data-suscalls="(\d+)"/)[1], 10);
  const box2 = { dataset: {}, innerHTML: '', insertAdjacentHTML(_, h) { box2.innerHTML += h; },
    querySelector: sel => sel === '[data-susmore]' && /data-susmore/.test(box2.innerHTML) ? { remove: () => { box2.innerHTML = box2.innerHTML.replace(/<div class="[^"]*" data-susmore>.*$/, ''); } } : null };
  await p.susLoadCalls(box2, n);
  assert.equal(details(box2.innerHTML), 25);
  assert.doesNotMatch(box2.innerHTML, /data-susv=/, 'no per-call Decide inside a caller');
  assert.match(box2.innerHTML, /<button[^>]*onclick="susMoreCalls\(this,\d+\)">Show the next 25 of 25 more calls<\/button>/);
  assert.match(text(box2.innerHTML), /call 25 of 80/);
  box2.dataset.done = '';
  await p.susLoadCalls(box2, n);
  assert.equal(details(box2.innerHTML), 50);
  assert.match(text(box2.innerHTML), /The newest 50 of 80 calls\./);
  assert.doesNotMatch(box2.innerHTML, /susMoreCalls/);
  assert.match(p.calls.at(-1)[0], /canoe_calls\?id=in\.\(%22l25%22,/, 'ids quoted');
});

test('transcript keywords: trimmed, lower case, no blanks or repeats; AND through the RPC with the agent; highlighted in the snippet and the transcript; Hide decided; the agent pick re-runs a search', async () => {
  const row = (id, caller, extra) => ({ id, caller, called_from: '+1' + caller, created_at: '2026-11-25T10:00:00Z', ivr_name: 'Pest IVR old', agent_key: 'Pest IVR', vertical_name: 'Pest', publisher_name: 'A',
    zip: '30301', duration: 250, our_outcome: 'appointment', our_summary: 'Spiders.', snippet: 'Caller: I have SPIDERS in the house, and cockroaches in the kitchen.', total: 2, ...extra });
  const rows = [row('k1', '5550100031'), row('k2', '5550100032', { snippet: '…spiders (small) and cockroaches…' })];
  const p = page({ fetch: path => path.startsWith('rpc/suspicious_transcript_search') ? rows : path.startsWith('canoe_calls?id=eq.') ? [{ transcription: 'A: hi\nC: Spiders & cockroaches. <b>Spider</b>', our_summary: 'S.' }] : [] });
  p.suspiciousInit();
  assert.equal(p.els['sus-kw-agent'].innerHTML, '<option value="">All agents</option><option value="Pest IVR">Pest Pro</option><option value="Roof IVR">Roof IVR</option>', 'the agents, by display name');
  assert.match(p.els['sus-kw-inputs'].innerHTML, /^<span class="sus-kw"><input type="text" class="settings-input" placeholder="e.g. spiders" aria-label="Keyword 1" value="" oninput="susKw\[0\]=this.value"><\/span>$/, 'one box, no AND, no remove');
  assert.match(text(p.els['sus-keywords'].innerHTML), /Type a keyword and press Search/);
  p.kw(['', '  ']); await p.susRunSearch();
  assert.equal(rpc(p, 'suspicious_transcript_search').length, 0, 'blank keywords: no request');
  assert.match(text(p.els['sus-keywords'].innerHTML), /Type at least one keyword, then press Search/);
  p.kw([' Spiders ', '', 'cockroaches', 'SPIDERS']); p.susRenderKwBar();
  assert.deepEqual(plain(p.susKeywords()), ['spiders', 'cockroaches']);
  assert.equal((p.els['sus-kw-inputs'].innerHTML.match(/class="sus-and">AND</g) || []).length, 3);
  assert.equal((p.els['sus-kw-inputs'].innerHTML.match(/susRemoveKw\(\d\)/g) || []).length, 3, 'every box but the first can go');
  await p.susRunSearch();
  const req = rpc(p, 'suspicious_transcript_search').at(-1)[1];
  assert.deepEqual(req.keywords, ['spiders', 'cockroaches']); assert.equal(req.agent_key, null);
  assert.match(req.from_ts, /^\d{4}-\d{2}-\d{2}T/);
  let h = p.els['sus-keywords'].innerHTML;
  assert.equal(details(h), 2);
  assert.equal(p.els['sus-ct-keywords'].textContent, '(2)');
  assert.match(text(h), /2 connected calls mention "spiders" and "cockroaches" in the last 30 days\./);
  assert.match(h, /<div class="sus-line2">Caller: I have <mark>SPIDERS<\/mark> in the house, and <mark>cockroaches<\/mark> in the kitchen\.<\/div>/, 'the snippet, marked');
  assert.match(h, /<mark>spiders<\/mark> \(small\) and <mark>cockroaches<\/mark>/);
  assert.match(h, /data-suskw="\[&quot;spiders&quot;,&quot;cockroaches&quot;\]"/, 'the row remembers what to highlight');
  assert.match(text(h), /Pest Pro · Pest · A · ZIP 30301/);
  assert.match(text(h), /The transcript mentions "spiders" and "cockroaches" ?\. The words are highlighted in step 2\./);
  assert.equal((h.match(/data-susv="5550100031"/g) || []).length, 1, 'each result has its own Decide');
  // the transcript, once a row opens: escaped first, then marked in one pass (no mark inside a mark)
  const tx = { dataset: {}, innerHTML: '' };
  await p.susOpenCallRow({ dataset: { suskw: '["spiders","cockroaches","b"]' }, querySelector: () => tx }, 'k1');
  assert.equal(tx.innerHTML, '<b>AI summary: S.</b>A: hi\nC: <mark>Spiders</mark> &amp; <mark>cockroaches</mark>. &lt;<mark>b</mark>&gt;Spider&lt;/<mark>b</mark>&gt;', '"spiders" does not match "Spider"; tags stay escaped');
  assert.equal(p.susMark('a.b (c) a.b', ['a.b', '(c']), '<mark>a.b</mark> <mark>(c</mark>) <mark>a.b</mark>', 'regex characters in a keyword are literal');
  // Hide decided applies
  p.susVerdicts['5550100031'] = [{ decided_by: 'luke@example.com', verdict: 'coached' }]; p.susRenderKeywords();
  assert.equal(details(p.els['sus-keywords'].innerHTML), 1); assert.match(text(p.els['sus-keywords'].innerHTML), /1 decided row is hidden/);
  assert.equal(p.els['sus-ct-keywords'].textContent, '(2)', 'the count is before Hide decided');
  // the agent pick re-runs the search with the agent; a capped list says so
  rows[0].total = rows[1].total = 900;
  p.els['sus-kw-agent'].value = 'Pest IVR';
  await p.susRunSearch();
  assert.equal(rpc(p, 'suspicious_transcript_search').at(-1)[1].agent_key, 'Pest IVR');
  assert.match(text(p.els['sus-keywords'].innerHTML), /900 connected calls mention "spiders" and "cockroaches" for Pest Pro in the last 30 days\. Showing the newest 2\./);
  // removing a box re-runs; Clear empties everything
  const before = rpc(p, 'suspicious_transcript_search').length;
  p.susRemoveKw(2);
  await tick();
  assert.deepEqual(plain(p.getKw()), [' Spiders ', '', 'SPIDERS']); assert.equal(rpc(p, 'suspicious_transcript_search').length, before + 1);
  p.susClearKw();
  assert.deepEqual(plain(p.getKw()), ['']); assert.equal(p.searched(), false); assert.equal(p.els['sus-kw-agent'].value, '');
  assert.match(text(p.els['sus-keywords'].innerHTML), /Type a keyword and press Search/);
  assert.equal(p.els['sus-ct-keywords'].textContent, '');
});

test('phone numbers: digits only, at least 3, the mode and digits go in the RPC body, caller rows in the RPC order, the first-300 note, Hide decided, a mode change re-runs, Clear, and an error that never shows the digits', async () => {
  let fail = false;
  const rows = [{ ...callerA, caller: '5550130000', called_from: '+15550130000', total: 2 }, { ...callerA, caller: '5550170000', called_from: '+15550170000', calls: 1, calls_30d: 1, distinct_zips: 1, zips: ['37201'], distinct_states: 1, states: ['TN'], verticals: ['Pest'], publishers: ['A'], call_ids: ['e1'], reason: 'One call.', total: 2 }];
  const p = page({ fetch: path => { if (fail) throw new Error('Supabase 500: 0000'); return path.startsWith('rpc/suspicious_phone_search') ? rows : []; } });
  p.suspiciousInit();
  assert.match(text(p.els['sus-phone'].innerHTML), /Type the digits to look for and press Search\./);
  assert.equal(p.susDigits(' (555) 013-00+00 '), '5550130000');
  p.els['sus-ph-q'].value = '00'; await p.susRunPhone();
  assert.equal(rpc(p, 'suspicious_phone_search').length, 0, 'under 3 digits: no request');
  assert.match(text(p.els['sus-phone'].innerHTML), /Type at least 3 digits, then press Search\./);
  assert.equal(p.phoneSearched(), true);
  p.els['sus-ph-q'].value = ' 0-0(00) '; await p.susRunPhone();
  assert.deepEqual(rpc(p, 'suspicious_phone_search').at(-1)[1], { p_mode: 'ends', p_digits: '0000' }, 'cleaned digits, in the body');
  let h = p.els['sus-phone'].innerHTML;
  assert.equal(details(h), 2);
  assert.equal(p.els['sus-ct-phone'].textContent, '(2)');
  assert.match(text(h), /^2 numbers end with 0000 ?, across every connected call on record\./);
  assert.ok(h.indexOf('+15550130000') < h.indexOf('+15550170000'), 'the RPC order is kept');
  assert.match(h, /sus-sev-warm">1 call</, 'a one-call number');
  assert.match(text(h), /Why it's here: One call\./);
  assert.match(h, /data-susv="5550170000" data-suscall="e1"/, 'each number gets its own Decide');
  assert.doesNotMatch(text(h), /Showing the first/);
  rows[0].total = rows[1].total = 900;
  p.els['sus-ph-mode'].value = 'contains'; p.susPhoneModeChanged();
  await tick();
  assert.deepEqual(rpc(p, 'suspicious_phone_search').at(-1)[1], { p_mode: 'contains', p_digits: '0000' }, 'a mode change re-runs the search');
  assert.match(text(p.els['sus-phone'].innerHTML), /900 numbers contain 0000 ?, across every connected call on record\. Showing the first 2 \(most ZIPs, then most calls, then the highest margin\)\. Add digits to narrow it\./);
  p.susVerdicts['5550130000'] = [{ decided_by: 'luke@example.com', verdict: 'coached' }]; p.susRenderPhone();
  assert.equal(details(p.els['sus-phone'].innerHTML), 1); assert.match(text(p.els['sus-phone'].innerHTML), /1 decided row is hidden/);
  assert.equal(p.els['sus-ct-phone'].textContent, '(900)');
  p.susToggleHide(p.els['sus-hidedec']);
  assert.equal(details(p.els['sus-phone'].innerHTML), 2, 'Hide decided applies to this list too');
  fail = true;
  await p.susRunPhone();
  assert.equal(p.els['sus-phone'].innerHTML, "<div class=\"load-error\">Couldn't load the phone number search.</div>");
  assert.ok(!p.warns.some(w => w.includes('0000')), 'the digits never reach the console or the error');
  assert.equal(p.els['sus-ct-phone'].textContent, '');
  p.susClearPhone();
  assert.equal(p.els['sus-ph-q'].value, ''); assert.equal(p.els['sus-ph-mode'].value, 'ends'); assert.equal(p.phoneSearched(), false);
  assert.match(text(p.els['sus-phone'].innerHTML), /Type the digits to look for and press Search\./);
  const none = page({ fetch: () => [] });
  none.els['sus-ph-q'].value = '999'; await none.susRunPhone();
  assert.match(text(none.els['sus-phone'].innerHTML), /0 numbers end with 999 ?, across every connected call on record\. No numbers match\./);
});

const coachedCalls = [
  { caller: '5550100041', id: 'a1', created_at: '2026-11-25T10:00:00Z', called_from: '+15550100041', ivr_name: 'Pest IVR old', agent_key: 'Pest IVR', vertical_name: 'Pest', publisher_name: 'A', advertiser_name: 'Adv 1', zip: '30301', duration: 250, result: 'connected', our_outcome: 'appointment', our_summary: 'Spiders, "big" ones.' },
  { caller: '5550100041', id: 'a2', created_at: '2026-11-24T10:00:00Z', called_from: '+15550100041', ivr_name: 'Roof IVR', agent_key: 'Roof IVR', vertical_name: 'Roofing', publisher_name: 'B', advertiser_name: 'Adv 2', zip: '60601', duration: 240, result: 'connected', our_outcome: 'quoted', our_summary: '=leak' },
  { caller: '5550100041', id: 'a3', created_at: '2026-11-24T11:00:00Z', called_from: '+15550100041', ivr_name: 'Pest IVR', agent_key: 'Pest IVR', vertical_name: 'Pest', publisher_name: 'A', advertiser_name: 'Adv 1', zip: '30301', duration: 0, result: 'abandoned', our_outcome: null, our_summary: null },
  { caller: '5550100042', id: 'b1', created_at: '2026-11-20T10:00:00Z', called_from: '+15550100042', ivr_name: 'Pest IVR', agent_key: 'Pest IVR', vertical_name: 'Pest', publisher_name: 'B', advertiser_name: 'Adv 1', zip: '77001', duration: 900, result: 'connected', our_outcome: 'appointment', our_summary: 'Termites.' },
  { caller: '5550100043', id: 'c1', created_at: '2026-09-01T10:00:00Z', called_from: '+15550100043', ivr_name: null, agent_key: null, vertical_name: null, publisher_name: 'C', advertiser_name: null, zip: null, duration: 100, result: 'connected', our_outcome: null, our_summary: null },
];

test('coached caller stats: connected calls in the window by vertical and by publisher, distinct callers then calls, most callers first; empty state', async () => {
  const p = page({ fetch: path => path.startsWith('rpc/suspicious_coached_calls') ? coachedCalls : [] });
  const now = Date.now;
  Date.now = () => new Date('2026-11-28T12:00:00Z').getTime();
  try {
    await p.susLoadCoached();
    const h = p.els['sus-stats'].innerHTML;
    assert.match(text(h), /3 coached callers so far; 2 of them made 3 connected calls in the last 30 days\./, 'the abandoned call and the September caller are out');
    assert.match(h, /<h4>By vertical<\/h4><div class="sus-statrow"><span class="sus-statname" title="Pest">Pest<\/span><span class="sus-bar"><i style="width:100%"><\/i><\/span><span class="sus-statnum"><b>2<\/b> callers · 2 calls<\/span><\/div><div class="sus-statrow"><span class="sus-statname" title="Roofing">Roofing<\/span><span class="sus-bar"><i style="width:50%"><\/i><\/span><span class="sus-statnum"><b>1<\/b> caller · 1 call<\/span><\/div><\/div>/);
    assert.match(h, /<h4>By publisher<\/h4><div class="sus-statrow"><span class="sus-statname" title="B">B<\/span>.*<b>2<\/b> callers · 2 calls<\/span><\/div><div class="sus-statrow"><span class="sus-statname" title="A">A<\/span>.*<b>1<\/b> caller · 1 call/s, 'most callers first: B (two callers) before A (one)');
    p.els['sus-days'].value = '7'; p.susRenderStats();
    assert.match(text(p.els['sus-stats'].innerHTML), /3 coached callers so far; 1 of them made 2 connected calls in the last 7 days\./);
    assert.deepEqual(plain(p.susTally([{ caller: 'x', vertical_name: null }, { caller: 'y', vertical_name: 'V' }, { caller: 'y', vertical_name: 'V' }], c => c.vertical_name)),
      [{ name: 'V', callers: 1, calls: 2 }, { name: '(none)', callers: 1, calls: 1 }]);
  } finally { Date.now = now; }
  const empty = page({ fetch: () => [] });
  await empty.susLoadCoached();
  assert.match(text(empty.els['sus-stats'].innerHTML), /No callers are marked Agree \(coached caller\) yet\./);
});

const REASON_41 = 'This number has made 2 connected calls on record across 2 different ZIPs (30301, 60601) in 2 states (GA, IL), 2 verticals (Pest, Roofing), 2 publishers (A, B). 2 of those calls were in the last 30 days. Over the last 30 days its calls brought in $90 from advertisers and cost $55 in publisher payouts: a margin of $35.';
const SAVED_41 = 'This number has made 1 connected call on record. 1 of those calls was in the last 30 days. Over the last 30 days its calls brought in $50 from advertisers and cost $30 in publisher payouts: a margin of $20.';
const decidedCoached = [
  { caller: '5550100041', called_from: '+15550100041', calls: 2, calls_30d: 2, distinct_zips: 2, zips: ['30301', '60601'], distinct_states: 2, states: ['GA', 'IL'], verticals: ['Pest', 'Roofing'], publishers: ['A', 'B'],
    first_call: '2026-11-24T10:00:00Z', last_call: '2026-11-25T10:00:00Z', call_ids: ['a1', 'a2'], payin_30d: '90', payout_30d: '55', margin_30d: '35', reason: REASON_41,
    verdicts: [{ by: 'luke@example.com', verdict: 'coached', at: '2026-11-24T12:00:00Z', reason: SAVED_41, reason_saved_at: '2026-11-24T12:00:00Z' }, { by: 'me@example.com', verdict: 'not_coached', at: '2026-11-25T13:30:00Z', reason: REASON_41, reason_saved_at: '2026-11-25T13:30:00Z' }],
    blocked_by: 'luke@example.com', blocked_at: '2026-11-25T14:00:00Z', total: 3 },
  { caller: '5550100042', called_from: '+15550100042', calls: 1, calls_30d: 1, distinct_zips: 1, zips: ['77001'], distinct_states: 1, states: ['TX'], verticals: ['Pest'], publishers: ['B'],
    first_call: '2026-11-20T10:00:00Z', last_call: '2026-11-20T10:00:00Z', call_ids: ['b1'], payin_30d: '20', payout_30d: '10', margin_30d: '10', reason: 'Live 42.',
    verdicts: [{ by: 'luke@example.com', verdict: 'coached', at: '2026-11-21T12:00:00Z', reason: 'Saved 42.', reason_saved_at: '2026-11-21T12:00:00Z' }], blocked_by: null, blocked_at: null, total: 3 },
  { caller: '5550100043', called_from: '+15550100043', calls: 1, calls_30d: 0, distinct_zips: 0, zips: [], distinct_states: 0, states: [], verticals: [], publishers: ['C'],
    first_call: '2026-09-01T10:00:00Z', last_call: '2026-09-01T10:00:00Z', call_ids: ['c1'], payin_30d: '0', payout_30d: '0', margin_30d: '0', reason: 'Live 43.',
    verdicts: [{ by: 'luke@example.com', verdict: 'coached', at: '2026-11-21T12:00:00Z', reason: null, reason_saved_at: null }], blocked_by: null, blocked_at: null, total: 3 },
];

test('Decided lists: the button opens the list in place of the queue, the shared caller row in the RPC order with the verdicts, the Canoe tick and the saved reason; the export only on Coached call; the button again or Back returns', async () => {
  const p = page({ fetch: path => path.startsWith('rpc/suspicious_decided_callers') ? plain(decidedCoached) : [] });
  p.susShowDecided('coached');
  assert.equal(p.view(), 'coached');
  assert.equal(p.els['sus-view-queue'].style.display, 'none'); assert.equal(p.els['sus-view-decided'].style.display, '');
  assert.equal(p.els['sus-dec-coached'].attrs['aria-pressed'], 'true'); assert.ok(p.els['sus-dec-coached'].classList.contains('active'));
  await tick();
  assert.deepEqual(rpc(p, 'suspicious_decided_callers')[0][1], { p_verdict: 'coached' });
  assert.equal(p.els['sus-dec-title'].textContent, 'Decided: coached call (3)');
  assert.equal(p.els['sus-dec-sub'].textContent, '1 of 3 blocked in Canoe. Open a caller to change the verdict or tick the box.');
  assert.equal(p.els['sus-export'].style.display, '', 'the export strip shows');
  assert.equal(p.els['sus-dec-ct-coached'].textContent, '3');
  const h = p.els['sus-decided'].innerHTML;
  assert.equal(details(h), 3);
  assert.match(h, /sus-sev-hot">coached</);
  assert.match(text(h), /\+15550100041 Pest, Roofing 2 calls across 2 ZIPs \(2 states\), 2 verticals and 2 publishers · luke@example.com: Agree \(Nov 24\), me@example.com: Disagree \(Nov 25\) last Nov 25,.*✓ Blocked in Canoe/);
  assert.match(h, /<span data-susblock="5550100041"><span class="sus-bchip yes"/);
  assert.match(h, /<span data-susblock="5550100042"><span class="sus-bchip no">Not blocked in Canoe<\/span><\/span>/);
  assert.match(text(h), /Why it was flagged \(saved when luke@example.com decided Agree on Nov 24\) : This number has made 1 connected call on record\./, "the earliest verdict's saved reason, not today's");
  assert.doesNotMatch(h, new RegExp(REASON_41.slice(0, 40).replace(/[$().]/g, '\\$&')), "today's sentence is not shown for a decided caller");
  assert.match(text(h), /Why it was flagged \(saved when luke@example.com decided Agree on Nov 21\) : Saved 42\./);
  assert.match(text(h), /Why it's here: Live 43\./, 'a verdict without a saved reason (none could be rebuilt): the live sentence');
  assert.match(text(h), /1 call across 0 ZIPs \(0 states\), 0 verticals and 1 publisher · 0 of those calls in the last 30 days/);
  assert.equal((h.match(/data-susv="5550100041"/g) || []).length, 1);
  assert.match(h, /data-susv="5550100041" data-suscall="a1"/, 'the newest call is the one a verdict cites');
  assert.match(h, /<label class="sus-block on" [^>]*><input type="checkbox" checked onchange="susSetBlocked\('5550100041',this.checked\)">/, 'the caches are filled from the list');
  assert.deepEqual(plain(p.susVerdicts['5550100041'].map(r => r.decided_by + ':' + r.verdict + ':' + (r.reason || '').slice(0, 11))), ['luke@example.com:coached:This number', 'me@example.com:not_coached:This number']);
  assert.match(h, /aria-pressed="true"[^>]*>Disagree<span class="ct">1<\/span>/, 'your own verdict is pressed');
  // the tick from inside the list updates the sub line
  await p.susSetBlocked('5550100042', true);
  assert.equal(p.els['sus-dec-sub'].textContent, '2 of 3 blocked in Canoe. Open a caller to change the verdict or tick the box.');
  // the Unknown list: no export
  p.susShowDecided('unknown');
  await tick();
  assert.deepEqual(rpc(p, 'suspicious_decided_callers').at(-1)[1], { p_verdict: 'unknown' });
  assert.equal(p.els['sus-export'].style.display, 'none');
  assert.equal(p.els['sus-dec-coached'].attrs['aria-pressed'], 'false'); assert.equal(p.els['sus-dec-unknown'].attrs['aria-pressed'], 'true');
  assert.match(p.els['sus-decided'].innerHTML, /sus-sev-warm">unknown</);
  // the same button again: back to the queue
  p.susShowDecided('unknown');
  assert.equal(p.view(), null);
  assert.equal(p.els['sus-view-queue'].style.display, ''); assert.equal(p.els['sus-view-decided'].style.display, 'none');
  assert.equal(p.els['sus-dec-unknown'].attrs['aria-pressed'], 'false');
  const empty = page({ fetch: () => [] });
  empty.susShowDecided('coached');
  await tick();
  assert.match(text(empty.els['sus-decided'].innerHTML), /No callers marked as a coached call yet\./);
  assert.equal(empty.els['sus-export'].style.display, 'none');
  assert.equal(empty.els['sus-dec-title'].textContent, 'Decided: coached call (0)');
});

test('CSV: one row per call of every coached caller, newest first, the columns in order with the saved reason and its date, totals and states, every cell quoted, formulas neutralised, the caller as digits, local date and time; the file name has the date and no number', () => {
  const p = page();
  const out = p.susCsv(decidedCoached, coachedCalls);
  assert.equal(out.calls, 5);
  const lines = out.text.split('\r\n');
  assert.equal(lines[0], '﻿"caller_number","why_its_here","reason_saved_on","total_calls","total_zips","states","verdicts","blocked_in_canoe","blocked_by","blocked_on","caller_payin_30d","caller_payout_30d","caller_margin_30d","call_id","call_date_time","agent","vertical","publisher","advertiser","zip","duration_seconds","outcome","ai_summary"');
  const cells = l => l.match(/"(?:[^"]|"")*"/g).map(c => c.slice(1, -1).replace(/""/g, '"'));
  const r1 = cells(lines[1]), r2 = cells(lines[2]), r3 = cells(lines[3]), r4 = cells(lines[4]), r5 = cells(lines[5]);
  assert.equal(r1[0], '5550100041', 'the caller is its digits key: no + sign, so nothing to neutralise');
  assert.equal(r1[1], SAVED_41, 'the reason saved with the earliest verdict');
  assert.equal(r1[2], p.susStamp('2026-11-24T12:00:00Z'));
  assert.deepEqual(r1.slice(3, 6), ['2', '2', 'GA IL']);
  assert.equal(r1[6], `luke@example.com: Agree (${p.susStamp('2026-11-24T12:00:00Z')}); me@example.com: Disagree (${p.susStamp('2026-11-25T13:30:00Z')})`);
  assert.deepEqual(r1.slice(7, 13), ['yes', 'luke@example.com', p.susStamp('2026-11-25T14:00:00Z'), '90', '55', '35']);
  assert.deepEqual(r1.slice(13), ['a1', p.susStamp('2026-11-25T10:00:00Z'), 'Pest Pro', 'Pest', 'A', 'Adv 1', '30301', '250', 'appointment', 'Spiders, "big" ones.'], 'the agent by display name, aliases resolved; a quote is doubled');
  assert.ok(lines[1].endsWith(',"Spiders, ""big"" ones."'));
  assert.deepEqual([r1[13], r2[13], r3[13]], ['a1', 'a3', 'a2'], 'newest first within a caller, every result');
  assert.equal(r3[22], "'=leak", 'a cell starting with = gets an apostrophe');
  assert.deepEqual(r3.slice(16, 18), ['Roofing', 'B']);
  assert.deepEqual([r4[0], r4[1], r4[2], r4[3], r4[4], r4[5], r4[7], r4[8], r4[9], r4[15]], ['5550100042', 'Saved 42.', p.susStamp('2026-11-21T12:00:00Z'), '1', '1', 'TX', 'no', '', '', 'Pest Pro']);
  assert.deepEqual([r5[0], r5[1], r5[2], r5[3], r5[4], r5[5], r5[15], r5[16], r5[19], r5[22]], ['5550100043', 'Live 43.', '', '1', '0', '', '', '', '', ''], 'no saved reason: the live one and no date; empty fields stay empty');
  assert.equal(lines.length, 6);
  assert.match(p.susStamp('2026-11-25T10:05:00Z'), /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/);
  assert.equal(p.susCsvCell('+15550100041'), '"\'+15550100041"'); assert.equal(p.susCsvCell('-5'), '"\'-5"'); assert.equal(p.susCsvCell('@x'), '"\'@x"'); assert.equal(p.susCsvCell('\tx'), '"\'\tx"');
  assert.equal(p.susCsvCell(null), '""'); assert.equal(p.susCsvCell('a "b"'), '"a ""b"""');
  assert.match(p.susCsvName(), /^coached-callers-\d{4}-\d{2}-\d{2}\.csv$/);
  assert.equal(p.susCsv(null, coachedCalls), null);
  assert.doesNotMatch(SRC.slice(SRC.indexOf('Export CSV (MK-199')), /transcription|recording_url/, 'no transcript or recording link in the export');
});

test('each section fails on its own with the standard load error', async () => {
  const p = page({ fetch: path => { if (/^rpc\/suspicious_(coached_calls|transcript_search|decided_callers|phone_search)/.test(path)) throw new Error('Supabase 404'); return []; } });
  p.kw(['spiders']); p.els['sus-ph-q'].value = '0000';
  await Promise.all([p.susLoadRepeat(), p.susLoadCoached(), p.susRunSearch(), p.susRunPhone(), p.susLoadDecidedCounts()]);
  assert.match(p.els['sus-stats'].innerHTML, /Couldn't load the coached caller stats/);
  assert.match(p.els['sus-keywords'].innerHTML, /Couldn't load the transcript search/);
  assert.match(p.els['sus-phone'].innerHTML, /Couldn't load the phone number search/);
  assert.match(text(p.els['sus-repeat'].innerHTML), /No cross-ZIP\/vertical\/publisher repeat callers in this window/);
  assert.equal(p.els['sus-stat-repeat'].innerHTML, '0');
  assert.equal(p.els['sus-dec-ct-coached'].textContent, '0');
  p.susShowDecided('coached');
  await tick();
  assert.match(p.els['sus-decided'].innerHTML, /Couldn't load the decided callers/);
  const counts = page({ fetch: path => { if (path.startsWith('coached_verdicts?verdict')) throw new Error('Supabase 500'); return []; } });
  await counts.susLoadDecidedCounts();
  assert.equal(counts.els['sus-dec-ct-coached'].textContent, '', 'no count rather than a wrong one');
});

test('a reload refreshes the repeat callers, the stats and the counts, and the searches only once one was run', async () => {
  const p = page({ fetch: () => [] });
  await p.susReload();
  assert.deepEqual(p.calls.map(c => c[0]).sort(), ['coached_verdicts?verdict=in.(coached,unknown)&select=caller,verdict', 'rpc/suspicious_coached_calls', 'rpc/suspicious_repeat_callers']);
  p.kw(['spiders']); await p.susRunSearch();
  p.els['sus-ph-q'].value = '0000'; await p.susRunPhone();
  p.calls.length = 0;
  await p.susReload();
  assert.equal(rpc(p, 'suspicious_transcript_search').length, 1);
  assert.equal(rpc(p, 'suspicious_phone_search').length, 1);
});

test('page wiring: nav tab, switchTab hook, four sub-tabs, the Decided buttons, the phone form, no Odd timing, the sentence is not built on the page, only the 069-072 RPCs and tables', () => {
  assert.match(html, /<button class="nav-tab" onclick="switchTab\('suspicious',this\)">Suspicious<\/button>/);
  assert.match(html, /if \(id === 'suspicious'\) suspiciousInit\(\);/);
  assert.match(html, /<div id="tab-suspicious" class="tab-pane">/);
  const tab = html.slice(html.indexOf('<div id="tab-suspicious"'), html.indexOf('<!-- Manual CSV-upload panel'));
  assert.deepEqual([...tab.matchAll(/class="comp-subtab[^"]*" onclick="susSub\('(\w+)'/g)].map(m => m[1]), ['repeat', 'keywords', 'phone', 'stats']);
  assert.doesNotMatch(tab, /sus-pane-timing|Odd timing|sus-pct|sus-timing-agent|calls over typical|sus-stat-timing|sus-pane-script|Same script/);
  assert.match(tab, /<span class="sus-label">Decided:<\/span>\s*<button type="button" id="sus-dec-coached" class="sus-decbtn coached" aria-pressed="false" onclick="susShowDecided\('coached'\)"/);
  assert.match(tab, /<button type="button" id="sus-dec-unknown" class="sus-decbtn unknown" aria-pressed="false" onclick="susShowDecided\('unknown'\)"/);
  assert.match(tab, /id="sus-export" style="display:none">\s*<button type="button" class="sus-exportbtn" onclick="susExportCsv\(\)">Export CSV<\/button>/);
  assert.match(text(tab), /The file contains caller phone numbers\. Keep it on your work computer and don't email or upload it\./);
  assert.match(tab, /<form class="sus-kwbar" onsubmit="event.preventDefault\(\);susRunSearch\(\)">/);
  assert.match(tab, /<form class="sus-kwbar" onsubmit="event.preventDefault\(\);susRunPhone\(\)">/);
  assert.match(tab, /<select id="sus-ph-mode"[^>]*>\s*<option value="ends">ends with<\/option>\s*<option value="starts">starts with<\/option>\s*<option value="contains">contains<\/option>\s*<option value="exact">is exactly<\/option>/);
  assert.match(tab, /<input type="text" id="sus-ph-q" class="settings-input sus-phq" inputmode="numeric" autocomplete="off"/);
  assert.doesNotMatch(SRC, /suspicious_odd_timing|susLoadOdd|pct_above|script_matches|suspicious_conversions|became an appointment or sale/);
  assert.doesNotMatch(SRC, /brought in|publisher payouts/, 'the why sentence comes from SQL (072), not the page');
  assert.doesNotMatch(SRC, /ph-q[^']*\$\{|susDigits\([^)]*\)[^;]*console/, 'no digits in URLs or logs');
  const used = new Set([...SRC.matchAll(/sbFetch\(\s*[`'](rpc\/\w+|\w+)/g)].map(m => m[1]));
  assert.deepEqual([...used].sort(), ['canoe_blocks', 'canoe_calls', 'coached_verdicts', 'rpc/canoe_block_clear', 'rpc/canoe_block_set', 'rpc/coached_verdict_clear',
    'rpc/coached_verdict_set', 'rpc/suspicious_coached_calls', 'rpc/suspicious_decided_callers', 'rpc/suspicious_phone_search', 'rpc/suspicious_repeat_callers', 'rpc/suspicious_transcript_search']);
  const css = html.slice(0, html.indexOf('</style>'));
  for (const c of ['.sus-decbtn.coached', '.sus-decbtn.unknown', '.sus-block.on', '.sus-bchip.yes', '.sus-kwbar', '.sus-statgrid', '.sus-export', '.sus-tx mark', '.sus-saved', '.sus-phq']) assert.ok(css.includes(c), c);
  assert.ok(!css.includes('.sus-pct'));
});
