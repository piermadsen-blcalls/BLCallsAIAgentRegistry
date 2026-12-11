-- ============================================================
-- Regression test for 074_paid_call_admission.sql (run after 056 and 074). Checks the five columns,
-- their checks, the two partial indexes, and that the grants did not move (signed-in users read the
-- new columns, anon reads nothing, authenticated cannot write). Everything runs inside one
-- transaction that is ROLLED BACK at the end; raises on failure. Fixtures use ids 'zztest-pa-*'.
-- Run it off production (PGlite or a branch).
-- ============================================================
begin;

do $$
declare v_cols int;
begin
  select count(*) into v_cols from information_schema.columns
   where table_schema = 'public' and table_name = 'agent_call_evals'
     and column_name in ('paid_to_call', 'paid_taken_back', 'paid_quote', 'paid_question', 'paid_flag');
  assert v_cols = 5, 'the five paid columns exist';
  assert (select data_type from information_schema.columns where table_schema = 'public' and table_name = 'agent_call_evals' and column_name = 'paid_taken_back') = 'boolean', 'paid_taken_back is boolean';
  assert to_regclass('public.agent_call_evals_paid_flag_idx') is not null, 'paid_flag index exists';
  assert to_regclass('public.agent_call_evals_paid_pending_idx') is not null, 'paid pending index exists';
  assert (select indexdef from pg_indexes where indexname = 'agent_call_evals_paid_flag_idx') ~ 'WHERE \(paid_flag IS NOT NULL\)', 'paid_flag index is partial';
  assert (select indexdef from pg_indexes where indexname = 'agent_call_evals_paid_pending_idx') ~ 'WHERE \(paid_to_call IS NULL\)', 'pending index is partial';
  assert has_table_privilege('authenticated', 'public.agent_call_evals', 'select'), 'signed-in users still read';
  assert not has_table_privilege('anon', 'public.agent_call_evals', 'select'), 'anon still reads nothing';
  assert not has_table_privilege('authenticated', 'public.agent_call_evals', 'update'), 'signed-in users still cannot write';
end $$;

-- Fixture: one graded call with the question answered yes and the call not transferred.
insert into canoe_calls (id, created_at, is_test, ivr_name, result, connect_duration, flags)
values ('zztest-pa-1', now() - interval '1 hour', false, 'ASCND ZZTEST Agent', 'abandoned', 0, '[]');
insert into agent_call_evals (call_id, ivr_name, call_at, verdict, eval, prompt_version,
                              paid_to_call, paid_taken_back, paid_quote, paid_question, paid_flag)
values ('zztest-pa-1', 'ASCND ZZTEST Agent', now() - interval '1 hour', 'good', '{}', 'agent-v1.2',
        'yes', false, 'Yeah, they give me a gift card after.', 'Are you being paid to place this call?', 'ended');

do $$
begin
  assert (select paid_flag from agent_call_evals where call_id = 'zztest-pa-1') = 'ended', 'row stored';
  -- The checks reject anything outside the four answers and the two flags.
  begin
    update agent_call_evals set paid_to_call = 'maybe' where call_id = 'zztest-pa-1';
    raise exception 'paid_to_call accepted "maybe"';
  exception when check_violation then null; end;
  begin
    update agent_call_evals set paid_flag = 'both' where call_id = 'zztest-pa-1';
    raise exception 'paid_flag accepted "both"';
  exception when check_violation then null; end;
  -- Nulls are fine (rows graded before agent-v1.2).
  update agent_call_evals set paid_to_call = null, paid_flag = null where call_id = 'zztest-pa-1';
  assert (select count(*) from agent_call_evals where call_id = 'zztest-pa-1' and paid_to_call is null) = 1, 'nulls allowed';
end $$;

-- A signed-in user reads the new columns through RLS.
set local role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000007002","email":"a@zztest.example"}', true);
do $$
begin
  assert (select count(*) from agent_call_evals where call_id = 'zztest-pa-1') = 1, 'signed-in user sees the row';
  perform paid_to_call, paid_taken_back, paid_quote, paid_question, paid_flag from agent_call_evals where call_id = 'zztest-pa-1';
end $$;
reset role;

do $$ begin raise notice '074 test: all assertions passed'; end $$;
rollback;
