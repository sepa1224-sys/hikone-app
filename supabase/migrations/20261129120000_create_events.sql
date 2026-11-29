-- イベント（今日・今週どこで何をやっているか）
create table public.events (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  summary text,
  category text not null default 'その他'
    check (category in ('お祭り・行事', '展示・文化', '音楽・公演', '体験・学び', 'スポーツ', '交流', 'その他')),
  starts_on date not null,
  ends_on date,
  time_text text,
  venue_name text,
  address text,
  latitude double precision,
  longitude double precision,
  is_free boolean,
  price_text text,
  source_name text,
  source_url text,
  status text not null default 'published' check (status in ('draft', 'published', 'cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint events_dates_check check (ends_on is null or ends_on >= starts_on)
);

create index events_dates_idx on public.events (starts_on, ends_on);

create trigger events_set_updated_at
  before update on public.events
  for each row execute function private.set_updated_at();

alter table public.events enable row level security;

create policy "公開中のイベントは誰でも見られる"
  on public.events for select
  to anon, authenticated
  using (status <> 'draft');

revoke all on public.events from anon, authenticated;
grant select on public.events to anon, authenticated;
-- イベントの登録・更新は当面ダッシュボード（管理者）から行う
