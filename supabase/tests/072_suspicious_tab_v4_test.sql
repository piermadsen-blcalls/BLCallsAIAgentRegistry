-- ============================================================
-- Regression test for 072_suspicious_tab_v4.sql (run after 069-072; 071's own test describes the
-- function shapes before 072 and no longer passes once 072 is applied).
-- Everything runs inside one transaction that is ROLLED BACK at the end; raises on failure.
-- Requests are played the way PostgREST does it: SET ROLE authenticated plus the JWT claims.
-- Fixtures use verticals 'ZZTEST *', ids 'zztest-v4-*', agents 'ZZTEST V4 *' and made-up numbers
-- 555-010-9xxx / 555-013-0000; the people are a@zztest.example and b@zztest.example. Run it off
-- production (PGlite or a branch).
-- ============================================================
begin;

-- ── The catalog after 072 ──
do $$
declare f text;
begin
  foreach f in array array['suspicious_money_text(numeric)', 'suspicious_reason_text(int, int, text[], text[], text[], text[], numeric, numeric)',
      'suspicious_caller_reason(text, timestamptz)', 'coached_verdict_set(text, text, text, text)', 'suspicious_caller_stats(text[])',
      'suspicious_repeat_callers(timestamptz, timestamptz, int, boolean, int)', 'suspicious_decided_callers(text)',
      'suspicious_phone_search(text, text, int)'] loop
    assert not has_function_privilege('anon', 'public.' || f, 'execute'), 'anon cannot run ' || f;
    assert has_function_privilege('authenticated', 'public.' || f, 'execute'), 'signed-in users run ' || f;
  end loop;
  assert (select count(*) from information_schema.columns where table_name = 'coached_verdicts' and column_name in ('reason', 'reason_saved_at')) = 2, 'the reason columns exist';
  assert pg_get_function_result('public.coached_verdict_set(text, text, text, text)'::regprocedure) = 'jsonb', 'coached_verdict_set returns the saved row';
  assert pg_get_function_result('public.suspicious_repeat_callers(timestamptz, timestamptz, int, boolean, int)'::regprocedure) ~ 'states', 'repeat callers carry states';
end $$;

-- The sentence builder, on its own
do $$
begin
  assert suspicious_money_text(1234.56) = '$1,235' and suspicious_money_text(-12.4) = '-$12' and suspicious_money_text(0) = '$0' and suspicious_money_text(null) = '$0',
    'money: whole dollars with a sign';
  assert suspicious_reason_text(4, 3, array['10001','30301','75201','85001'], array['AZ','GA','NY','TX'], array['Pest Control','Roofing'], array['Publisher A','Publisher B'], 310, 95)
    = 'This number has made 4 connected calls on record across 4 different ZIPs (10001, 30301, 75201, 85001) in 4 states (AZ, GA, NY, TX), 2 verticals (Pest Control, Roofing), 2 publishers (Publisher A, Publisher B). 3 of those calls were in the last 30 days. Over the last 30 days its calls brought in $310 from advertisers and cost $95 in publisher payouts: a margin of $215.',
    'the ticket''s sentence';
  assert suspicious_reason_text(2, 2, array['77001'], array['TX'], array['Pest'], array['Publisher B','Publisher C'], 130, 150)
    = 'This number has made 2 connected calls on record, 2 publishers (Publisher B, Publisher C). 2 of those calls were in the last 30 days. Over the last 30 days its calls brought in $130 from advertisers and cost $150 in publisher payouts: a margin of -$20.',
    'one ZIP: no ZIP or state part, a comma before the rest, a negative margin';
  assert suspicious_reason_text(1, 1, array['77001'], array['TX'], array['Pest'], array['B'], 0, 0)
    = 'This number has made 1 connected call on record. 1 of those calls was in the last 30 days. Over the last 30 days its calls brought in $0 from advertisers and cost $0 in publisher payouts: a margin of $0.',
    'singulars';
  assert suspicious_reason_text(2, 0, array['11111','22222'], '{}', '{}', '{}', 5, 0)
    = 'This number has made 2 connected calls on record across 2 different ZIPs (11111, 22222). 0 of those calls were in the last 30 days. Over the last 30 days its calls brought in $5 from advertisers and cost $0 in publisher payouts: a margin of $5.',
    'no states on record: the state part is left out';
end $$;

-- ── Fixtures ──
-- 9901: four connected calls (one 44 days old in a fourth ZIP and state, three recent across three
-- ZIPs and states, two verticals, two publishers, two number formats) plus an abandoned call; money
-- 310 in / 95 out in the last 30 days (the old call's 99/1 is outside). 9902 and 9903: two recent
-- connected calls each in one ZIP, same shape, 9903 with the higher margin (the tie-break). 9904 and
-- 9905: one connected call each, numbers ending 0000. 9906: ends 0000 but only an abandoned call.
-- 9907: a call with no state.
insert into canoe_calls (id, created_at, is_test, called_from, zip, state, vertical_name, publisher_name, advertiser_name, ivr_name, duration, our_outcome, our_summary, result, flags, suspicious_call, advertiser_payin, publisher_payout)
values
  ('zztest-v4-a1', now() - interval '1 day',   false, '+15550109901',      '30301', 'GA', 'ZZTEST Pest',    'ZZTEST Pub A', 'ZZTEST Adv 1', 'ZZTEST V4 Pest', 252, 'appointment', 'Spiders.', 'connected', '[]', false, 150, 40),
  ('zztest-v4-a2', now() - interval '2 days',  false, '555-010-9901',      '75201', 'tx', 'ZZTEST Pest',    'ZZTEST Pub B', 'ZZTEST Adv 2', 'ZZTEST V4 Pest', 247, 'appointment', 'Again.',   'connected', '[]', false, 100, 30),
  ('zztest-v4-a3', now() - interval '4 days',  false, '+15550109901',      '85001', 'AZ', 'ZZTEST Roofing', 'ZZTEST Pub A', 'ZZTEST Adv 3', 'ZZTEST V4 Roof', 244, 'quoted',      'Leak.',    'connected', '[]', false, 60, 25),
  ('zztest-v4-a4', now() - interval '44 days', false, '+15550109901',      '10001', 'NY', 'ZZTEST Pest',    'ZZTEST Pub A', 'ZZTEST Adv 1', 'ZZTEST V4 Pest', 238, 'appointment', 'Ants.',    'connected', '[]', false, 99, 1),
  ('zztest-v4-a5', now() - interval '3 days',  false, '+15550109901',      '30301', 'GA', 'ZZTEST Pest',    'ZZTEST Pub A', 'ZZTEST Adv 1', 'ZZTEST V4 Pest', 0,   null,          null,       'abandoned', '[]', false, 0, 0),
  ('zztest-v4-b1', now() - interval '5 days',  false, '+15550109902',      '60601', 'IL', 'ZZTEST Plumb',   'ZZTEST Pub A', 'ZZTEST Adv 9', 'ZZTEST V4 Plumb', 96, 'quoted',      null,       'connected', '[]', false, 60, 45),
  ('zztest-v4-b2', now() - interval '9 days',  false, '+15550109902',      '60601', 'IL', 'ZZTEST Plumb',   'ZZTEST Pub A', 'ZZTEST Adv 9', 'ZZTEST V4 Plumb', 71, 'follow_up',   null,       'connected', '[]', false, 0, 0),
  ('zztest-v4-c1', now() - interval '6 days',  false, '+15550109903',      '77001', 'TX', 'ZZTEST Pest',    'ZZTEST Pub C', 'ZZTEST Adv 1', 'ZZTEST V4 Pest', 258, 'appointment', null,       'connected', '[]', false, 240, 90),
  ('zztest-v4-c2', now() - interval '7 days',  false, '+15550109903',      '77001', 'TX', 'ZZTEST Pest',    'ZZTEST Pub C', 'ZZTEST Adv 1', 'ZZTEST V4 Pest', 249, 'appointment', null,       'connected', '[]', false, 0, 0),
  ('zztest-v4-d1', now() - interval '5 days',  false, '+15550130000',      '98101', 'WA', 'ZZTEST Pest',    'ZZTEST Pub B', 'ZZTEST Adv 7', 'ZZTEST V4 Pest', 133, 'quoted',      null,       'connected', '[]', false, 10, 0),
  ('zztest-v4-e1', now() - interval '20 days', false, '(555) 017-0000',    '37201', 'TN', 'ZZTEST Pest',    'ZZTEST Pub A', 'ZZTEST Adv 7', 'ZZTEST V4 Pest', 118, 'quoted',      null,       'connected', '[]', false, 20, 0),
  ('zztest-v4-f1', now() - interval '2 days',  false, '+15550190000',      '98101', 'WA', 'ZZTEST Pest',    'ZZTEST Pub B', 'ZZTEST Adv 7', 'ZZTEST V4 Pest', 0,   null,          null,       'abandoned', '[]', false, 0, 0),
  ('zztest-v4-g1', now() - interval '2 days',  false, '+15550109907',      '19101', null, 'ZZTEST HVAC',    'ZZTEST Pub C', 'ZZTEST Adv 3', 'ZZTEST V4 HVAC', 300, null,          null,       'connected', '[]', false, 0, 0);
-- An existing verdict from before 072, given 10 days ago: its reason is rebuilt as of then, when only
-- the 44-day-old call was on record (its money was 34 days old by then: outside the 30 days).
insert into coached_verdicts (caller, decided_by, verdict, source, call_id, decided_at) values
  ('5550109901', 'b@zztest.example', 'coached', 'repeat', 'zztest-v4-a4', now() - interval '10 days');
update coached_verdicts set reason = suspicious_caller_reason(caller, decided_at), reason_saved_at = decided_at where reason is null;   -- the migration's backfill, for the fixture
do $$
declare r record;
begin
  select * into r from coached_verdicts where caller = '5550109901';
  assert r.reason = 'This number has made 1 connected call on record. 0 of those calls were in the last 30 days. Over the last 30 days its calls brought in $0 from advertisers and cost $0 in publisher payouts: a margin of $0.'
    and r.reason_saved_at = r.decided_at, format('the rebuilt reason as of the decision date: %s', r.reason);
  -- the live sentence today
  assert suspicious_caller_reason('5550109901') = 'This number has made 4 connected calls on record across 4 different ZIPs (10001, 30301, 75201, 85001) in 4 states (AZ, GA, NY, TX), 2 verticals (ZZTEST Pest, ZZTEST Roofing), 2 publishers (ZZTEST Pub A, ZZTEST Pub B). 3 of those calls were in the last 30 days. Over the last 30 days its calls brought in $310 from advertisers and cost $95 in publisher payouts: a margin of $215.',
    format('the live reason: every connected call on record, states upper-cased, the abandoned call out, 30-day money: %s', suspicious_caller_reason('5550109901'));
  assert suspicious_caller_reason('5550109999') = 'This number has made 0 connected calls on record. 0 of those calls were in the last 30 days. Over the last 30 days its calls brought in $0 from advertisers and cost $0 in publisher payouts: a margin of $0.', 'an unknown number: zeros';
end $$;

-- ── Signed in as a ──
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000007001","email":"A@zztest.example"}', true);
do $$
declare
  r record;
  j jsonb;
  ids text[];
begin
  -- The shared record
  select * into r from suspicious_caller_stats(array['5550109901', '5550109901', null]);
  assert r.calls = 4 and r.calls_30d = 3 and r.distinct_zips = 4 and r.zips = array['10001','30301','75201','85001'] and r.distinct_states = 4 and r.states = array['AZ','GA','NY','TX']
    and r.verticals = array['ZZTEST Pest','ZZTEST Roofing'] and r.publishers = array['ZZTEST Pub A','ZZTEST Pub B'],
    format('all-time counts over connected calls, two number formats as one caller, no duplicates: %s', row_to_json(r));
  assert r.call_ids = array['zztest-v4-a1','zztest-v4-a2','zztest-v4-a3','zztest-v4-a4'] and r.last_call > now() - interval '2 days' and r.first_call < now() - interval '43 days',
    format('every connected call newest first: %s', r.call_ids);
  assert r.payin_30d = 310 and r.payout_30d = 95 and r.margin_30d = 215, format('30-day money over every call, the old call out: %s', row_to_json(r));
  assert r.reason = suspicious_caller_reason('5550109901'), 'the live reason rides along';
  select * into r from suspicious_caller_stats(array['5550109907']);
  assert r.distinct_states = 0 and r.states = '{}' and r.distinct_zips = 1, format('no state on the call: no state counted: %s', row_to_json(r));
  assert (select count(*) from suspicious_caller_stats(null)) = 0 and (select count(*) from suspicious_caller_stats('{}')) = 0, 'no callers: no rows';
  select * into r from suspicious_caller_stats(array['5550109999']);
  assert r.calls = 0 and r.call_ids = '{}' and r.margin_30d = 0, 'an unknown caller: a zero row';

  -- Repeat callers: membership by the window, counts all time, the margin tie-break
  select array_agg(caller order by distinct_zips desc, calls desc, margin_30d desc, last_call desc) into ids
    from suspicious_repeat_callers(now() - interval '14 days', now() + interval '1 minute', 2, false) where caller like '55501099%';
  assert ids = array['5550109901', '5550109903', '5550109902'], format('most ZIPs, then most calls, then the higher margin (9903 150 over 9902 15): %s', ids);
  select * into r from suspicious_repeat_callers(now() - interval '14 days', now() + interval '1 minute', 2, false) where caller = '5550109901';
  assert r.calls = 4 and r.calls_30d = 3 and r.distinct_zips = 4 and r.distinct_states = 4 and r.reason like 'This number has made 4 connected calls on record%' and r.total >= 3,
    format('a 14-day window still counts every call on record: %s', row_to_json(r));
  assert not exists (select 1 from suspicious_repeat_callers(now() - interval '3 days', now() + interval '1 minute', 2, false) where caller in ('5550109902', '5550109903')), 'membership: 2+ connected calls inside the window';
  assert exists (select 1 from suspicious_repeat_callers(now() - interval '3 days', now() + interval '1 minute', 2, false) where caller = '5550109901'), '9901 has 2 connected calls in 3 days (the abandoned one does not count)';
  select array_agg(caller) into ids from suspicious_repeat_callers(now() - interval '14 days', now() + interval '1 minute', 2, true) where caller like '55501099%';
  assert ids = array['5550109901'], format('cross_only on the all-time counts: 9902 and 9903 span one ZIP, vertical and publisher: %s', ids);
  assert (select count(*) from suspicious_repeat_callers(now() - interval '14 days', now() + interval '1 minute', 2, false, 1)) = 1, 'max_rows';

  -- Phone numbers
  select array_agg(caller) into ids from suspicious_phone_search('ends', '0000');
  assert ids = array['5550170000', '5550130000'], format('ends with 0000, connected calls only (the abandoned-only number is out), the one-call numbers in, the higher margin first: %s', ids);
  select * into r from suspicious_phone_search('ends', '0000') where caller = '5550130000';
  assert r.calls = 1 and r.total = 2 and r.called_from = '+15550130000' and r.reason like 'This number has made 1 connected call on record.%', format('a one-call number gets the full record: %s', row_to_json(r));
  select array_agg(caller) into ids from suspicious_phone_search('ends', ' 0-0(00) ');
  assert ids = array['5550170000', '5550130000'], format('spaces, brackets and dashes are ignored: %s', ids);
  select array_agg(caller) into ids from suspicious_phone_search('starts', '555013');
  assert ids = array['5550130000'], format('starts with, on the 10-digit key: %s', ids);
  select array_agg(caller) into ids from suspicious_phone_search('starts', '1555013');
  assert ids is null, 'starts with a leading 1 matches nothing (the key has no country code)';
  select array_agg(caller) into ids from suspicious_phone_search('contains', '0109');
  assert ids = array['5550109901', '5550109903', '5550109902', '5550109907'], format('contains, in list order: %s', ids);
  select array_agg(caller) into ids from suspicious_phone_search('exact', '(555) 010-9902');
  assert ids = array['5550109902'], format('exact, any format: %s', ids);
  select array_agg(caller) into ids from suspicious_phone_search('exact', '15550109902');
  assert ids = array['5550109902'], format('exact with the leading 1: %s', ids);
  assert (select count(*) from suspicious_phone_search('ends', '00')) = 0, 'fewer than 3 digits finds nothing';
  assert (select count(*) from suspicious_phone_search('ends', 'abc')) = 0, 'no digits finds nothing';
  assert (select count(*) from suspicious_phone_search('nope', '0000')) = 0, 'an unknown mode finds nothing';
  select * into r from suspicious_phone_search('contains', '0109', 1);
  assert r.caller = '5550109901' and r.total = 4, format('max_rows keeps the order and says how many there are: %s', row_to_json(r));

  -- A verdict saves the reason as it stands now, and returns the row
  select coached_verdict_set('+1 (555) 010-9903', 'coached', 'phone', 'zztest-v4-c1') into j;
  assert j ->> 'decided_by' = 'a@zztest.example' and j ->> 'verdict' = 'coached' and (j ->> 'reason') = suspicious_caller_reason('5550109903')
    and (j ->> 'reason_saved_at')::timestamptz > now() - interval '1 minute', format('the saved row: %s', j);
  assert j ->> 'reason' = 'This number has made 2 connected calls on record. 2 of those calls were in the last 30 days. Over the last 30 days its calls brought in $240 from advertisers and cost $90 in publisher payouts: a margin of $150.', format('the reason text: %s', j ->> 'reason');
  select * into r from coached_verdicts where caller = '5550109903' and decided_by = 'a@zztest.example';
  assert r.source = 'phone' and r.reason = j ->> 'reason' and r.reason_saved_at = r.decided_at, 'stored with the verdict, phone is a valid source';
  -- changing it saves the reason again (as of now, so the same text today) and moves decided_at
  perform pg_sleep(0.01);
  select coached_verdict_set('5550109903', 'unknown') into j;
  select * into r from coached_verdicts where caller = '5550109903' and decided_by = 'a@zztest.example';
  assert r.verdict = 'unknown' and r.reason_saved_at = r.decided_at and r.reason_saved_at > (j ->> 'reason_saved_at')::timestamptz - interval '1 second', 'a changed verdict re-saves its reason';
  -- the Decided lists carry each verdict's reason and the same order
  select * into r from suspicious_decided_callers('coached') where caller = '5550109901';
  assert r.calls = 4 and r.distinct_states = 4 and jsonb_array_length(r.verdicts) = 1 and r.verdicts -> 0 ->> 'reason' like 'This number has made 1 connected call on record.%'
    and (r.verdicts -> 0 ->> 'reason_saved_at')::timestamptz = (r.verdicts -> 0 ->> 'at')::timestamptz and r.verdicts -> 0 ->> 'by' = 'b@zztest.example',
    format('the decided row: all-time counts and the saved reason: %s', r.verdicts);
  perform coached_verdict_set('5550109902', 'unknown');
  select array_agg(caller) into ids from suspicious_decided_callers('unknown') where caller like '55501099%';
  assert ids = array['5550109903', '5550109902'], format('the Decided lists use the same order (the margin breaks the tie): %s', ids);
  -- removing the verdict removes its reason with it
  perform coached_verdict_clear('5550109902');
  assert not exists (select 1 from coached_verdicts where caller = '5550109902'), 'cleared';
end $$;

-- ── Signed out: nothing ──
reset role;
set local role anon;
do $$
begin
  begin perform suspicious_phone_search('ends', '0000'); raise exception 'zz: anon searched phone numbers';
  exception when insufficient_privilege then null; end;
  begin perform suspicious_caller_stats(array['5550109901']); raise exception 'zz: anon read caller stats';
  exception when insufficient_privilege then null; end;
  begin perform suspicious_caller_reason('5550109901'); raise exception 'zz: anon built a reason';
  exception when insufficient_privilege then null; end;
  begin perform coached_verdict_set('5550109901', 'coached'); raise exception 'zz: anon saved a verdict';
  exception when insufficient_privilege then null; end;
end $$;

rollback;
