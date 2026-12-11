-- ============================================================
-- Rollback for 074_paid_call_admission.sql. Drops the five paid-question columns and their indexes
-- from agent_call_evals. Every stored answer is lost (the back-fill would have to run again).
-- Run 075's rollback first if 075 was applied (its triggers read these columns).
-- Run in Supabase SQL Editor (or supabase db query --linked -f).
-- ============================================================
drop index if exists agent_call_evals_paid_flag_idx;
drop index if exists agent_call_evals_paid_pending_idx;
alter table agent_call_evals
  drop constraint if exists agent_call_evals_paid_to_call_check,
  drop constraint if exists agent_call_evals_paid_flag_check;
alter table agent_call_evals
  drop column if exists paid_to_call,
  drop column if exists paid_taken_back,
  drop column if exists paid_quote,
  drop column if exists paid_question,
  drop column if exists paid_flag;
