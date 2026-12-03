#!/usr/bin/env bash
# PR を作った直後、または push した直後に「solo-pr-flow の判定に入る」を返す。
# PostToolUse の stdout は Claude に見えないので、additionalContext で返す。
set -uo pipefail
# 入力 JSON は標準入力で python に渡す。引数で渡すと 128KiB 超で「Argument list too long」になり、フックが無言で死ぬ。
# スクリプト本体は fd 3 のヒアドキュメントで渡し、標準入力は入力 JSON のまま残す。
python3 /dev/fd/3 3<<'PY'
import json, re, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
tool = d.get("tool_name", "")
cmd = str(d.get("tool_input", {}).get("command", ""))
hit = ("create_pull_request" in tool) or (tool == "Bash" and re.search(r"\bgh pr create\b|\bgit push\b", cmd))
if not hit:
    sys.exit(0)
msg = ("PR を作った、または push した。solo-pr-flow の判定に入る。"
       "マージの前に「出す前の確認」（precheck の記録と、❔ へのユーザーの返事）があることを確かめる。無ければ ❔ を出して待つ。"
       "止まるなら条件名を挙げる。PR を作ったら同じターンで subscribe_pr_activity で購読し、Actions の完了の通知が来るまでマージの ❔ を出さない（actions-watch）。")
print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext": msg}}, ensure_ascii=False))
PY
