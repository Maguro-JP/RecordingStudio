#!/usr/bin/env bash
# lang-rule.sh の回帰試験（RecordingStudio バグ #4）。
# カウンタファイルが壊れた（数値でない）ときに自己回復せず、
# 間引きが永久に効かず毎ターン全文出力になる欠陥を確かめる。
set -u
HOOK="$(cd "$(dirname "$0")" && pwd)/lang-rule.sh"
STATE="$(mktemp -d)"
trap 'rm -rf "$STATE"' EXIT
export LANG_RULE_STATE="$STATE"
fail=0

run_hook() { # $1 = transcript stem
    printf '{"hook_event_name":"UserPromptSubmit","transcript_path":"/tmp/%s.jsonl"}' "$1" | bash "$HOOK"
}
check() { # $1 = 説明, $2 = 期待, $3 = 実際
    if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "FAIL: $1 (expected=[$2] actual=[$3])"; fail=1; fi
}
has_rule() { case "$1" in *"応答の言語"*) echo yes ;; *) echo no ;; esac }

# 1. 壊れたカウンタ: 1回目は全文を出し、カウンタを 1 に直す（自己回復）。
printf 'abc' > "$STATE/corrupt.n"
out1="$(run_hook corrupt)"
check "corrupt: first run prints rule" "yes" "$(has_rule "$out1")"
check "corrupt: counter repaired to 1" "1" "$(cat "$STATE/corrupt.n")"
# 2回目は間引きが効いて何も出さない。カウンタは 2 に進む。
out2="$(run_hook corrupt)"
check "corrupt: second run throttled" "no" "$(has_rule "$out2")"
check "corrupt: counter advances to 2" "2" "$(cat "$STATE/corrupt.n")"
# 3回目も間引き（永久全文出力にならない）。
out3="$(run_hook corrupt)"
check "corrupt: third run throttled" "no" "$(has_rule "$out3")"

# 2. 小数など数値でない別形式でも回復する。
printf '1.5' > "$STATE/float.n"
out4="$(run_hook float)"
check "float counter: first run prints rule" "yes" "$(has_rule "$out4")"
check "float counter: counter repaired to 1" "1" "$(cat "$STATE/float.n")"
out5="$(run_hook float)"
check "float counter: second run throttled" "no" "$(has_rule "$out5")"

# 3. 正常系: 10ターンに1回だけ出す。
printf '10' > "$STATE/normal.n"
out6="$(run_hook normal)"
check "normal: turn 11 prints rule" "yes" "$(has_rule "$out6")"
out7="$(run_hook normal)"
check "normal: turn 12 throttled" "no" "$(has_rule "$out7")"

# 4. again フラグがあるターンは途中でも出し、フラグを消す。
printf '5' > "$STATE/flagged.n"
touch "$STATE/flagged.again"
out8="$(run_hook flagged)"
check "again flag: prints rule" "yes" "$(has_rule "$out8")"
check "again flag: flag removed" "no" "$([ -e "$STATE/flagged.again" ] && echo yes || echo no)"

# 5. SessionStart は常に出す。
out9="$(printf '{"hook_event_name":"SessionStart"}' | bash "$HOOK")"
check "SessionStart: always prints rule" "yes" "$(has_rule "$out9")"

if [ "$fail" -ne 0 ]; then echo "lang-rule.test.sh: FAILED"; exit 1; fi
echo "lang-rule.test.sh: all passed"
