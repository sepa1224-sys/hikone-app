#!/usr/bin/env bash
# Claude の API キーを Supabase（Edge Function の秘密情報）に登録する。
# キーは画面に表示されず、シェルの履歴にも残らない。
#
# 使い方:  bash scripts/set_anthropic_key.sh
set -euo pipefail

PROJECT_REF="sudyxmfdytjnjutmoxzi"
SUPABASE=(npx -y supabase@latest)

echo "== Supabase へのログインを確認しています =="
if ! "${SUPABASE[@]}" projects list >/dev/null 2>&1; then
  echo "ログインが必要です。ブラウザが開くので、Supabase にログインしてください。"
  "${SUPABASE[@]}" login
fi

echo
echo "Claude の API キーを貼り付けて Enter を押してください（画面には表示されません）。"
read -rs -p "APIキー: " API_KEY
echo
if [[ "$API_KEY" != sk-ant-* ]]; then
  echo "キーの形が違うようです（sk-ant- で始まるはずです）。中止しました。" >&2
  exit 1
fi

echo
echo "使うモデルを選んでください。"
echo "  1) Claude Opus 5.5  … 最上位（目安 月12ドル前後）"
echo "  2) Claude Haiku 5.5 … 安い（目安 月0.3ドル前後）"
read -r -p "番号 [1/2]（Enterで1）: " CHOICE

# キーは一時ファイル経由で渡す（コマンドの引数に載せない）。終了時に必ず消す。
TMP_ENV="$(mktemp)"
chmod 600 "$TMP_ENV"
trap 'rm -f "$TMP_ENV"' EXIT
printf 'ANTHROPIC_API_KEY=%s\n' "$API_KEY" >"$TMP_ENV"
if [[ "$CHOICE" == "2" ]]; then
  printf 'EVENT_MODEL=claude-haiku-5-5\n' >>"$TMP_ENV"
fi
unset API_KEY

"${SUPABASE[@]}" secrets set --env-file "$TMP_ENV" --remote="$PROJECT_REF"

if [[ "$CHOICE" != "2" ]]; then
  # 以前 Haiku を選んでいた場合に備えて、既定（Opus）に戻す
  "${SUPABASE[@]}" secrets unset EVENT_MODEL --yes --remote="$PROJECT_REF" >/dev/null 2>&1 || true
fi

echo
echo "== 登録済みの秘密情報（名前だけ表示） =="
"${SUPABASE[@]}" secrets list --remote="$PROJECT_REF"
echo
echo "完了しました。Claude Code に「登録した」と伝えてください。"
