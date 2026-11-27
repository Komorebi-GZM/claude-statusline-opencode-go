#!/usr/bin/env bash
# opencode-go-statusline — Claude Code status line
# Shows: model, context window usage, prompt-cache health, and OpenCode Go quota
# (rolling / weekly / monthly) pulled from the OpenCode Go usage endpoint.
#
# Reads Claude Code's status line JSON on stdin.
# https://code.claude.com/docs/en/statusline

set -f

VERSION="1.0.0"

# ---------------------------------------------------------------- settings ----
CONF_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$CONF_DIR/settings.json"

cfg() { jq -r "$1 // empty" "$SETTINGS" 2>/dev/null; }

BASE="${OPENCODE_GO_BASE_URL:-}"
[ -z "$BASE" ] && BASE=$(cfg '.env.ANTHROPIC_BASE_URL')
[ -z "$BASE" ] && BASE="https://opencode.ai/zen/go"

KEY="${OPENCODE_GO_API_KEY:-}"
[ -z "$KEY" ] && KEY=$(cfg '.env.ANTHROPIC_API_KEY')

CACHE_TTL="${STATUSLINE_CACHE_TTL:-60}"

# ------------------------------------------------------------------ labels ----
case "${STATUSLINE_LANG:-${LANG:-en}}" in
  zh*) L_CTX="上下文"; L_CACHE="缓存"; L_QUOTA="额度"
       L_ROLL="窗口"; L_WEEK="周"; L_MONTH="月"; L_NA="—" ;;
  *)   L_CTX="ctx"; L_CACHE="cache"; L_QUOTA="quota"
       L_ROLL="roll"; L_WEEK="week"; L_MONTH="month"; L_NA="n/a" ;;
esac

# ------------------------------------------------------------------ colors ----
if [ -n "${NO_COLOR:-}" ] || [ "${TERM:-}" = "dumb" ]; then
  C_DIM=""; C_RST=""; C_OK=""; C_WARN=""; C_BAD=""; C_ACC=""
else
  C_DIM=$'\033[2m'; C_RST=$'\033[0m'
  C_OK=$'\033[32m'; C_WARN=$'\033[33m'; C_BAD=$'\033[31m'; C_ACC=$'\033[36m'
fi

if ! command -v jq >/dev/null 2>&1; then
  printf 'opencode-go-statusline: jq not found (brew install jq / apt install jq)'
  exit 0
fi

input=$(cat)

# -------------------------------------------------------------- read stdin ----
model=$(printf '%s' "$input" | jq -r '.model.display_name // .model.id // "?"' 2>/dev/null)
ctx_pct=$(printf '%s' "$input" | jq -r '.context_window.used_percentage // empty' 2>/dev/null)
ctx_size=$(printf '%s' "$input" | jq -r '.context_window.context_window_size // empty' 2>/dev/null)
cwd=$(printf '%s' "$input" | jq -r '.workspace.current_dir // .cwd // empty' 2>/dev/null)
caching=$(printf '%s' "$input" | jq -r 'if .prompt_cache.caching_observed == true then "1" else "" end' 2>/dev/null)
hit=$(printf '%s' "$input" | jq -r '.prompt_cache.hit_ratio // empty' 2>/dev/null)
warm=$(printf '%s' "$input" | jq -r 'if .prompt_cache.warm == true then "1" else "0" end' 2>/dev/null)

# ---------------------------------------------------------------- helpers ----
bar() { # $1 = percent -> 8-cell bar
  local p=${1:-0} n i out=""
  (( p < 0 )) && p=0
  (( p > 100 )) && p=100
  n=$(( (p * 8 + 50) / 100 ))
  for ((i = 0; i < 8; i++)); do
    if (( i < n )); then out+="▰"; else out+="▱"; fi
  done
  printf '%s' "$out"
}

color_for() { # $1 = percent used
  local p=${1:-0}
  if (( p >= 85 )); then printf '%s' "$C_BAD"
  elif (( p >= 60 )); then printf '%s' "$C_WARN"
  else printf '%s' "$C_OK"; fi
}

human_size() { # $1 = token count
  local s=${1:-0}
  if (( s >= 1000000 )); then printf '%dM' $(( s / 1000000 ))
  elif (( s >= 1000 )); then printf '%dk' $(( s / 1000 ))
  else printf '%d' "$s"; fi
}

int_of() { # prints leading integer of "18.4" -> 18 ; empty -> 0
  local v="${1:-}"
  v="${v%%.*}"
  [ -z "$v" ] && v=0
  printf '%s' "$v"
}

# ------------------------------------------------------------ quota source ----
# Priority: STATUSLINE_QUOTA_JSON (tests/offline) -> OpenCode Go endpoint.
usage_json=""
case "$BASE" in
  *opencode.ai*)
    if [ -n "${STATUSLINE_QUOTA_JSON:-}" ]; then
      usage_json="$STATUSLINE_QUOTA_JSON"
    elif [ -z "${STATUSLINE_NO_NETWORK:-}" ] && [ -n "$KEY" ] && command -v curl >/dev/null 2>&1; then
      CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/opencode-go-statusline"
      mkdir -p "$CACHE_DIR" 2>/dev/null || CACHE_DIR="${TMPDIR:-/tmp}"
      CACHE_FILE="$CACHE_DIR/quota-$(printf '%s' "$KEY" | { md5 -q 2>/dev/null || md5sum 2>/dev/null | cut -d' ' -f1; })"

      fetch_usage() { # never blocks the status line
        local body
        body=$(curl -sS --max-time 6 "$BASE/v1/usage" -H "Authorization: Bearer $KEY" 2>/dev/null)
        if printf '%s' "$body" | jq -e '.usage.rolling.percent' >/dev/null 2>&1; then
          printf '%s' "$body" > "$CACHE_FILE.tmp.$$" 2>/dev/null && mv -f "$CACHE_FILE.tmp.$$" "$CACHE_FILE" 2>/dev/null
        fi
      }

      stale=1
      if [ -f "$CACHE_FILE" ]; then
        usage_json=$(cat "$CACHE_FILE" 2>/dev/null)
        age=$(( $(date +%s) - $(stat -f %m "$CACHE_FILE" 2>/dev/null || stat -c %Y "$CACHE_FILE" 2>/dev/null || echo 0) ))
        (( age < CACHE_TTL )) && stale=0
      fi
      if [ -n "$usage_json" ]; then
        (( stale )) && { ( fetch_usage & ) >/dev/null 2>&1; }
      else
        usage_json=$(curl -sS --max-time 3 "$BASE/v1/usage" -H "Authorization: Bearer $KEY" 2>/dev/null)
        if printf '%s' "$usage_json" | jq -e '.usage.rolling.percent' >/dev/null 2>&1; then
          printf '%s' "$usage_json" > "$CACHE_FILE" 2>/dev/null
        else
          usage_json=""
        fi
      fi
    fi
    ;;
esac

# Fallback: official Claude.ai subscription limits arrive on stdin.
if [ -z "$usage_json" ]; then
  fh=$(printf '%s' "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty' 2>/dev/null)
  sd=$(printf '%s' "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty' 2>/dev/null)
  if [ -n "$fh" ] || [ -n "$sd" ]; then
    usage_json=$(jq -nc --arg f "${fh:-}" --arg s "${sd:-}" \
      '{usage:{rolling:{percent:($f|tonumber? // null)},weekly:{percent:($s|tonumber? // null)}}}' 2>/dev/null)
  fi
fi

# ------------------------------------------------------------------ render ----
out="${C_ACC}◆${C_RST} ${model}"

cache_seg=""
if [ -n "$caching" ] && [ -n "$hit" ]; then
  hp=$(awk "BEGIN{printf \"%d\", $hit*100}" 2>/dev/null)
  [ -z "$hp" ] && hp=0
  cache_seg="  ${C_DIM}${L_CACHE}${C_RST} "
  if [ "$warm" = "1" ]; then
    cache_seg+="$(color_for $(( 100 - hp )))${hp}%${C_RST}"
  else
    cache_seg+="${C_WARN}${hp}%❄${C_RST}"
  fi
fi

if [ -n "$ctx_pct" ]; then
  p=$(int_of "$ctx_pct")
  size_lbl=""
  [ -n "$ctx_size" ] && size_lbl=" ($(human_size "$ctx_size"))"
  out+="  ${C_DIM}${L_CTX}${C_RST} $(color_for "$p")$(bar "$p")${C_RST} ${p}%${size_lbl}${cache_seg}"
fi

if [ -n "$usage_json" ]; then
  seg=""
  for pair in "${L_ROLL}:$(printf '%s' "$usage_json" | jq -r '.usage.rolling.percent // empty' 2>/dev/null)" \
              "${L_WEEK}:$(printf '%s' "$usage_json" | jq -r '.usage.weekly.percent // empty' 2>/dev/null)" \
              "${L_MONTH}:$(printf '%s' "$usage_json" | jq -r '.usage.monthly.percent // empty' 2>/dev/null)"; do
    lbl=${pair%%:*}
    val=${pair#*:}
    [ -z "$val" ] && continue
    v=$(int_of "$val")
    [ -n "$seg" ] && seg+=" ${C_DIM}·${C_RST} "
    seg+="${C_DIM}${lbl}${C_RST} $(color_for "$v")${v}%${C_RST}"
  done
  if [ -n "$seg" ]; then
    out+="  ${C_DIM}${L_QUOTA}${C_RST} ${seg}"
  else
    out+="  ${C_DIM}${L_QUOTA} ${L_NA}${C_RST}"
  fi
else
  out+="  ${C_DIM}${L_QUOTA} ${L_NA}${C_RST}"
fi

if [ -n "$cwd" ]; then
  out+="  ${C_DIM}$(basename "$cwd")${C_RST}"
fi

printf '%s' "$out"
