#!/usr/bin/env bash
# 回帰試験: フック入力 JSON が 128KiB を超えてもフックが動くこと。
# 以前は入力 JSON 全体を python3 のコマンドライン引数で渡していたため、
# 128KiB 超の入力で exec が「Argument list too long」になり、フックが無言で機能しなかった。
# 使い方: bash .claude/hooks/test_large_input.sh （リポジトリの根からでも、どこからでも）
set -u
cd "$(dirname "$0")/../.." || exit 1
HOOKS=.claude/hooks
TMP="$(mktemp -d "${TMPDIR:-/tmp}/hook-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fail=0
check() { # 名前 期待する終了コード 実際の終了コード 出力に含まれるべき文字列 実際の出力
    if [ "$2" != "$3" ]; then echo "NG $1: 終了コード $3 (期待 $2)"; fail=1; return; fi
    if [ -n "$4" ] && ! printf '%s' "$5" | grep -qF "$4"; then echo "NG $1: 出力に「$4」が無い"; fail=1; return; fi
    echo "OK $1"
}
python3 - "$TMP" <<'PY'
import json, sys
tmp = sys.argv[1]
pad = "x" * 200000  # 128KiB を確実に超える大きさ
json.dump({"tool_name": "Bash", "tool_input": {"command": "git push " + pad}},
          open(f"{tmp}/pr.json", "w"))
json.dump({"prompt": "バグを直して " + pad}, open(f"{tmp}/prompt.json", "w"))
json.dump({"hook_event_name": "SessionStart", "pad": pad}, open(f"{tmp}/session.json", "w"))
with open(f"{tmp}/transcript.jsonl", "w", encoding="utf-8") as f:
    f.write(json.dumps({"type": "assistant",
                        "message": {"content": [{"type": "text", "text": "안녕하세요 " + pad}]}},
                       ensure_ascii=False) + "\n")
json.dump({"transcript_path": f"{tmp}/transcript.jsonl", "pad": pad},
          open(f"{tmp}/stop.json", "w"))
PY

out="$(bash $HOOKS/pr-nudge.sh < "$TMP/pr.json" 2>/dev/null)"; rc=$?
check "pr-nudge 大入力で additionalContext を返す" 0 "$rc" "additionalContext" "$out"

out="$(bash $HOOKS/skill-nudge.sh < "$TMP/prompt.json" 2>/dev/null)"; rc=$?
check "skill-nudge 大入力で対応行を返す" 0 "$rc" "場面とスキル" "$out"

out="$(bash $HOOKS/lang-rule.sh < "$TMP/session.json" 2>/dev/null)"; rc=$?
check "lang-rule 大入力でルールを返す" 0 "$rc" "応答の言語" "$out"

out="$(LANG_RULE_STATE="$TMP/state" bash $HOOKS/lang-check.sh < "$TMP/stop.json" 2>&1)"; rc=$?
check "lang-check 大入力でハングルを止める" 2 "$rc" "韓国語が混ざっています" "$out"

# 小さい入力でも今までどおり動くこと
out="$(printf '%s' '{"tool_name":"Bash","tool_input":{"command":"git push"}}' | bash $HOOKS/pr-nudge.sh 2>/dev/null)"; rc=$?
check "pr-nudge 小入力" 0 "$rc" "additionalContext" "$out"
out="$(printf '%s' '{"prompt":"hello"}' | bash $HOOKS/skill-nudge.sh 2>/dev/null)"; rc=$?
check "skill-nudge 小入力（無反応）" 0 "$rc" "" "$out"

if [ "$fail" = 0 ]; then echo "全部通りました"; else echo "落ちた試験があります"; exit 1; fi
