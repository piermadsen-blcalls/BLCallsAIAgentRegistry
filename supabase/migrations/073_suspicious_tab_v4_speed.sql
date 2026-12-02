-- ============================================================
-- 073_suspicious_tab_v4_speed.sql
-- MK-201 follow-up, on top of 072. Measured on prod on 2026-12-01 right after 072: suspicious_repeat_callers
-- took 12.7 s (the page gives up at 8) and an "ends with" phone search timed out. The plan showed why:
-- a hash join read every non-test call (565k rows through the cover index) and computed
-- suspicious_caller_key() for each, at about 16 µs a call. Two causes, no behaviour at fault:
--   * suspicious_caller_key was a SQL function with a SET clause: such a function is re-planned and has
--     its setting saved and restored on every call. The same went for every scan that computes it.
--   * The key expression had no statistics (nothing had analysed the table since 071 made the index),
--     so the planner assumed 0.5% of the table per caller (2,800 calls) and preferred one big scan over
--     2,700 index probes. The phone search had no index that fits "ends with" at all.
-- Four fixes, none of which changes a result:
-- 1) suspicious_caller_key in plpgsql, pg_catalog-qualified (no SET clause needed; the plan is cached):
--    the same key for every input, a few µs a call. canoe_calls_caller_key_idx stays valid: the
--    function's meaning is unchanged, and the planner still sees the call (plpgsql is never inlined),
--    so the index keeps matching.
-- 2) suspicious_caller_stats probes the key index once per caller (LATERAL with OFFSET 0, so the
--    planner cannot fold it back into a hash join); cost follows the callers asked for, not the table.
-- 3) pg_trgm and a trigram index on the key over connected non-test calls, and suspicious_phone_search
--    in plpgsql with one plain LIKE per mode, so ends with / starts with / contains are index lookups
--    ("exact" already uses the btree index).
-- 4) ANALYZE canoe_calls, so the key expression has statistics from now on.
-- Rollback: supabase/rollbacks/073_suspicious_tab_v4_speed_down.sql
-- Test:     supabase/tests/073_suspicious_tab_v4_speed_test.sql
-- Run in Supabase SQL Editor (or supabase db query --linked -f), right after 072.
-- ============================================================

-- ── 1) The caller key, cheap to call ──
-- The caller as digits, US numbers without the leading 1, so '+1 (604) 555-0182' and '6045550182' are one
-- caller. Null for fewer than 7 digits. (069's definition, same results.)
create or replace function suspicious_caller_key(called_from text)
returns text language plpgsql immutable as $$
declare
  d text := pg_catalog.regexp_replace(coalesce(called_from, ''), '\D', '', 'g');
begin
  return case when pg_catalog.length(d) = 11 and pg_catalog.left(d, 1) = '1' then pg_catalog.substr(d, 2)
              when pg_catalog.length(d) between 7 and 15 then d end;
end $$;

-- ── 2) The per-caller record: one index probe per caller ──
create or replace function suspicious_caller_stats(callers text[])
returns table (caller text, called_from text, calls int, calls_30d int, distinct_zips int, zips text[], distinct_states int, states text[],
  verticals text[], publishers text[], first_call timestamptz, last_call timestamptz, call_ids text[],
  payin_30d numeric, payout_30d numeric, margin_30d numeric, reason text)
language sql stable set search_path = public, pg_temp as $$
  with ks as (
    select distinct k as caller from unnest(coalesce(callers, '{}')) as k where k is not null
  ), calls as (   -- every non-test call from the number, any format, across all time: one probe of canoe_calls_caller_key_idx per caller
    select ks.caller, c.id, c.created_at, c.called_from, nullif(c.zip, '') as zip, nullif(upper(btrim(c.state)), '') as st,
      c.vertical_name, c.publisher_name, c.result = 'connected' as conn, c.advertiser_payin, c.publisher_payout,
      c.created_at >= now() - interval '30 days' as recent
    from ks
    cross join lateral (
      select c.id, c.created_at, c.called_from, c.zip, c.state, c.vertical_name, c.publisher_name, c.result, c.advertiser_payin, c.publisher_payout
      from canoe_calls c
      where suspicious_caller_key(c.called_from) = ks.caller and c.is_test is not true
      offset 0   -- keeps this a per-caller index probe, never a hash join over the table
    ) c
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

-- ── 3) Phone numbers through a trigram index ──
create extension if not exists pg_trgm with schema extensions;
create index if not exists canoe_calls_caller_key_trgm_idx
  on canoe_calls using gin (suspicious_caller_key(called_from) extensions.gin_trgm_ops)
  where is_test is not true and result = 'connected';

create or replace function suspicious_phone_search(p_mode text, p_digits text, max_rows int default 300)
returns table (caller text, called_from text, calls int, calls_30d int, distinct_zips int, zips text[], distinct_states int, states text[],
  verticals text[], publishers text[], first_call timestamptz, last_call timestamptz, call_ids text[],
  payin_30d numeric, payout_30d numeric, margin_30d numeric, reason text, total int)
language plpgsql stable set search_path = public, pg_temp as $$
declare
  d  text := regexp_replace(coalesce(p_digits, ''), '\D', '', 'g');
  ks text[];
begin
  if length(d) < 3 then return; end if;
  -- One plain LIKE per mode, so each is a lookup in canoe_calls_caller_key_trgm_idx (3+ characters, no wildcard inside).
  if p_mode = 'ends' then
    select array_agg(distinct x.k) into ks from (select suspicious_caller_key(c.called_from) as k from canoe_calls c
      where c.is_test is not true and c.result = 'connected' and suspicious_caller_key(c.called_from) like '%' || d) x where x.k is not null;
  elsif p_mode = 'starts' then
    select array_agg(distinct x.k) into ks from (select suspicious_caller_key(c.called_from) as k from canoe_calls c
      where c.is_test is not true and c.result = 'connected' and suspicious_caller_key(c.called_from) like d || '%') x where x.k is not null;
  elsif p_mode = 'contains' then
    select array_agg(distinct x.k) into ks from (select suspicious_caller_key(c.called_from) as k from canoe_calls c
      where c.is_test is not true and c.result = 'connected' and suspicious_caller_key(c.called_from) like '%' || d || '%') x where x.k is not null;
  elsif p_mode = 'exact' then   -- the btree index; the 11-digit form with the leading 1 is accepted
    select array_agg(distinct x.k) into ks from (select suspicious_caller_key(c.called_from) as k from canoe_calls c
      where c.is_test is not true and c.result = 'connected' and suspicious_caller_key(c.called_from) = coalesce(suspicious_caller_key(d), d)) x where x.k is not null;
  else
    return;
  end if;
  return query
    select s.*, (count(*) over ())::int as total
    from suspicious_caller_stats(ks) s
    order by s.distinct_zips desc, s.calls desc, s.margin_30d desc, s.last_call desc nulls last, s.caller
    limit max_rows;
end $$;

-- Signed-in only, as before. (CREATE OR REPLACE keeps grants; these re-state them.)
do $$
declare f text;
begin
  foreach f in array array['suspicious_caller_key(text)', 'suspicious_caller_stats(text[])', 'suspicious_phone_search(text, text, int)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- ── 4) Statistics for the key expression ──
analyze canoe_calls;
