-- ============================================================
-- Rollback for 075_paid_call_admission_flags_live.sql. Drops the two triggers and the three
-- functions, strips paid_admission_ended / paid_admission_not_ended from every call's flags and
-- rebuilds the dashboard rollups for the last 45 days. The stored answers on agent_call_evals (074)
-- are kept; re-applying 075 puts the flags back from them.
-- Run in Supabase SQL Editor (or supabase db query --linked -f).
-- ============================================================
drop trigger if exists canoe_calls_paid_connect_trg on canoe_calls;
drop trigger if exists agent_call_evals_paid_flag_trg on agent_call_evals;
drop function if exists paid_admission_call_trg();
drop function if exists paid_admission_eval_trg();
drop function if exists paid_admission_sync_flags(text, text);
drop function if exists paid_flag_of(text, int);

update canoe_calls
   set flags = (flags - 'paid_admission_ended') - 'paid_admission_not_ended'
 where flags @> '["paid_admission_ended"]'::jsonb or flags @> '["paid_admission_not_ended"]'::jsonb;

do $$ begin
  if to_regproc('public.refresh_dashboard_daily') is not null then perform public.refresh_dashboard_daily(45); end if;
end $$;
