-- ============================================================
-- Regression test for 073_suspicious_tab_v4_speed.sql (run after 069-073). Results must be the same as
-- before 073: 072's own test still passes after it and covers the lists; this one checks the key
-- function's outputs and language, the trigram index, and that the stats and phone functions still
-- answer the same. Everything runs inside one transaction that is ROLLED BACK at the end; raises on failure.
-- Fixtures use ids 'zztest-v4s-*' and made-up numbers 555-010-8xxx. Run it off production (PGlite or a branch).
-- ============================================================
begin;

do $$
begin
  assert (select l.lanname from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = 'public.suspicious_caller_key(text)'::regprocedure) = 'plpgsql', 'the key is plpgsql (cached plan, no SET clause)';
  assert (select provolatile from pg_proc where oid = 'public.suspicious_caller_key(text)'::regprocedure) = 'i', 'still immutable (an index depends on it)';
  assert (select proconfig from pg_proc where oid = 'public.suspicious_caller_key(text)'::regprocedure) is null, 'no SET clause';
  assert (select l.lanname from pg_proc p join pg_language l on l.oid = p.prolang where p.oid = 'public.suspicious_phone_search(text, text, int)'::regprocedure) = 'plpgsql', 'the phone search is plpgsql';
  assert to_regclass('public.canoe_calls_caller_key_trgm_idx') is not null, 'the trigram index exists';
  assert (select indexdef from pg_indexes where indexname = 'canoe_calls_caller_key_trgm_idx') ~ 'USING gin \(suspicious_caller_key\(called_from\) .*gin_trgm_ops\) WHERE \(\(is_test IS NOT TRUE\) AND \(result = ''connected''::text\)\)', 'on the key, connected non-test calls';
  assert (select count(*) from pg_extension where extname = 'pg_trgm') = 1, 'pg_trgm installed';
  assert not has_function_privilege('anon', 'public.suspicious_caller_key(text)', 'execute') and has_function_privilege('authenticated', 'public.suspicious_caller_key(text)', 'execute'), 'grants kept';
  assert not has_function_privilege('anon', 'public.suspicious_phone_search(text, text, int)', 'execute') and has_function_privilege('authenticated', 'public.suspicious_phone_search(text, text, int)', 'execute'), 'grants kept';
  -- the key: 069's cases, and more
  assert suspicious_caller_key('+1 (555) 010-7001') = '5550107001', 'US number without the 1';
  assert suspicious_caller_key('5550107001') = '5550107001', 'ten digits as is';
  assert suspicious_caller_key('15550107001') = '5550107001', 'eleven digits with the 1';
  assert suspicious_caller_key('+44 20 7946 0958') = '442079460958', 'other countries keep their digits';
  assert suspicious_caller_key('1234567') = '1234567' and suspicious_caller_key('123456789012345') = '123456789012345', 'seven and fifteen digits';
  assert suspicious_caller_key('anonymous') is null and suspicious_caller_key('12345') is null and suspicious_caller_key('') is null and suspicious_caller_key(null) is null and suspicious_caller_key('1234567890123456') is null, 'no key';
  assert suspicious_caller_key('1 1234567') = '11234567', 'an 8-digit number starting with 1 keeps it (only the 11-digit form drops it)';
end $$;

-- The same answers as before 073 for the shared record and the phone search, including through the index
insert into canoe_calls (id, created_at, is_test, called_from, zip, state, vertical_name, publisher_name, advertiser_name, duration, our_outcome, result, flags, suspicious_call, advertiser_payin, publisher_payout)
values
  ('zztest-v4s-1', now() - interval '1 day', false, '+15550108001', '30301', 'GA', 'ZZTEST Pest', 'ZZTEST Pub A', 'ZZTEST Adv', 200, 'appointment', 'connected', '[]', false, 10, 2),
  ('zztest-v4s-2', now() - interval '2 days', false, '555-010-8001',  '60601', 'il', 'ZZTEST Pest', 'ZZTEST Pub B', 'ZZTEST Adv', 150, null,          'connected', '[]', false, 5, 1),
  ('zztest-v4s-3', now() - interval '3 days', false, '+15550108001', '30301', 'GA', 'ZZTEST Pest', 'ZZTEST Pub A', 'ZZTEST Adv', 0,   null,          'abandoned', '[]', false, 0, 0),
  ('zztest-v4s-4', now() - interval '1 day', false, '+15550118001', '77001', 'TX', 'ZZTEST HVAC', 'ZZTEST Pub C', 'ZZTEST Adv', 300, null,          'connected', '[]', false, 0, 0),
  ('zztest-v4s-5', now() - interval '1 day', true,  '+15550128001', '77001', 'TX', 'ZZTEST HVAC', 'ZZTEST Pub C', 'ZZTEST Adv', 300, null,          'connected', '[]', false, 0, 0);
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000007001","email":"a@zztest.example"}', true);
do $$
declare r record; ids text[];
begin
  select * into r from suspicious_caller_stats(array['5550108001']);
  assert r.calls = 2 and r.distinct_zips = 2 and r.states = array['GA','IL'] and r.publishers = array['ZZTEST Pub A','ZZTEST Pub B'] and r.call_ids = array['zztest-v4s-1','zztest-v4s-2']
    and r.payin_30d = 15 and r.payout_30d = 3 and r.margin_30d = 12 and r.reason like 'This number has made 2 connected calls on record across 2 different ZIPs (30301, 60601) in 2 states (GA, IL), 2 publishers%',
    format('the shared record through the per-caller probe: %s', row_to_json(r));
  select array_agg(caller) into ids from suspicious_phone_search('ends', '8001');
  assert ids = array['5550108001', '5550118001'], format('ends with (the test call is out): %s', ids);
  select array_agg(caller) into ids from suspicious_phone_search('starts', '555010');
  assert ids = array['5550108001'], format('starts with: %s', ids);
  select array_agg(caller) into ids from suspicious_phone_search('contains', '01180');
  assert ids = array['5550118001'], format('contains: %s', ids);
  select array_agg(caller) into ids from suspicious_phone_search('exact', '(555) 010-8001');
  assert ids = array['5550108001'], format('exact: %s', ids);
  select array_agg(caller) into ids from suspicious_phone_search('exact', '15550108001');
  assert ids = array['5550108001'], format('exact with the 1: %s', ids);
  assert (select count(*) from suspicious_phone_search('ends', '80')) = 0 and (select count(*) from suspicious_phone_search('nope', '8001')) = 0, 'under 3 digits or an unknown mode: nothing';
  select * into r from suspicious_phone_search('ends', '8001', 1);
  assert r.caller = '5550108001' and r.total = 2, format('max_rows and total: %s', row_to_json(r));
end $$;

reset role;
set local role anon;
do $$
begin
  begin perform suspicious_phone_search('ends', '8001'); raise exception 'zz: anon searched phone numbers';
  exception when insufficient_privilege then null; end;
  begin perform suspicious_caller_key('5550108001'); raise exception 'zz: anon ran the key';
  exception when insufficient_privilege then null; end;
end $$;

rollback;
