-- ============================================================
-- 074_paid_call_admission.sql  (MK-208 part 1, step 1 of 2)
-- The "are you being paid to call" question, read by the nightly agent grading (scripts/agent_eval.js,
-- prompt agent-v1.2) from the ASCND agent transcript and stored on the call's agent_call_evals row.
--
-- Columns on agent_call_evals (all nullable; rows graded before agent-v1.2 keep nulls until the
-- paid-question back-fill fills them):
--   paid_to_call     yes | no | unclear | not_asked   the caller's FIRST clear reply to the question
--   paid_taken_back  the caller later said the opposite (the first reply still counts)
--   paid_quote       the caller's words, short (yes / unclear only)
--   paid_question    how the agent put the question
--   paid_flag        ended | not_ended | null: yes + not transferred = ended, yes + transferred
--                    (connect_duration > 0, the Calls tab's Sent column) = not_ended; null otherwise.
--
-- This migration adds columns and two partial indexes only. Nothing the live page or the alert
-- emails read changes: the Review tab selects its eval columns by name and alert.js only sends
-- whitelisted flags. The two Calls-tab flags (paid_admission_ended / paid_admission_not_ended)
-- reach canoe_calls.flags only with 075, applied when the page goes live.
-- Safe to run before the page ships, and to re-run.
-- Rollback: supabase/rollbacks/074_paid_call_admission_down.sql
-- Test:     supabase/tests/074_paid_call_admission_test.sql
-- ============================================================

alter table agent_call_evals
  add column if not exists paid_to_call    text,
  add column if not exists paid_taken_back boolean,
  add column if not exists paid_quote      text,
  add column if not exists paid_question   text,
  add column if not exists paid_flag       text;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'agent_call_evals_paid_to_call_check') then
    alter table agent_call_evals add constraint agent_call_evals_paid_to_call_check
      check (paid_to_call is null or paid_to_call in ('yes', 'no', 'unclear', 'not_asked'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'agent_call_evals_paid_flag_check') then
    alter table agent_call_evals add constraint agent_call_evals_paid_flag_check
      check (paid_flag is null or paid_flag in ('ended', 'not_ended'));
  end if;
end $$;

-- The flagged rows (few): the Calls tab's counts line on a Deploy Preview, and part 2's scoring.
create index if not exists agent_call_evals_paid_flag_idx on agent_call_evals (paid_flag, call_at desc) where paid_flag is not null;
-- The back-fill's queue: graded rows the question has not been read on yet, newest first.
create index if not exists agent_call_evals_paid_pending_idx on agent_call_evals (call_at desc) where paid_to_call is null;

-- Grants are table-level (056): signed-in users read, only the service role writes. Nothing to add.
comment on column agent_call_evals.paid_to_call is 'MK-208: the caller''s first clear reply to the agent''s "are you being paid to call" question: yes | no | unclear | not_asked';
comment on column agent_call_evals.paid_flag is 'MK-208: ended (yes, not transferred) | not_ended (yes, transferred); 075 mirrors it into canoe_calls.flags';
