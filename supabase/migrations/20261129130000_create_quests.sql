-- 日々のクエストとコイン（profiles.points を「コイン」として使う）
create table public.quests (
  code text primary key,
  title text not null,
  description text not null,
  reward integer not null check (reward > 0),
  kind text not null check (kind in ('daily', 'per_event')),
  sort_order integer not null default 0,
  is_active boolean not null default true
);

alter table public.quests enable row level security;
create policy "誰でもクエスト一覧を見られる" on public.quests for select to anon, authenticated using (is_active);
revoke all on public.quests from anon, authenticated;
grant select on public.quests to anon, authenticated;

create table public.quest_claims (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  quest_code text not null references public.quests (code),
  claimed_on date not null,
  event_id uuid references public.events (id) on delete set null,
  reward integer not null,
  created_at timestamptz not null default now()
);

-- 1日1回のクエストは同じ日に2回もらえない／イベントのチェックインは同じイベントで1回だけ
create unique index quest_claims_daily_once
  on public.quest_claims (user_id, quest_code, claimed_on) where event_id is null;
create unique index quest_claims_event_once
  on public.quest_claims (user_id, quest_code, event_id) where event_id is not null;
create index quest_claims_quest_idx on public.quest_claims (quest_code);
create index quest_claims_event_idx on public.quest_claims (event_id);

alter table public.quest_claims enable row level security;
create policy "自分のクエスト達成記録を見られる" on public.quest_claims for select to authenticated
  using ((select auth.uid()) = user_id);
revoke all on public.quest_claims from anon, authenticated;
grant select on public.quest_claims to authenticated;

-- 本体（権限昇格して書き込む）は API に出ない private スキーマに置く
grant usage on schema private to authenticated;

create or replace function private.claim_quest_impl(
  p_code text,
  p_event_id uuid default null,
  p_lat double precision default null,
  p_lng double precision default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Tokyo')::date;
  v_quest public.quests%rowtype;
  v_event public.events%rowtype;
  v_distance double precision;
  v_points integer;
begin
  if v_user is null then
    return jsonb_build_object('ok', false, 'error', 'not_logged_in');
  end if;

  select * into v_quest from public.quests where code = p_code and is_active;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'unknown_quest');
  end if;

  if v_quest.kind = 'per_event' then
    -- イベント会場でのチェックイン: 開催日に、会場から300m以内にいること
    select * into v_event from public.events
      where id = p_event_id and status = 'published';
    if not found or v_event.latitude is null then
      return jsonb_build_object('ok', false, 'error', 'unknown_event');
    end if;
    if v_today < v_event.starts_on or v_today > coalesce(v_event.ends_on, v_event.starts_on) then
      return jsonb_build_object('ok', false, 'error', 'not_event_day');
    end if;
    if p_lat is null or p_lng is null then
      return jsonb_build_object('ok', false, 'error', 'location_required');
    end if;
    v_distance := 6371000 * 2 * asin(sqrt(
      power(sin(radians(p_lat - v_event.latitude) / 2), 2)
      + cos(radians(v_event.latitude)) * cos(radians(p_lat))
        * power(sin(radians(p_lng - v_event.longitude) / 2), 2)
    ));
    if v_distance > 300 then
      return jsonb_build_object('ok', false, 'error', 'too_far', 'distance', round(v_distance));
    end if;
  elsif p_event_id is not null then
    return jsonb_build_object('ok', false, 'error', 'bad_request');
  end if;

  begin
    insert into public.quest_claims (user_id, quest_code, claimed_on, event_id, reward)
    values (v_user, p_code, v_today, case when v_quest.kind = 'per_event' then p_event_id end, v_quest.reward);
  exception when unique_violation then
    return jsonb_build_object('ok', false, 'error', 'already_claimed');
  end;

  update public.profiles set points = points + v_quest.reward
    where id = v_user
    returning points into v_points;

  insert into public.point_history (user_id, amount, type, description)
  values (v_user, v_quest.reward, 'earn', 'クエスト達成: ' || v_quest.title);

  return jsonb_build_object('ok', true, 'reward', v_quest.reward, 'points', v_points);
end;
$$;

revoke all on function private.claim_quest_impl(text, uuid, double precision, double precision) from public, anon;
grant execute on function private.claim_quest_impl(text, uuid, double precision, double precision) to authenticated;

-- アプリから呼ぶ入口（POST /rest/v1/rpc/claim_quest）
create or replace function public.claim_quest(
  p_code text,
  p_event_id uuid default null,
  p_lat double precision default null,
  p_lng double precision default null
)
returns jsonb
language sql
security invoker
set search_path = ''
as $$
  select private.claim_quest_impl(p_code, p_event_id, p_lat, p_lng);
$$;

revoke all on function public.claim_quest(text, uuid, double precision, double precision) from public, anon;
grant execute on function public.claim_quest(text, uuid, double precision, double precision) to authenticated;

insert into public.quests (code, title, description, reward, kind, sort_order) values
  ('daily_hello', '今日のあいさつ', 'アプリを開いて、今日のコインを受け取ろう', 10, 'daily', 1),
  ('daily_event', '今日のイベントをチェック', 'イベントの詳細を1つ見てみよう', 5, 'daily', 2),
  ('daily_shop', '気になるお店をさがす', '「食べる」の地図でお店を1つ見てみよう', 5, 'daily', 3),
  ('event_checkin', 'イベントに行ってみよう', '開催日にイベント会場でチェックインすると大きくもらえる', 50, 'per_event', 4);
