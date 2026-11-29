// イベントの自動収集
//
// 毎朝 pg_cron から呼ばれ（supabase/migrations/20261129150000_event_auto_collect.sql）、
// private.event_sources のページを読んで、Claude で彦根市内のイベントを取り出し、
// 新しいものだけを public.events に登録する。
//
// 必要な秘密情報（Supabase の Edge Function Secrets に登録）:
//   ANTHROPIC_API_KEY  … Claude API のキー
// 任意:
//   EVENT_MODEL        … 使うモデル（既定: claude-opus-5-5）
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import Anthropic from "npm:@anthropic-ai/sdk";
import postgres from "https://deno.land/x/postgresjs@v3.4.5/mod.js";

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!);
const MODEL = Deno.env.get("EVENT_MODEL") ?? "claude-opus-5-5";
const USER_AGENT = "hikone-kurashi-app/0.1 (event collector)";
const MAX_PAGE_CHARS = 60_000;

const CATEGORIES = [
  "お祭り・行事",
  "展示・文化",
  "音楽・公演",
  "体験・学び",
  "スポーツ",
  "交流",
  "その他",
] as const;

// AI に返してもらう形（構造化出力）
const nullableString = { type: ["string", "null"] };
const EVENTS_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["events"],
  properties: {
    events: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: [
          "title", "summary", "category", "starts_on", "ends_on", "time_text",
          "venue_name", "address", "is_free", "price_text", "source_url",
        ],
        properties: {
          title: { type: "string" },
          summary: { type: "string" },
          category: { type: "string", enum: [...CATEGORIES] },
          starts_on: { type: "string", format: "date" },
          ends_on: { anyOf: [{ type: "string", format: "date" }, { type: "null" }] },
          time_text: nullableString,
          venue_name: nullableString,
          address: nullableString,
          is_free: { type: ["boolean", "null"] },
          price_text: nullableString,
          source_url: nullableString,
        },
      },
    },
  },
};

type ExtractedEvent = {
  title: string;
  summary: string;
  category: (typeof CATEGORIES)[number];
  starts_on: string;
  ends_on: string | null;
  time_text: string | null;
  venue_name: string | null;
  address: string | null;
  is_free: boolean | null;
  price_text: string | null;
  source_url: string | null;
};

type Source = { name: string; url: string };

function todayJst(): string {
  return new Date(Date.now() + 9 * 3600_000).toISOString().slice(0, 10);
}

function addDays(iso: string, days: number): string {
  const d = new Date(`${iso}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

/** DB の手入力分と同じ規則で作る重複防止キー */
function externalKey(startsOn: string, title: string): string {
  const norm = title.toLowerCase().replace(/[\s　「」『』（）()・:：!！?？、。,.〜~\-―]/g, "");
  return `${startsOn}:${norm}`;
}

/** HTML を、リンク先を残したプレーンテキストにする */
function htmlToText(html: string, baseUrl: string): string {
  return html
    .replace(/<(script|style|noscript|svg)[\s\S]*?<\/\1>/gi, " ")
    .replace(/<a\b[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi, (_m, href, text) => {
      let abs = href;
      try {
        abs = new URL(href, baseUrl).toString();
      } catch { /* そのまま */ }
      return ` ${text} [${abs}] `;
    })
    .replace(/<(br|\/p|\/div|\/li|\/tr|\/h\d)[^>]*>/gi, "\n")
    .replace(/<[^>]+>/g, " ")
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/[ \t]+/g, " ")
    .replace(/\n\s*\n+/g, "\n")
    .trim();
}

const SYSTEM_PROMPT = `あなたは滋賀県彦根市の地域ポータルアプリのために、Webページからイベント情報を整理する担当です。

ルール:
- 彦根市内で開催されるものだけを取り出す。市外の会場、オンラインのみ、チケット発売や募集だけの告知は除く（参加者募集型の大会などは、開催日があれば含めてよい）。
- 指定された期間に1日でも開催日が重なるものだけを返す。終わったものは返さない。
- 日付は YYYY-MM-DD。ページに年が書かれていない場合は、基準日と曜日の記載から最も自然な年を選ぶ。決められない場合はそのイベントを返さない。
- 1日だけのイベントは ends_on を null にする。
- summary は、ページの文章をそのまま写さず、あなた自身の言葉で 50 文字以内にまとめる。誇張や推測を入れない。
- ページに書かれていない項目は null。会場・料金・時間を推測で埋めない。
- source_url は、そのイベントの個別ページのリンクがページ内（[ ] で示したURL）にあればそれを、なければ null。
- 同じイベントは1件にまとめる。
- イベントが1件もなければ events を空の配列にする。`;

async function extractEvents(source: Source, pageText: string, from: string, to: string) {
  const anthropic = new Anthropic(); // ANTHROPIC_API_KEY を環境変数から読む
  const response = await anthropic.beta.messages.create({
    model: MODEL,
    max_tokens: 16000,
    betas: ["server-side-fallback-2026-07-01"],
    fallbacks: "default",
    output_config: {
      effort: "low",
      format: { type: "json_schema", schema: EVENTS_SCHEMA },
    },
    system: SYSTEM_PROMPT,
    messages: [
      {
        role: "user",
        content:
          `基準日（今日・日本時間）: ${from}\n対象期間: ${from} 〜 ${to}\n` +
          `情報元: ${source.name}（${source.url}）\n\n--- ページの本文 ---\n${pageText}`,
      },
    ],
  } as Anthropic.Beta.MessageCreateParamsNonStreaming);

  if (response.stop_reason === "refusal") {
    throw new Error(`AI が処理を断りました: ${response.stop_details?.category ?? "不明"}`);
  }
  if (response.stop_reason === "max_tokens") {
    throw new Error("AI の出力が長すぎて途中で切れました");
  }
  const text = response.content
    .filter((b) => b.type === "text")
    .map((b) => (b as { text: string }).text)
    .join("");
  const parsed = JSON.parse(text) as { events: ExtractedEvent[] };
  return { events: parsed.events, usage: response.usage };
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** AI の答えをコード側でも確かめる */
function isValid(e: ExtractedEvent, from: string, to: string): boolean {
  if (!e.title?.trim() || !DATE_RE.test(e.starts_on)) return false;
  if (e.ends_on !== null && (!DATE_RE.test(e.ends_on) || e.ends_on < e.starts_on)) return false;
  if (!CATEGORIES.includes(e.category)) return false;
  const last = e.ends_on ?? e.starts_on;
  return last >= from && e.starts_on <= to;
}

function safeUrl(u: string | null, fallback: string): string {
  if (!u) return fallback;
  try {
    const url = new URL(u);
    return url.protocol === "https:" || url.protocol === "http:" ? url.toString() : fallback;
  } catch {
    return fallback;
  }
}

// 会場の位置（すでに登録済みの会場はそれを使い、なければ地図データで調べる）
const venueCache = new Map<string, [number, number] | null>();
let lastGeocodeAt = 0;
let geocodeQueue: Promise<unknown> = Promise.resolve();

/** 並行して呼ばれても、地図データへの問い合わせは1件ずつ順番に行う */
function locate(venue: string | null): Promise<[number, number] | null> {
  const next = geocodeQueue.then(() => locateNow(venue));
  geocodeQueue = next.catch(() => undefined);
  return next;
}

async function locateNow(venue: string | null): Promise<[number, number] | null> {
  if (!venue) return null;
  if (venueCache.has(venue)) return venueCache.get(venue)!;

  const [known] = await sql`
    select latitude, longitude from public.events
    where venue_name = ${venue} and latitude is not null
    limit 1`;
  if (known) {
    const hit: [number, number] = [known.latitude, known.longitude];
    venueCache.set(venue, hit);
    return hit;
  }

  // Nominatim の利用ルール: 1秒に1回まで・User-Agent 必須
  const wait = 1100 - (Date.now() - lastGeocodeAt);
  if (wait > 0) await new Promise((r) => setTimeout(r, wait));
  lastGeocodeAt = Date.now();
  const url = new URL("https://nominatim.openstreetmap.org/search");
  url.search = new URLSearchParams({
    q: `${venue} 彦根市`,
    format: "json",
    limit: "1",
    countrycodes: "jp",
    viewbox: "136.12,35.34,136.36,35.17", // 彦根市のまわりだけ
    bounded: "1",
  }).toString();
  let result: [number, number] | null = null;
  try {
    const res = await fetch(url, { headers: { "User-Agent": USER_AGENT } });
    const data = await res.json();
    if (Array.isArray(data) && data[0]) result = [Number(data[0].lat), Number(data[0].lon)];
  } catch (e) {
    console.warn("位置の検索に失敗:", venue, e);
  }
  venueCache.set(venue, result);
  return result;
}

async function collectFrom(source: Source, from: string, to: string) {
  const [run] = await sql`
    insert into private.event_collect_runs (source_url) values (${source.url}) returning id`;
  try {
    const res = await fetch(source.url, { headers: { "User-Agent": USER_AGENT } });
    if (!res.ok) throw new Error(`ページを取得できませんでした（HTTP ${res.status}）`);
    let text = htmlToText(await res.text(), source.url);
    let note: string | null = null;
    if (text.length > MAX_PAGE_CHARS) {
      note = `本文が長いため先頭 ${MAX_PAGE_CHARS} 文字だけを読みました（全体 ${text.length} 文字）`;
      text = text.slice(0, MAX_PAGE_CHARS);
    }

    const { events, usage } = await extractEvents(source, text, from, to);
    const valid = events.filter((e) => isValid(e, from, to));

    let inserted = 0;
    for (const e of valid) {
      const pos = await locate(e.venue_name);
      const rows = await sql`
        insert into public.events (
          title, summary, category, starts_on, ends_on, time_text, venue_name, address,
          latitude, longitude, is_free, price_text, source_name, source_url,
          external_key, collected_by, last_seen_at
        ) values (
          ${e.title.trim()}, ${e.summary}, ${e.category}, ${e.starts_on}, ${e.ends_on},
          ${e.time_text}, ${e.venue_name}, ${e.address},
          ${pos?.[0] ?? null}, ${pos?.[1] ?? null}, ${e.is_free}, ${e.price_text},
          ${source.name}, ${safeUrl(e.source_url, source.url)},
          ${externalKey(e.starts_on, e.title)}, 'ai', now()
        )
        on conflict (external_key) do update set last_seen_at = now()
        returning (xmax = 0) as is_new`;
      if (rows[0]?.is_new) inserted++;
    }

    await sql`
      update private.event_collect_runs set
        found = ${valid.length}, inserted = ${inserted},
        input_tokens = ${usage.input_tokens}, output_tokens = ${usage.output_tokens},
        error = ${note}
      where id = ${run.id}`;
    return { source: source.name, found: valid.length, inserted };
  } catch (e) {
    const message = e instanceof Error ? e.message : String(e);
    console.error("収集に失敗:", source.url, message);
    await sql`update private.event_collect_runs set error = ${message} where id = ${run.id}`;
    return { source: source.name, error: message };
  }
}

/** 呼び出し元の合言葉を Vault の値と比べる（長さに関係なく同じ時間で比較） */
async function authorized(req: Request): Promise<boolean> {
  const given = req.headers.get("x-collect-secret") ?? "";
  const [row] = await sql`
    select decrypted_secret from vault.decrypted_secrets where name = 'collect_events_secret'`;
  const expected: string = row?.decrypted_secret ?? "";
  if (!expected || given.length !== expected.length) return false;
  let diff = 0;
  for (let i = 0; i < expected.length; i++) diff |= given.charCodeAt(i) ^ expected.charCodeAt(i);
  return diff === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST only", { status: 405 });
  if (!(await authorized(req))) return new Response("forbidden", { status: 403 });
  if (!Deno.env.get("ANTHROPIC_API_KEY")) {
    return new Response(JSON.stringify({ error: "ANTHROPIC_API_KEY が未設定です" }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }

  const from = todayJst();
  const to = addDays(from, 90);
  const sources = await sql<Source[]>`
    select name, url from private.event_sources where is_active order by id`;

  // ページの読み取りと AI は並行、位置検索は順番に（locate 内で間隔を空ける）
  const results = await Promise.all(sources.map((s) => collectFrom(s, from, to)));
  console.log("イベント収集の結果:", JSON.stringify(results));

  return new Response(JSON.stringify({ from, to, model: MODEL, results }), {
    headers: { "Content-Type": "application/json" },
  });
});
