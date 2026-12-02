-- ============================================================
-- 072_suspicious_tab_v4.sql
-- MK-201: Suspicious tab v4 (on top of 071). Four changes daily use of MK-199 asked for.
--
-- 1) The "why it's here" sentence is built here, by suspicious_reason_text() from a caller's
--    aggregates and by suspicious_caller_reason(caller, as_of) from the calls on record up to as_of
--    (every connected, non-test call) and the money of the 30 days before it. The page shows it as
--    text; coached_verdict_set stores it with the verdict at that moment (reason, reason_saved_at);
--    the backfill below rebuilds every existing verdict's reason as of its decided_at, which is exact
--    for every call the registry still holds. Once a caller has a verdict the page shows the saved
--    reason of the earliest verdict; a verdict changed by its owner saves its reason again; removing
--    the last verdict removes the saved reason with it.
-- 2) suspicious_caller_stats(callers): the per-caller record every list shares. Calls, ZIPs, states
--    (from the state on each call), verticals and publishers count every connected, non-test call on
--    record for the number, not only the window; calls_30d says how many were in the last 30 days;
--    money stays at the trailing 30 days over every non-test call; call_ids are newest first. Reads
--    through 071's canoe_calls_caller_key_idx.
-- 3) suspicious_repeat_callers keeps its membership (2+ connected calls in the window) and takes the
--    rest from suspicious_caller_stats; cross_only uses the all-time counts. suspicious_decided_callers
--    does the same and carries each verdict's reason. Both order by most ZIPs, then most calls, then
--    highest 30-day margin, then most recent call (the margin tie-break is new).
-- 4) suspicious_phone_search(p_mode, p_digits, max_rows): callers whose 10-digit key ends with /
--    starts with / contains / is exactly the digits (non-digits stripped; fewer than 3 digits finds
--    nothing; "exact" also accepts the 11-digit form with the leading 1), over every connected,
--    non-test call on record, one row per caller, same record and order, total for the "first 300"
--    note. Plain matching, not AI; nothing is logged.
-- 5) coached_verdicts.source accepts 'phone' (a verdict given on the Phone numbers sub-tab).
-- Nothing for anon: every function here is revoked from anon and PUBLIC.
-- Rollback: supabase/rollbacks/072_suspicious_tab_v4_down.sql (loses the saved reasons)
-- Test:     supabase/tests/072_suspicious_tab_v4_test.sql
-- Run in Supabase SQL Editor (or supabase db query --linked -f). Apply together with the page: it
-- changes the shape of two functions the live page calls.
-- ============================================================

-- ── 1) The saved reason ──
alter table coached_verdicts add column if not exists reason text;
alter table coached_verdicts add column if not exists reason_saved_at timestamptz;
alter table coached_verdicts drop constraint if exists coached_verdicts_source_check;
alter table coached_verdicts add constraint coached_verdicts_source_check
  check (source in ('repeat', 'script', 'timing', 'keywords', 'decided', 'phone'));

-- Whole dollars with a sign: -$12, $1,234.
create or replace function suspicious_money_text(v numeric)
returns text language sql immutable set search_path = '' as $$
  select (case when round(coalesce(v, 0)) < 0 then '-' else '' end) || '$' || to_char(abs(round(coalesce(v, 0))), 'FM999,999,999,999,990')
$$;

-- The sentence, from a caller's aggregates. n = connected calls on record, recent = of those in the
-- last 30 days; the arrays are sorted and distinct; money is the trailing 30 days.
create or replace function suspicious_reason_text(n int, recent int, zips text[], states text[], verticals text[], publishers text[],
  payin numeric, payout numeric)
returns text language sql immutable set search_path = '' as $$
  with bits as (
    select array_remove(array[
      case when cardinality(zips) > 1 then cardinality(zips) || ' different ZIPs (' || array_to_string(zips, ', ') || ')'
        || case when cardinality(states) > 0 then ' in ' || cardinality(states) || ' state' || case when cardinality(states) = 1 then '' else 's' end
          || ' (' || array_to_string(states, ', ') || ')' else '' end end,
      case when cardinality(verticals) > 1 then cardinality(verticals) || ' verticals (' || array_to_string(verticals, ', ') || ')' end,
      case when cardinality(publishers) > 1 then cardinality(publishers) || ' publishers (' || array_to_string(publishers, ', ') || ')' end
    ], null) as b
  )
  select 'This number has made ' || n || ' connected call' || case when n = 1 then '' else 's' end || ' on record'
    || case when cardinality(b) > 0 then (case when cardinality(zips) > 1 then ' across ' else ', ' end) || array_to_string(b, ', ') else '' end
    || '. ' || recent || ' of those calls ' || case when recent = 1 then 'was' else 'were' end || ' in the last 30 days.'
    || ' Over the last 30 days its calls brought in ' || public.suspicious_money_text(payin) || ' from advertisers and cost '
    || public.suspicious_money_text(payout) || ' in publisher payouts: a margin of ' || public.suspicious_money_text(coalesce(payin, 0) - coalesce(payout, 0)) || '.'
  from bits
$$;

-- The sentence for one caller as it stood at p_as_of: the connected, non-test calls on record before
-- then, and the money of the 30 days before then.
create or replace function suspicious_caller_reason(p_caller text, p_as_of timestamptz default now())
returns text language sql stable set search_path = public, pg_temp as $$
  with calls as (
    select nullif(c.zip, '') as zip, nullif(upper(btrim(c.state)), '') as st, c.vertical_name, c.publisher_name, c.result,
      c.advertiser_payin, c.publisher_payout, c.created_at >= p_as_of - interval '30 days' as recent
    from canoe_calls c
    where suspicious_caller_key(c.called_from) = p_caller and c.is_test is not true and c.created_at < p_as_of
  )
  select suspicious_reason_text(
    count(*) filter (where result = 'connected')::int,
    count(*) filter (where result = 'connected' and recent)::int,
    coalesce(array_agg(distinct zip) filter (where result = 'connected' and zip is not null), '{}'),
    coalesce(array_agg(distinct st) filter (where result = 'connected' and st is not null), '{}'),
    coalesce(array_agg(distinct vertical_name) filter (where result = 'connected' and vertical_name is not null), '{}'),
    coalesce(array_agg(distinct publisher_name) filter (where result = 'connected' and publisher_name is not null), '{}'),
    coalesce(sum(coalesce(advertiser_payin, 0)) filter (where recent), 0),
    coalesce(sum(coalesce(publisher_payout, 0)) filter (where recent), 0))
  from calls
$$;

-- Record or change the signed-in user's verdict on a caller, with the reason as it stands now.
-- Returns the saved row, so the page can show it without a second read.
drop function if exists coached_verdict_set(text, text, text, text);   -- return type changed (069: void)
create or replace function coached_verdict_set(p_caller text, p_verdict text, p_source text default null, p_call_id text default null)
returns jsonb language sql security invoker set search_path = public, pg_temp as $$
  insert into coached_verdicts (caller, decided_by, verdict, source, call_id, decided_at, reason, reason_saved_at)
  values (suspicious_caller_key(p_caller), lower(auth.jwt() ->> 'email'), p_verdict, p_source, p_call_id, now(),
    suspicious_caller_reason(suspicious_caller_key(p_caller), now()), now())
  on conflict (caller, decided_by) do update
    set verdict = excluded.verdict, source = excluded.source, call_id = excluded.call_id, decided_at = excluded.decided_at,
      reason = excluded.reason, reason_saved_at = excluded.reason_saved_at
  returning jsonb_build_object('caller', caller, 'decided_by', decided_by, 'verdict', verdict, 'decided_at', decided_at,
    'reason', reason, 'reason_saved_at', reason_saved_at)
$$;

-- ── 2) The per-caller record every list shares ──
create or replace function suspicious_caller_stats(callers text[])
returns table (caller text, called_from text, calls int, calls_30d int, distinct_zips int, zips text[], distinct_states int, states text[],
  verticals text[], publishers text[], first_call timestamptz, last_call timestamptz, call_ids text[],
  payin_30d numeric, payout_30d numeric, margin_30d numeric, reason text)
language sql stable set search_path = public, pg_temp as $$
  with ks as (
    select distinct k as caller from unnest(coalesce(callers, '{}')) as k where k is not null
  ), calls as (   -- every non-test call from the number, any format, across all time (canoe_calls_caller_key_idx)
    select ks.caller, c.id, c.created_at, c.called_from, nullif(c.zip, '') as zip, nullif(upper(btrim(c.state)), '') as st,
      c.vertical_name, c.publisher_name, c.result = 'connected' as conn, c.advertiser_payin, c.publisher_payout,
      c.created_at >= now() - interval '30 days' as recent
    from ks join canoe_calls c on suspicious_caller_key(c.called_from) = ks.caller
    where c.is_test is not true
  ), g as (
    select caller, coalesce(min(called_from) filter (where conn), min(called_from)) as called_from,
      count(*) filter (where conn)::int as calls, count(*) filter (where conn and recent)::int as calls_30d,
      coalesce(array_agg(distinct zip) filter (where conn and zip is not null), '{}') as zips,
      coalesce(array_agg(distinct st) filter (where conn and st is not null), '{}') as states,
      coalesce(array_agg(distinct vertical_name) filter (where conn and vertical_name is not null), '{}') as verticals,
      coalesce(array_agg(distinct publisher_name) filter (where conn and publisher_name is not null), '{}') as publishers,
      min(created_at) filter (where conn) as first_call, max(created_at) filter (where conn) as last_call,
      coalesce(array_agg(id order by created_at desc) filter (where conn), '{}') as call_ids,
      coalesce(sum(coalesce(advertiser_payin, 0)) filter (where recent), 0) as payin_30d,
      coalesce(sum(coalesce(publisher_payout, 0)) filter (where recent), 0) as payout_30d
    from calls
    group by caller
  )
  select ks.caller, g.called_from, coalesce(g.calls, 0), coalesce(g.calls_30d, 0),
    cardinality(coalesce(g.zips, '{}')), coalesce(g.zips, '{}'), cardinality(coalesce(g.states, '{}')), coalesce(g.states, '{}'),
    coalesce(g.verticals, '{}'), coalesce(g.publishers, '{}'), g.first_call, g.last_call, coalesce(g.call_ids, '{}'),
    coalesce(g.payin_30d, 0), coalesce(g.payout_30d, 0), coalesce(g.payin_30d, 0) - coalesce(g.payout_30d, 0),
    suspicious_reason_text(coalesce(g.calls, 0), coalesce(g.calls_30d, 0), coalesce(g.zips, '{}'), coalesce(g.states, '{}'),
      coalesce(g.verticals, '{}'), coalesce(g.publishers, '{}'), coalesce(g.payin_30d, 0), coalesce(g.payout_30d, 0))
  from ks left join g on g.caller = ks.caller
$$;

-- ── 3) Repeat callers and the Decided lists on the shared record, margin as the tie-break ──
drop function if exists suspicious_repeat_callers(timestamptz, timestamptz, int, boolean, int);   -- return type changed
create or replace function suspicious_repeat_callers(from_ts timestamptz, to_ts timestamptz,
  min_calls int default 2, cross_only boolean default true, max_rows int default 300)
returns table (caller text, called_from text, calls int, calls_30d int, distinct_zips int, zips text[], distinct_states int, states text[],
  verticals text[], publishers text[], first_call timestamptz, last_call timestamptz, call_ids text[],
  payin_30d numeric, payout_30d numeric, margin_30d numeric, reason text, total int)
language sql stable set search_path = public, pg_temp as $$
  with nums as materialized (   -- index-only on canoe_calls_mcp_cover_idx: who has min_calls connected calls in the window
    select suspicious_caller_key(c.called_from) as caller
    from canoe_calls c
    where c.created_at >= from_ts and c.created_at < to_ts and c.is_test is not true and c.result = 'connected'
    group by 1
    having count(*) >= min_calls
  )
  select s.*, (count(*) over ())::int as total
  from suspicious_caller_stats((select array_agg(caller) from nums where caller is not null)) s
  where not cross_only or s.distinct_zips > 1 or cardinality(s.verticals) > 1 or cardinality(s.publishers) > 1
  order by s.distinct_zips desc, s.calls desc, s.margin_30d desc, s.last_call desc nulls last, s.caller
  limit max_rows
$$;

drop function if exists suspicious_decided_callers(text);   -- return type changed
create or replace function suspicious_decided_callers(p_verdict text)
returns table (caller text, called_from text, calls int, calls_30d int, distinct_zips int, zips text[], distinct_states int, states text[],
  verticals text[], publishers text[], first_call timestamptz, last_call timestamptz, call_ids text[],
  payin_30d numeric, payout_30d numeric, margin_30d numeric, reason text,
  verdicts jsonb, blocked_by text, blocked_at timestamptz, total int)
language sql stable set search_path = public, pg_temp as $$
  with vk as (
    select distinct v.caller from coached_verdicts v where v.verdict = p_verdict
  )
  select s.*,
    (select jsonb_agg(jsonb_build_object('by', v.decided_by, 'verdict', v.verdict, 'at', v.decided_at, 'reason', v.reason, 'reason_saved_at', v.reason_saved_at) order by v.decided_at)
       from coached_verdicts v where v.caller = s.caller) as verdicts,
    b.blocked_by, b.blocked_at, (count(*) over ())::int as total
  from suspicious_caller_stats((select array_agg(caller) from vk)) s
  left join canoe_blocks b on b.caller = s.caller
  order by s.distinct_zips desc, s.calls desc, s.margin_30d desc, s.last_call desc nulls last, s.caller
$$;

-- ── 4) Phone numbers ──
create or replace function suspicious_phone_search(p_mode text, p_digits text, max_rows int default 300)
returns table (caller text, called_from text, calls int, calls_30d int, distinct_zips int, zips text[], distinct_states int, states text[],
  verticals text[], publishers text[], first_call timestamptz, last_call timestamptz, call_ids text[],
  payin_30d numeric, payout_30d numeric, margin_30d numeric, reason text, total int)
language sql stable set search_path = public, pg_temp as $$
  with q as (
    select regexp_replace(coalesce(p_digits, ''), '\D', '', 'g') as d
  ), ks as (
    select distinct suspicious_caller_key(c.called_from) as caller
    from canoe_calls c, q
    where c.is_test is not true and c.result = 'connected' and length(q.d) >= 3
      and suspicious_caller_key(c.called_from) is not null
      and case p_mode
        when 'ends'     then suspicious_caller_key(c.called_from) like '%' || q.d
        when 'starts'   then suspicious_caller_key(c.called_from) like q.d || '%'
        when 'contains' then suspicious_caller_key(c.called_from) like '%' || q.d || '%'
        when 'exact'    then suspicious_caller_key(c.called_from) = coalesce(suspicious_caller_key(q.d), q.d)
        else false end
  )
  select s.*, (count(*) over ())::int as total
  from suspicious_caller_stats((select array_agg(caller) from ks)) s
  order by s.distinct_zips desc, s.calls desc, s.margin_30d desc, s.last_call desc nulls last, s.caller
  limit max_rows
$$;

-- Signed-in only. (The helpers too: the list functions run as the caller and call them.)
do $$
declare f text;
begin
  foreach f in array array[
    'suspicious_money_text(numeric)',
    'suspicious_reason_text(int, int, text[], text[], text[], text[], numeric, numeric)',
    'suspicious_caller_reason(text, timestamptz)',
    'coached_verdict_set(text, text, text, text)',
    'suspicious_caller_stats(text[])',
    'suspicious_repeat_callers(timestamptz, timestamptz, int, boolean, int)',
    'suspicious_decided_callers(text)',
    'suspicious_phone_search(text, text, int)'
  ] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ── 5) Existing verdicts: the reason as it stood on the decision date ──
update coached_verdicts
set reason = suspicious_caller_reason(caller, decided_at), reason_saved_at = decided_at
where reason is null;
