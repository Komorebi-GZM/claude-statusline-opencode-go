# opencode-go-statusline

[![test](https://github.com/Komorebi-GZM/claude-statusline-opencode-go/actions/workflows/test.yml/badge.svg)](https://github.com/Komorebi-GZM/claude-statusline-opencode-go/actions/workflows/test.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Claude Code 2.x](https://img.shields.io/badge/Claude%20Code-2.x-6b4fbb)

A Claude Code status line for people running Claude Code on an **OpenCode Go subscription**.

It puts your real subscription quota on screen — the same numbers the OpenCode console
shows — next to context-window usage and prompt-cache health, on one line above the input
box.

```
◆ deepseek-v4.1-flash  ctx ▰▰▰▱▱▱▱▱ 41% (1M)  cache 93%  quota 5h 1% · week 12% · month 6%  my-project
```

> ## ⚠️ This plugin is for OpenCode Go (`opencode.ai/zen/go`)
>
> Quota comes from the **documented** OpenCode Go usage endpoint:
>
> ```bash
> curl https://opencode.ai/inference/go/v1/usage -H "Authorization: Bearer <token>"
> ```
>
> ```json
> {"usage":{
>   "rolling":{"status":"ok","percent":30,"resetsAt":"2026-11-21T15:00:00.000Z"},
>   "weekly":{"status":"rate-limited","percent":100,"resetsAt":"2026-11-23T00:00:00.000Z"},
>   "monthly":{"status":"ok","percent":50,"resetsAt":"2026-12-01T00:00:00.000Z"}}}
> ```
>
> See [opencode.ai/docs/go](https://opencode.ai/docs/go/) → *“You can track your current
> usage in the console, or with the usage endpoint.”*
>
> That data **does not exist** in Claude Code's built-in `rate_limits` for third-party
> endpoints — Claude only fills `rate_limits` for Claude.ai subscribers, which is why
> general-purpose status line plugins show no quota at all when you point Claude Code at
> OpenCode Go.
>
> If you are on a Claude.ai Pro/Max subscription instead, you do not need this plugin:
> any status line that reads `rate_limits` already works. This one degrades gracefully
> (see [Compatibility](#compatibility)) but its reason for existing is OpenCode Go.

## What it shows

| Segment | Meaning |
|---|---|
| `◆ deepseek-v4.1-flash` | Model display name from Claude Code |
| `ctx ▰▰▰▱▱▱▱▱ 41% (1M)` | Context window used, with bar, percentage and window size |
| `cache 93%` | Prompt-cache hit ratio. `❄` means the cache went cold |
| `quota 5h 1% · week 12% · month 6%` | OpenCode Go quota used, per limit |
| `my-project` | Basename of the current directory |

Colors follow usage: green under 60%, yellow at 60–84%, red at 85%+. A meter whose
`status` is `rate-limited` renders red with `⛔` even if its percentage is not at 100 yet.
Cache hit ratio is inverted — a low ratio is the warning. If quota cannot be read, the
segment shows `n/a` and the rest of the line keeps working.

### What the three meters mean

Straight from the OpenCode Go docs, because the names are less obvious than they look:

- `5h` (`rolling` in the API) — a **five-hour window** that starts on your first request
  and is capped at 20% of your monthly allowance.
- `week` — a weekly cap at 50% of the monthly allowance; **resets Monday 00:00 UTC**.
- `month` — the monthly allowance itself; resets when your paid period renews.

Switching models draws from the same allowance, so the percentages are plans-wide, not
per-model.

## Install

Requires `jq` and `curl` (`brew install jq`, `sudo apt install jq`). macOS and Linux are
supported; on Windows use Git Bash.

### As a Claude Code plugin

Inside a Claude Code session:

```
/plugin marketplace add Komorebi-GZM/claude-statusline-opencode-go
/plugin install opencode-go-statusline@opencode-go-statusline
/reload-plugins
```

Then wire up the status line:

```
/opencode-go-statusline:setup
```

The setup skill copies the script to `~/.claude/statusline-opencode-go.sh`, backs up
`settings.json`, writes the `statusLine` setting, and verifies the result. It asks before
replacing a status line you already have, since only one can be active.

Pass an argument to change what it does: `/opencode-go-statusline:setup repair` re-copies
the script after a plugin upgrade, `/opencode-go-statusline:setup uninstall` removes the
setting.

From a terminal instead of a session:

```bash
claude plugin marketplace add Komorebi-GZM/claude-statusline-opencode-go
claude plugin install opencode-go-statusline@opencode-go-statusline
```

### Manual (no plugin manager)

```bash
curl -fsSL https://raw.githubusercontent.com/Komorebi-GZM/claude-statusline-opencode-go/main/scripts/statusline.sh \
  -o ~/.claude/statusline-opencode-go.sh
chmod +x ~/.claude/statusline-opencode-go.sh
```

Then add to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "bash ~/.claude/statusline-opencode-go.sh"
  }
}
```

`type` and `command` are both required. An empty `statusLine: {}` makes Claude Code reject
the whole settings file — see [Troubleshooting](#troubleshooting).

## Configuration

Everything is optional; by default the script reuses the endpoint and key Claude Code is
already using.

| Variable | Default | Purpose |
|---|---|---|
| `OPENCODE_GO_API_KEY` | `env.ANTHROPIC_API_KEY` from settings | Key used for the usage call |
| `OPENCODE_GO_BASE_URL` | `env.ANTHROPIC_BASE_URL`, else `https://opencode.ai/zen/go` | Endpoint Claude Code talks to |
| `STATUSLINE_CACHE_TTL` | `60` | Seconds between quota refreshes |
| `STATUSLINE_LANG` | from `$LANG` | `zh*` renders Chinese labels, anything else English |
| `NO_COLOR` | unset | Set to any value to disable ANSI colors |
| `STATUSLINE_NO_NETWORK` | unset | Set to skip the quota call entirely (offline use) |
| `STATUSLINE_QUOTA_JSON` | unset | Inject a quota payload instead of calling the API (tests) |

## How it works

1. Claude Code pipes a JSON payload about the session into the script on stdin
   ([docs](https://code.claude.com/docs/en/statusline)). Context and cache numbers come
   from there and are always local.
2. For quota, the script calls the documented endpoint
   `https://opencode.ai/inference/go/v1/usage` with `Authorization: Bearer <key>`. If that
   host is unreachable it falls back to `{base}/v1/usage` on the gateway Claude Code is
   configured against — both return the same payload today.
3. The response is cached for `STATUSLINE_CACHE_TTL` seconds in
   `${XDG_CACHE_HOME:-~/.cache}/opencode-go-statusline/`. A stale cache renders
   immediately and refreshes in the background, so the status line never blocks your
   typing on a network round trip (typical warm render: under 100 ms).
4. If the base URL is not an `opencode.ai` host, the usage call is skipped entirely — no
   pointless 404s against Anthropic.

### Compatibility

- **OpenCode Go** — full support, including quota.
- **Claude.ai Pro/Max subscription** — quota falls back to the `rate_limits` that Claude
  Code provides on stdin, so you get the 5-hour and weekly percentages. Monthly is not
  reported there and is omitted.
- **Other third-party endpoints** — context and cache work; quota shows `n/a`.

## Troubleshooting

**Quota shows `n/a`**

Check the endpoint by hand, with a key from your OpenCode console:

```bash
curl -sS https://opencode.ai/inference/go/v1/usage -H "Authorization: Bearer $KEY"
```

A `401` means the key is wrong or the plan does not cover Go; `404`/`5xx` means try again
later, or report it.

**Nothing renders at all**

Run the script by hand with a fake payload and see what it says:

```bash
printf '%s' '{"model":{"display_name":"t"},"context_window":{"used_percentage":10,"context_window_size":1000000}}' \
  | bash ~/.claude/statusline-opencode-go.sh; echo
```

**Status line vanished and plugins went `disabled`**

Claude Code validates `settings.json` as a whole. If any field violates the schema, the
entire file is rejected with a warning like:

```
These settings files did not load, so nothing in them is in effect, including hooks and permission rules:
  /Users/you/.claude/settings.json (statusLine.type): Invalid value. Expected one of: "command"
```

An empty `statusLine: {}` is the usual culprit. Run `jq . ~/.claude/settings.json` to make
sure it parses, and confirm `statusLine` has both `type` and `command`. Also note that
`claude plugin list` reports such plugins as `disabled` **without** repeating the reason —
the warning only appears when a session starts.

## Privacy

The script reads your API key from `~/.claude/settings.json` (or an env var) and sends it
only to OpenCode, over the same host Claude Code already uses. There is no telemetry, no
third-party request, and the key is never printed. The only local state is the cached
quota JSON in your cache directory.

## Disclaimer

Unofficial community project. Not affiliated with Anthropic or OpenCode. It only reads a
documented endpoint; OpenCode notes in their own docs that usage limits and modelling may
change, so treat the numbers as informative rather than authoritative — the console
remains the source of truth. If the endpoint moves, quota falls back to `n/a` and nothing
else breaks.

## License

[MIT](LICENSE)
