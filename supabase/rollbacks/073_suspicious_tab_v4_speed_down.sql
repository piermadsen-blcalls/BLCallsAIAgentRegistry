-- ============================================================
-- Rollback for 073_suspicious_tab_v4_speed.sql. Puts the functions back to their 072 (and, for the
-- key, 069) text verbatim, drops the trigram index and pg_trgm (nothing else on prod used it: it was
-- not installed before 073). Results are the same either way; only the speed goes back.
-- Run in Supabase SQL Editor (or supabase db query --linked -f).
-- ============================================================

-- ── 1) 069's suspicious_caller_key ──
create or replace function suspicious_caller_key(called_from text)
returns text language sql immutable set search_path = '' as $$
  select case when length(d) = 11 and left(d, 1) = '1' then substr(d, 2)
              when length(d) between 7 and 15 then d end
  from (select regexp_replace(coalesce(called_from, ''), '\D', '', 'g') as d) x
$$;

-- ── 2) 072's suspicious_caller_stats ──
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

-- ── 3) 072's suspicious_phone_search (plpgsql back to sql: same signature, CREATE OR REPLACE is enough) ──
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

-- ── 4) The trigram index and the extension ──
drop index if exists canoe_calls_caller_key_trgm_idx;
drop extension if exists pg_trgm;

do $$
declare f text;
begin
  foreach f in array array['suspicious_caller_key(text)', 'suspicious_caller_stats(text[])', 'suspicious_phone_search(text, text, int)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;
