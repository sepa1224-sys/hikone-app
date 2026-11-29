-- イベントの自動収集（Edge Function collect-events を毎朝実行）

create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;

-- 重複防止と出どころの記録
alter table public.events add column external_key text;
alter table public.events add column collected_by text not null default 'manual'
  check (collected_by in ('manual', 'ai'));
alter table public.events add column last_seen_at timestamptz;
create unique index events_external_key_idx on public.events (external_key);

-- 手入力済みのイベントにも同じ規則のキーを付ける（開始日 + 空白・記号を除いた題名）
update public.events
  set external_key = starts_on::text || ':' || regexp_replace(lower(title), '[\s　「」『』（）()・:：!！?？、。,.〜~\-―]', '', 'g')
  where external_key is null;

-- 情報元のページ（ここに足せば翌朝から読みにいく）
create table private.event_sources (
  id bigint generated always as identity primary key,
  name text not null,
  url text not null unique,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

insert into private.event_sources (name, url) values
  ('ひこね市文化プラザ', 'https://www.bunpla.jp/event/'),
  ('ひこにゃん出陣スケジュール', 'https://hikonyanfan.net/'),
  ('彦根城博物館', 'https://hikone-castle-museum.jp/schedule/'),
  ('びわこビジターズビューロー（彦根市）', 'https://www.biwako-visitors.jp/event/?cities=501');

-- 実行の記録（件数・エラー・AIの使用量）
create table private.event_collect_runs (
  id bigint generated always as identity primary key,
  source_url text not null,
  started_at timestamptz not null default now(),
  found integer,
  inserted integer,
  input_tokens integer,
  output_tokens integer,
  error text
);

-- 呼び出し用の合言葉（ランダム生成。値は Vault の中だけにある）と関数の URL
select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'collect_events_secret',
  'collect-events Edge Function を呼ぶための合言葉');
select vault.create_secret('https://sudyxmfdytjnjutmoxzi.supabase.co', 'project_url');

-- 毎朝 5:00（日本時間）= 20:00 UTC
select cron.schedule(
  'collect-events-daily',
  '0 20 * * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
           || '/functions/v1/collect-events',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-collect-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'collect_events_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 300000
  );
  $$
);
