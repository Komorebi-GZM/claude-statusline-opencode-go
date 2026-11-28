#!/usr/bin/env bash
# Test suite for opencode-go-statusline.
# Exercises every render path with fixtures; no network access required.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SL="$ROOT/scripts/statusline.sh"
pass=0; fail=0

QUOTA='{"usage":{"rolling":{"percent":1},"weekly":{"percent":12},"monthly":{"percent":6}}}'
FULL='{"model":{"display_name":"deepseek-v4.1-flash"},"workspace":{"current_dir":"/tmp/proj"},"context_window":{"context_window_size":1000000,"used_percentage":41.7},"prompt_cache":{"caching_observed":true,"warm":true,"hit_ratio":0.93}}'

check() { # $1 = name, $2 = expected substring, $3 = actual
  if printf '%s' "$3" | grep -qF -- "$2"; then
    printf '  ok   %s\n' "$1"; pass=$((pass+1))
  else
    printf '  FAIL %s\n       expected: %s\n       actual:   %s\n' "$1" "$2" "$3"; fail=$((fail+1))
  fi
}

echo "rendering"

out=$(printf '%s' "$FULL" | STATUSLINE_QUOTA_JSON="$QUOTA" STATUSLINE_LANG=en bash "$SL")
check "model shown"        "deepseek-v4.1-flash" "$out"
check "context percent"    "41% (1M)"            "$out"
check "context bar"        "▰▰▰▱▱▱▱▱"           "$out"
check "cache hit ratio"    "93%"                 "$out"
check "quota 5h window"    "5h 1%"               "$out"
check "quota weekly"       "week 12%"            "$out"
check "quota monthly"      "month 6%"            "$out"
check "project name"       "proj"                "$out"

out=$(printf '%s' "$FULL" | STATUSLINE_QUOTA_JSON="$QUOTA" STATUSLINE_LANG=zh_CN.UTF-8 bash "$SL")
check "zh labels"          "额度"                "$out"
check "zh quota window"    "5h 1%"               "$out"

echo "quota sources"

out=$(printf '%s' "$FULL" | STATUSLINE_NO_NETWORK=1 STATUSLINE_LANG=en bash "$SL")
check "no quota -> n/a"    "quota n/a"           "$out"

out=$(printf '%s' '{"model":{"display_name":"Opus"},"context_window":{"context_window_size":200000,"used_percentage":34},"rate_limits":{"five_hour":{"used_percentage":78},"seven_day":{"used_percentage":41}}}' \
  | STATUSLINE_NO_NETWORK=1 STATUSLINE_LANG=en bash "$SL")
check "official fallback"  "5h 78%"              "$out"
check "official weekly"    "week 41%"            "$out"

out=$(printf '%s' "$FULL" | STATUSLINE_QUOTA_JSON='{"usage":{"rolling":{"percent":0,"status":"ok"},"weekly":{"percent":100,"status":"rate-limited"},"monthly":{"percent":7,"status":"ok"}}}' STATUSLINE_LANG=en bash "$SL")
check "rate-limited marker" "100%⛔"             "$out"

echo "edge cases"

out=$(printf '%s' '{"model":{"display_name":"m"},"context_window":{"context_window_size":1000000,"used_percentage":null}}' \
  | STATUSLINE_QUOTA_JSON="$QUOTA" bash "$SL")
check "null context omits segment" "ctx" "$(printf '%s' "$out" | grep -c 'ctx' | sed 's/^0$/ctx-absent/')"

out=$(printf '%s' '{"model":{"display_name":"m"},"context_window":{"context_window_size":1000000,"used_percentage":96}}' \
  | STATUSLINE_QUOTA_JSON="$QUOTA" bash "$SL")
check "near-limit clamps bar" "▰▰▰▰▰▰▰▰"        "$out"

out=$(printf '%s' "$FULL" | STATUSLINE_QUOTA_JSON="$QUOTA" NO_COLOR=1 bash "$SL")
if printf '%s' "$out" | grep -q $'\033'; then
  printf '  FAIL NO_COLOR still emits escapes\n'; fail=$((fail+1))
else
  printf '  ok   NO_COLOR strips escapes\n'; pass=$((pass+1))
fi

out=$(printf 'not json' | STATUSLINE_NO_NETWORK=1 bash "$SL")
if [ -n "$out" ]; then
  printf '  ok   malformed stdin does not crash\n'; pass=$((pass+1))
else
  printf '  FAIL malformed stdin produced no output\n'; fail=$((fail+1))
fi

echo
printf '%s passed, %s failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
