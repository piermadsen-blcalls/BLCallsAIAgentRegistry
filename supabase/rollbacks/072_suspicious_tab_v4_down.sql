-- ============================================================
-- Rollback for 072_suspicious_tab_v4.sql. Puts the Suspicious tab's data layer back to 071:
-- suspicious_repeat_callers and suspicious_decided_callers return to their 071 shapes (070's and 071's
-- text verbatim), coached_verdict_set goes back to 069's (returns void, no reason); the phone search,
-- the shared stats record and the reason builders go; the reason columns are dropped, so every saved
-- reason is lost; the source check loses 'phone' (verdicts given on the Phone numbers sub-tab keep
-- their row with source set to null). Revert the page's Suspicious tab with it.
-- Run in Supabase SQL Editor (or supabase db query --linked -f).
-- ============================================================

-- ── 1) The v4 functions ──
drop function if exists suspicious_phone_search(text, text, int);
drop function if exists suspicious_decided_callers(text);
drop function if exists suspicious_repeat_callers(timestamptz, timestamptz, int, boolean, int);
drop function if exists suspicious_caller_stats(text[]);
drop function if exists coached_verdict_set(text, text, text, text);
drop function if exists suspicious_caller_reason(text, timestamptz);
drop function if exists suspicious_reason_text(int, int, text[], text[], text[], text[], numeric, numeric);
drop function if exists suspicious_money_text(numeric);

-- ── 2) The saved reason and the source check back to 071 ──
alter table coached_verdicts drop column if exists reason;
alter table coached_verdicts drop column if exists reason_saved_at;
update coached_verdicts set source = null where source not in ('repeat', 'script', 'timing', 'keywords', 'decided');
alter table coached_verdicts drop constraint if exists coached_verdicts_source_check;
alter table coached_verdicts add constraint coached_verdicts_source_check
  check (source in ('repeat', 'script', 'timing', 'keywords', 'decided'));

-- ── 3) 069's coached_verdict_set ──
create or replace function coached_verdict_set(p_caller text, p_verdict text, p_source text default null, p_call_id text default null)
returns void language sql security invoker set search_path = public, pg_temp as $$
  insert into coached_verdicts (caller, decided_by, verdict, source, call_id, decided_at)
  values (suspicious_caller_key(p_caller), lower(auth.jwt() ->> 'email'), p_verdict, p_source, p_call_id, now())
  on conflict (caller, decided_by) do update
    set verdict = excluded.verdict, source = excluded.source, call_id = excluded.call_id, decided_at = excluded.decided_at
$$;

-- ── 4) 070's suspicious_repeat_callers (071 left it as is) ──
create or replace function suspicious_repeat_callers(from_ts timestamptz, to_ts timestamptz,
  min_calls int default 2, cross_only boolean default true, max_rows int default 300)
returns table (caller text, called_from text, calls int, distinct_zips int, distinct_verticals int,
  distinct_publishers int, zips text[], verticals text[], publishers text[], flagged int,
  first_call timestamptz, last_call timestamptz, call_ids text[],
  payin_30d numeric, payout_30d numeric, margin_30d numeric, total int)
language sql stable set search_path = public, pg_temp as $$
  with nums as materialized (   -- index-only on canoe_calls_mcp_cover_idx
    select suspicious_caller_key(c.called_from) as caller, array_agg(distinct c.called_from) as raw
    from canoe_calls c
    where c.created_at >= from_ts and c.created_at < to_ts and c.is_test is not true and c.result = 'connected'
    group by 1
    having count(*) >= min_calls
  ), calls as (
    select n.caller, c.id, c.created_at, c.called_from, nullif(c.zip, '') as zip, c.vertical_name, c.publisher_name,
      (c.flags <> '[]'::jsonb or c.suspicious_call is true) as flagged
    from nums n join canoe_calls c on c.called_from = any(n.raw)
    where n.caller is not null
      and c.created_at >= from_ts and c.created_at < to_ts and c.is_test is not true and c.result = 'connected'
  ), g as (
    select caller, min(called_from) as called_from, count(*)::int as calls,
      count(distinct zip)::int as distinct_zips, count(distinct vertical_name)::int as distinct_verticals,
      count(distinct publisher_name)::int as distinct_publishers,
      coalesce(array_agg(distinct zip) filter (where zip is not null), '{}') as zips,
      coalesce(array_agg(distinct vertical_name) filter (where vertical_name is not null), '{}') as verticals,
      coalesce(array_agg(distinct publisher_name) filter (where publisher_name is not null), '{}') as publishers,
      count(*) filter (where flagged)::int as flagged,
      min(created_at) as first_call, max(created_at) as last_call,
      (array_agg(id order by created_at desc))[1:50] as call_ids
    from calls
    group by caller
  ), money as (   -- every call from the number in the trailing 30 days, in any format, paid or not
    select suspicious_caller_key(c.called_from) as caller,
      sum(coalesce(c.advertiser_payin, 0)) as payin, sum(coalesce(c.publisher_payout, 0)) as payout
    from canoe_calls c
    where c.created_at >= to_ts - interval '30 days' and c.created_at < to_ts and c.is_test is not true
      and suspicious_caller_key(c.called_from) in (select caller from g)
    group by 1
  )
  select g.*, coalesce(m.payin, 0), coalesce(m.payout, 0), coalesce(m.payin, 0) - coalesce(m.payout, 0),
    (count(*) over ())::int as total
  from g left join money m on m.caller = g.caller
  where not cross_only or g.distinct_zips > 1 or g.distinct_verticals > 1 or g.distinct_publishers > 1
  order by g.distinct_zips desc, g.calls desc, g.last_call desc
  limit max_rows
$$;

-- ── 5) 071's suspicious_decided_callers ──
create or replace function suspicious_decided_callers(p_verdict text)
returns table (caller text, called_from text, calls int, verticals text[], first_call timestamptz, last_call timestamptz,
  call_ids text[], verdicts jsonb, blocked_by text, blocked_at timestamptz,
  calls_30d int, zips_30d text[], verticals_30d text[], publishers_30d text[],
  payin_30d numeric, payout_30d numeric, margin_30d numeric, total int)
language sql stable set search_path = public, pg_temp as $$
  with vk as (
    select distinct v.caller from coached_verdicts v where v.verdict = p_verdict
  ), calls as (   -- every non-test call from the number, any format, across all time (canoe_calls_caller_key_idx)
    select vk.caller, c.id, c.created_at, c.called_from, nullif(c.zip, '') as zip, c.vertical_name, c.publisher_name,
      c.result, c.advertiser_payin, c.publisher_payout,
      c.created_at >= now() - interval '30 days' as recent
    from vk join canoe_calls c on suspicious_caller_key(c.called_from) = vk.caller
    where c.is_test is not true
  ), g as (
    select caller, min(called_from) as called_from, count(*)::int as calls,
      coalesce(array_agg(distinct vertical_name) filter (where vertical_name is not null), '{}') as verticals,
      min(created_at) as first_call, max(created_at) as last_call,
      array_agg(id order by created_at desc) as call_ids,
      count(*) filter (where recent and result = 'connected')::int as calls_30d,
      coalesce(array_agg(distinct zip) filter (where recent and result = 'connected' and zip is not null), '{}') as zips_30d,
      coalesce(array_agg(distinct vertical_name) filter (where recent and result = 'connected' and vertical_name is not null), '{}') as verticals_30d,
      coalesce(array_agg(distinct publisher_name) filter (where recent and result = 'connected' and publisher_name is not null), '{}') as publishers_30d,
      coalesce(sum(coalesce(advertiser_payin, 0)) filter (where recent), 0) as payin_30d,
      coalesce(sum(coalesce(publisher_payout, 0)) filter (where recent), 0) as payout_30d
    from calls
    group by caller
  )
  select vk.caller, g.called_from, coalesce(g.calls, 0), coalesce(g.verticals, '{}'), g.first_call, g.last_call,
    coalesce(g.call_ids, '{}'),
    (select jsonb_agg(jsonb_build_object('by', v.decided_by, 'verdict', v.verdict, 'at', v.decided_at) order by v.decided_at)
       from coached_verdicts v where v.caller = vk.caller) as verdicts,
    b.blocked_by, b.blocked_at,
    coalesce(g.calls_30d, 0), coalesce(g.zips_30d, '{}'), coalesce(g.verticals_30d, '{}'), coalesce(g.publishers_30d, '{}'),
    coalesce(g.payin_30d, 0), coalesce(g.payout_30d, 0), coalesce(g.payin_30d, 0) - coalesce(g.payout_30d, 0),
    (count(*) over ())::int as total
  from vk
  left join g on g.caller = vk.caller
  left join canoe_blocks b on b.caller = vk.caller
  order by g.last_call desc nulls last, vk.caller
$$;

-- Signed-in only.
do $$
declare f text;
begin
  foreach f in array array[
    'coached_verdict_set(text, text, text, text)',
    'suspicious_repeat_callers(timestamptz, timestamptz, int, boolean, int)',
    'suspicious_decided_callers(text)'
  ] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
