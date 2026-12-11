-- ============================================================
-- Regression test for 075_paid_call_admission_flags_live.sql (run after 056, 074 and 075). Checks the
-- rule, the two triggers (eval row -> flags; a later connect_duration -> the eval's paid_flag ->
-- flags), that other flags survive, the back-fill statement, and the grants. Everything runs inside
-- one transaction that is ROLLED BACK at the end; raises on failure. Fixtures use ids 'zztest-pl-*'.
-- Run it off production (PGlite or a branch).
-- ============================================================
begin;

do $$
begin
  assert paid_flag_of('yes', 0) = 'ended' and paid_flag_of('yes', null) = 'ended', 'yes + not transferred = ended';
  assert paid_flag_of('yes', 1) = 'not_ended' and paid_flag_of('yes', 240) = 'not_ended', 'yes + transferred = not_ended';
  assert paid_flag_of('no', 240) is null and paid_flag_of('unclear', 0) is null and paid_flag_of('not_asked', 0) is null and paid_flag_of(null, 5) is null, 'only yes flags';
  assert (select count(*) from pg_trigger where tgname = 'agent_call_evals_paid_flag_trg' and not tgisinternal) = 1, 'eval trigger exists';
  assert (select count(*) from pg_trigger where tgname = 'canoe_calls_paid_connect_trg' and not tgisinternal) = 1, 'call trigger exists';
  assert (select prosecdef from pg_proc where oid = 'public.paid_admission_sync_flags(text, text)'::regprocedure), 'sync runs as definer';
  assert not has_function_privilege('anon', 'public.paid_admission_sync_flags(text, text)', 'execute')
     and not has_function_privilege('authenticated', 'public.paid_admission_sync_flags(text, text)', 'execute'), 'sync is not callable from the page';
  assert not has_function_privilege('anon', 'public.paid_flag_of(text, int)', 'execute')
     and has_function_privilege('authenticated', 'public.paid_flag_of(text, int)', 'execute'), 'the rule is readable by signed-in users';
end $$;

insert into canoe_calls (id, created_at, is_test, ivr_name, result, connect_duration, flags) values
  ('zztest-pl-1', now() - interval '1 hour', false, 'ASCND ZZTEST Agent', 'abandoned', 0,   '["geo_mismatch"]'),
  ('zztest-pl-2', now() - interval '2 hours', false, 'ASCND ZZTEST Agent', 'connected', 180, '[]'),
  ('zztest-pl-3', now() - interval '3 hours', false, 'ASCND ZZTEST Agent', 'connected', 90,  null),
  ('zztest-pl-4', now() - interval '4 hours', false, 'ASCND ZZTEST Agent', 'abandoned', 0,   '[]');

-- 1) Insert: yes + not transferred -> ended; other flags kept, in place.
insert into agent_call_evals (call_id, ivr_name, call_at, verdict, eval, prompt_version, paid_to_call, paid_taken_back, paid_flag) values
  ('zztest-pl-1', 'ASCND ZZTEST Agent', now() - interval '1 hour',  'good', '{}', 'agent-v1.2', 'yes', false, paid_flag_of('yes', 0)),
  ('zztest-pl-2', 'ASCND ZZTEST Agent', now() - interval '2 hours', 'good', '{}', 'agent-v1.2', 'yes', true,  paid_flag_of('yes', 180)),
  ('zztest-pl-3', 'ASCND ZZTEST Agent', now() - interval '3 hours', 'good', '{}', 'agent-v1.2', 'no',  false, paid_flag_of('no', 90));
do $$
begin
  assert (select flags from canoe_calls where id = 'zztest-pl-1') = '["geo_mismatch", "paid_admission_ended"]'::jsonb, 'ended added after geo_mismatch';
  assert (select flags from canoe_calls where id = 'zztest-pl-2') = '["paid_admission_not_ended"]'::jsonb, 'not_ended on the transferred call';
  assert (select flags from canoe_calls where id = 'zztest-pl-3') is null, 'a no leaves null flags alone';
end $$;

-- 2) A later connect_duration flips ended -> not_ended through both triggers, and back.
update canoe_calls set connect_duration = 120 where id = 'zztest-pl-1';
do $$
begin
  assert (select paid_flag from agent_call_evals where call_id = 'zztest-pl-1') = 'not_ended', 'eval re-derived';
  assert (select flags from canoe_calls where id = 'zztest-pl-1') = '["geo_mismatch", "paid_admission_not_ended"]'::jsonb, 'flag swapped';
end $$;
update canoe_calls set connect_duration = 0 where id = 'zztest-pl-1';
do $$
begin
  assert (select flags from canoe_calls where id = 'zztest-pl-1') = '["geo_mismatch", "paid_admission_ended"]'::jsonb, 'and back';
end $$;
-- A duration change on a call whose answer was not yes changes nothing.
update canoe_calls set connect_duration = 0 where id = 'zztest-pl-3';
do $$ begin assert (select flags from canoe_calls where id = 'zztest-pl-3') is null, 'no stays untouched'; end $$;

-- 3) The eval's paid_flag going null (a re-grade reads no) removes the flag; a delete removes it too.
update agent_call_evals set paid_to_call = 'no', paid_flag = null where call_id = 'zztest-pl-1';
do $$ begin assert (select flags from canoe_calls where id = 'zztest-pl-1') = '["geo_mismatch"]'::jsonb, 'removed on null'; end $$;
delete from agent_call_evals where call_id = 'zztest-pl-2';
do $$ begin assert (select flags from canoe_calls where id = 'zztest-pl-2') = '[]'::jsonb, 'removed on delete'; end $$;

-- 4) An update that does not touch paid_flag leaves the flags alone (no churn on every re-grade).
insert into agent_call_evals (call_id, ivr_name, call_at, verdict, eval, prompt_version, paid_to_call, paid_flag) values
  ('zztest-pl-4', 'ASCND ZZTEST Agent', now() - interval '4 hours', 'good', '{}', 'agent-v1.2', 'yes', 'ended');
update canoe_calls set flags = '["paid_admission_ended", "angry_caller"]'::jsonb where id = 'zztest-pl-4';   -- as if the call scorer wrote after
update agent_call_evals set summary = 'x' where call_id = 'zztest-pl-4';
do $$ begin assert (select flags from canoe_calls where id = 'zztest-pl-4') = '["paid_admission_ended", "angry_caller"]'::jsonb, 'order and other flags kept'; end $$;

-- 5) The back-fill statement (as in the migration) fills a call whose flags lack the string and skips one that has it.
alter table agent_call_evals disable trigger agent_call_evals_paid_flag_trg;
update canoe_calls set flags = '[]'::jsonb where id = 'zztest-pl-4';
alter table agent_call_evals enable trigger agent_call_evals_paid_flag_trg;
update canoe_calls c
   set flags = ((coalesce(c.flags, '[]'::jsonb) - 'paid_admission_ended') - 'paid_admission_not_ended')
               || to_jsonb(array['paid_admission_' || e.paid_flag])
  from agent_call_evals e
 where e.call_id = c.id and e.paid_flag is not null
   and not coalesce(c.flags, '[]'::jsonb) @> to_jsonb(array['paid_admission_' || e.paid_flag]);
do $$ begin assert (select flags from canoe_calls where id = 'zztest-pl-4') = '["paid_admission_ended"]'::jsonb, 'back-fill adds the flag'; end $$;

-- 6) A signed-in user cannot move a flag through the eval table (no write grant), only read it.
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000007003","email":"a@zztest.example"}', true);
do $$
begin
  begin
    update agent_call_evals set paid_flag = 'not_ended' where call_id = 'zztest-pl-4';
    raise exception 'authenticated could write agent_call_evals';
  exception when insufficient_privilege then null; end;
  assert paid_flag_of('yes', 0) = 'ended', 'the rule is callable';
end $$;
reset role;

do $$ begin raise notice '075 test: all assertions passed'; end $$;
rollback;
