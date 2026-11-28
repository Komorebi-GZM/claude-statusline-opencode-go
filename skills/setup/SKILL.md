---
name: setup
description: Install, repair, or remove the opencode-go-statusline. Use when the user wants their OpenCode Go quota, context usage, or prompt-cache health shown in the Claude Code status line, says the status line is blank or wrong while running on opencode.ai/zen/go, or wants to uninstall it.
argument-hint: "[install|repair|uninstall]"
allowed-tools: Bash, Read, AskUserQuestion
---

Wire `opencode-go-statusline` into the user's Claude Code `settings.json`. The status line
shows context-window usage, prompt-cache health, and the **OpenCode Go subscription quota**
(rolling / weekly / monthly) read from the OpenCode Go usage endpoint.

Run the steps below in order and stop at the first failure instead of guessing.
The user asked for: `$ARGUMENTS` (empty means install).

## Step 1 — Preflight

Resolve the plugin root and check dependencies. `${CLAUDE_PLUGIN_ROOT}` is set when this
skill runs from an installed plugin; fall back to the newest cached copy if it is empty.

```bash
PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-}"
if [ -z "$PLUGIN_ROOT" ] || [ ! -f "$PLUGIN_ROOT/scripts/statusline.sh" ]; then
  CONF_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  PLUGIN_ROOT=$(ls -d "$CONF_DIR"/plugins/cache/*/opencode-go-statusline/*/ 2>/dev/null | sort -V | tail -1)
fi
CONF_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
printf 'plugin_root=%s\nconf_dir=%s\n' "${PLUGIN_ROOT:-MISSING}" "$CONF_DIR"
[ -f "${PLUGIN_ROOT:-/nonexistent}/scripts/statusline.sh" ] || echo "MISSING statusline.sh"
command -v jq   >/dev/null 2>&1 || echo "MISSING jq"
command -v curl >/dev/null 2>&1 || echo "MISSING curl"
```

If `jq` is missing, give the install command for the user's platform and stop:

- macOS: `brew install jq`
- Debian/Ubuntu: `sudo apt install jq`
- Windows: use Git Bash with jq installed, or `winget install jqlang.jq`

If `MISSING statusline.sh` is printed, the plugin is not on disk — tell the user to
reinstall it with `/plugin install opencode-go-statusline@opencode-go-statusline`.

## Step 2 — Respect an existing status line

Only one status line can be active. Inspect the current setting:

```bash
jq -r '.statusLine // "none"' "$CONF_DIR/settings.json" 2>/dev/null || echo "unreadable"
```

- Points at `statusline-opencode-go.sh` → continue (this is a repair or re-run).
- `"none"` or absent → continue.
- Anything else → ask with AskUserQuestion whether to replace it, and stop if they decline.
  Mention that the previous value is backed up in the next step and can be restored.

## Step 3 — Install the script to a stable path

Copying the script out of the versioned plugin cache keeps the status line working when
the plugin is upgraded or old versions are pruned.

```bash
install -m 755 "$PLUGIN_ROOT/scripts/statusline.sh" "$CONF_DIR/statusline-opencode-go.sh"
```

## Step 4 — Write the setting (back up first)

```bash
cp "$CONF_DIR/settings.json" "$CONF_DIR/settings.json.bak.$(date +%Y%m%d-%H%M%S)"
jq --arg cmd "bash $CONF_DIR/statusline-opencode-go.sh" \
   '.statusLine = {type:"command", command:$cmd}' \
   "$CONF_DIR/settings.json" > /tmp/ocg-settings.json \
  && jq -e .statusLine /tmp/ocg-settings.json >/dev/null \
  && chmod 600 /tmp/ocg-settings.json \
  && mv /tmp/ocg-settings.json "$CONF_DIR/settings.json"
```

`statusLine` **must** be `{"type":"command","command":"..."}`. Both keys are required by
the settings schema. An empty object `{}` makes Claude Code reject the *entire*
`settings.json` — the warning is "These settings files did not load" — which silently
disables plugins, hooks, permissions and `env`. Never write `{}`.

## Step 5 — Verify

```bash
printf '%s' '{"model":{"display_name":"smoke-test"},"workspace":{"current_dir":"'"$PWD"'"},"context_window":{"context_window_size":1000000,"used_percentage":12.5}}' \
  | bash "$CONF_DIR/statusline-opencode-go.sh"
printf '\n'
```

Expected: one line starting with `◆ smoke-test` that contains `ctx` and `12% (1M)`.

Then check the quota source resolves (skip if the user is not on OpenCode Go):

```bash
BASE=$(jq -r '.env.ANTHROPIC_BASE_URL // empty' "$CONF_DIR/settings.json" 2>/dev/null)
KEY=$(jq -r '.env.ANTHROPIC_API_KEY // empty' "$CONF_DIR/settings.json" 2>/dev/null)
printf 'base=%s key=%s\n' "${BASE:-unset}" "$([ -n "$KEY" ] && echo set || echo unset)"
curl -sS --max-time 8 "https://opencode.ai/inference/go/v1/usage" -H "Authorization: Bearer $KEY" | head -c 300
```

- `{"usage":{"rolling":...` → real quota numbers will render.
- `401` → key or plan problem; quota will show `n/a`, context and cache still work.
- `404` → the documented endpoint moved; report it rather than editing the script. The
  script also falls back to `${BASE%/}/v1/usage`, so check that one before concluding.

## Step 6 — Uninstall (only when `$ARGUMENTS` says uninstall)

Back up, then drop just the key — do not rewrite the whole file by hand:

```bash
cp "$CONF_DIR/settings.json" "$CONF_DIR/settings.json.bak.$(date +%Y%m%d-%H%M%S)"
jq 'del(.statusLine)' "$CONF_DIR/settings.json" > /tmp/ocg-settings.json \
  && chmod 600 /tmp/ocg-settings.json \
  && mv /tmp/ocg-settings.json "$CONF_DIR/settings.json"
```

Leave `statusline-opencode-go.sh` in place unless the user also wants it removed.

## Step 7 — Report

Tell the user:

1. The status line is active for **new** sessions; restart any session already running.
2. Segment meanings: model, `ctx` bar + percent + window size, `cache` hit ratio
   (`❄` = cache went cold), `quota` rolling / weekly / monthly.
3. Where things live: setting in `$CONF_DIR/settings.json`, script at
   `$CONF_DIR/statusline-opencode-go.sh`, previous settings backed up next to it.
4. Re-run this skill after upgrading the plugin — the script is copied, not linked.
5. How to undo: `/opencode-go-statusline:setup uninstall`, or restore the backup.
