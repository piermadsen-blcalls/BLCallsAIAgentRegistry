-- ============================================================
-- 075_paid_call_admission_flags_live.sql  (MK-208 part 1, step 2 of 2: apply when the page goes live)
-- Mirrors the stored paid-question result (074: agent_call_evals.paid_flag) into canoe_calls.flags as
-- the two Calls-tab flags, so every existing reader (badges, Flag type, Flagged only, High severity
-- only, the strip and the dashboard rollups, deep links) sees them with no special case:
--   paid_admission_ended      the caller said yes and the call was not transferred   (medium)
--   paid_admission_not_ended  the caller said yes and the call was still transferred (high)
-- Until this runs, the flags exist only on the eval row (a Deploy Preview derives them from there),
-- which is what keeps them off the live page and out of the alert emails during the preview.
-- alert.js sends whitelisted flags only (AI_FLAGS), so the two strings never reach an email.
--
-- 1) paid_flag_of(paid_to_call, connect_duration): the rule in one place (the grader applies the
--    same rule in JS when it writes the row).
-- 2) paid_admission_sync_flags(call_id, paid_flag): rewrites the two strings in canoe_calls.flags,
--    touching the row only when something changes. Every other flag is kept as is.
-- 3) Trigger on agent_call_evals (insert, update of paid_flag, delete): keeps flags in step with
--    the eval row, so a re-grade, a back-fill or a deleted eval moves the flag too.
-- 4) Trigger on canoe_calls (update of connect_duration): sync pass 2 can patch the duration
--    after the call was graded; ended / not_ended follows the Sent column, so re-derive it then.
-- 5) One-off back-fill of the flags from every eval row that already has a paid_flag, then the
--    dashboard rollups for the last 45 days so the strip and the trend count them at once (the
--    nightly refresh would do the same by the next morning).
-- Re-runnable. Rollback: supabase/rollbacks/075_paid_call_admission_flags_live_down.sql
-- Test: supabase/tests/075_paid_call_admission_flags_live_test.sql
-- ============================================================

-- ── 1) The rule ──
create or replace function paid_flag_of(p_paid text, p_connect int)
returns text language sql immutable parallel safe as $$
  select case when p_paid = 'yes' then case when coalesce(p_connect, 0) > 0 then 'not_ended' else 'ended' end end;
$$;
revoke execute on function paid_flag_of(text, int) from public, anon;
grant execute on function paid_flag_of(text, int) to authenticated, service_role;

-- ── 2) Write the two strings into canoe_calls.flags ──
create or replace function paid_admission_sync_flags(p_call_id text, p_paid_flag text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_old jsonb;
  v_new jsonb;
begin
  select coalesce(flags, '[]'::jsonb) into v_old from canoe_calls where id = p_call_id;
  if not found then return; end if;                       -- the call is gone (cascade delete)
  if jsonb_typeof(v_old) <> 'array' then v_old := '[]'::jsonb; end if;
  v_new := (v_old - 'paid_admission_ended') - 'paid_admission_not_ended';
  if p_paid_flag in ('ended', 'not_ended') then v_new := v_new || to_jsonb(array['paid_admission_' || p_paid_flag]); end if;
  if v_new is distinct from v_old then update canoe_calls set flags = v_new where id = p_call_id; end if;
end $$;
revoke execute on function paid_admission_sync_flags(text, text) from public, anon, authenticated;
grant execute on function paid_admission_sync_flags(text, text) to service_role;

-- ── 3) The eval row drives the flag ──
create or replace function paid_admission_eval_trg()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if tg_op = 'DELETE' then perform paid_admission_sync_flags(old.call_id, null); return old; end if;
  perform paid_admission_sync_flags(new.call_id, new.paid_flag);
  return new;
end $$;
revoke execute on function paid_admission_eval_trg() from public, anon, authenticated;
drop trigger if exists agent_call_evals_paid_flag_trg on agent_call_evals;
create trigger agent_call_evals_paid_flag_trg
  after insert or update of paid_flag or delete on agent_call_evals
  for each row execute function paid_admission_eval_trg();

-- ── 4) A later connect_duration re-derives ended / not_ended ──
create or replace function paid_admission_call_trg()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update agent_call_evals e
     set paid_flag = paid_flag_of(e.paid_to_call, new.connect_duration)
   where e.call_id = new.id and e.paid_to_call = 'yes'
     and e.paid_flag is distinct from paid_flag_of(e.paid_to_call, new.connect_duration);
  return new;
end $$;
revoke execute on function paid_admission_call_trg() from public, anon, authenticated;
drop trigger if exists canoe_calls_paid_connect_trg on canoe_calls;
create trigger canoe_calls_paid_connect_trg
  after update of connect_duration on canoe_calls
  for each row when (old.connect_duration is distinct from new.connect_duration)
  execute function paid_admission_call_trg();

-- ── 5) Back-fill from the rows already graded (the two strings were never in flags before this) ──
update canoe_calls c
   set flags = ((coalesce(c.flags, '[]'::jsonb) - 'paid_admission_ended') - 'paid_admission_not_ended')
               || to_jsonb(array['paid_admission_' || e.paid_flag])
  from agent_call_evals e
 where e.call_id = c.id and e.paid_flag is not null
   and not coalesce(c.flags, '[]'::jsonb) @> to_jsonb(array['paid_admission_' || e.paid_flag]);

do $$ begin
  if to_regproc('public.refresh_dashboard_daily') is not null then perform public.refresh_dashboard_daily(45); end if;
end $$;
