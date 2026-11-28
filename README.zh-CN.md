# opencode-go-statusline

[![test](https://github.com/Komorebi-GZM/claude-statusline-opencode-go/actions/workflows/test.yml/badge.svg)](https://github.com/Komorebi-GZM/claude-statusline-opencode-go/actions/workflows/test.yml)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Claude Code 2.x](https://img.shields.io/badge/Claude%20Code-2.x-6b4fbb)

给**在 OpenCode Go 订阅上跑 Claude Code** 的人用的状态栏插件。

它把你的真实订阅额度直接显示在输入框上方那一行里 —— 就是 OpenCode 控制台里那些数字 ——
再加上上下文占用和 prompt 缓存健康度。

```
◆ deepseek-v4.1-flash  上下文 ▰▰▰▱▱▱▱▱ 41% (1M)  缓存 93%  额度 5h 1% · 周 12% · 月 6%  my-project
```

> ## ⚠️ 这个插件是给 OpenCode Go（`opencode.ai/zen/go`）用的
>
> 额度来自 OpenCode Go **官方文档化的**用量接口：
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
> 出处：[opencode.ai/docs/go](https://opencode.ai/docs/go/) ——
> *“You can track your current usage in the console, or with the usage endpoint.”*
>
> 这些数据在 Claude Code 自带的 `rate_limits` 里**根本不存在** —— Claude 只对 Claude.ai
> 订阅用户填充 `rate_limits`。所以当你把 Claude Code 指向 OpenCode Go 时，通用状态栏插件
> 一个额度都显示不出来。这就是本插件存在的理由。
>
> 反过来，如果你用的是 Claude.ai Pro/Max 订阅，**不需要**这个插件：任何读 `rate_limits`
> 的状态栏都能用。本插件会降级兼容（见[兼容性](#兼容性)），但没有必要装。

## 显示内容

| 片段 | 含义 |
|---|---|
| `◆ deepseek-v4.1-flash` | Claude Code 传进来的模型名 |
| `上下文 ▰▰▰▱▱▱▱▱ 41% (1M)` | 上下文已用占比、进度条、窗口大小 |
| `缓存 93%` | prompt 缓存命中率；出现 `❄` 表示缓存已冷 |
| `额度 5h 1% · 周 12% · 月 6%` | OpenCode Go 三个限流窗口的已用百分比 |
| `my-project` | 当前目录名 |

颜色按用量走：60% 以下绿、60~84% 黄、85% 以上红。某个窗口 `status` 为 `rate-limited`
时直接标红并带 `⛔`，哪怕百分比还没到 100。缓存命中率反过来 —— 越低越危险。
额度读不到时该片段显示 `n/a`，其余部分照常工作。

### 三个窗口到底是什么

名字不太直观，这里按官方文档说清楚：

- `5h`（接口里叫 `rolling`）—— **五小时窗口**，从你第一次发起请求开始计时，
  上限是月度额度的 20%。
- `周` —— 每周上限是月度额度的 50%，**每周一 00:00 UTC 重置**。
- `月` —— 月度额度本身，随付费周期重置。

切换模型共用同一份额度，所以百分比是整套套餐级别的，不是按模型算。

## 安装

需要 `jq` 和 `curl`（`brew install jq`、`sudo apt install jq`）。支持 macOS / Linux；
Windows 请用 Git Bash。

### 作为 Claude Code 插件安装

在 Claude Code 会话里依次执行：

```
/plugin marketplace add Komorebi-GZM/claude-statusline-opencode-go
/plugin install opencode-go-statusline@opencode-go-statusline
/reload-plugins
```

然后配置状态栏：

```
/opencode-go-statusline:setup
```

setup 会把脚本复制到 `~/.claude/statusline-opencode-go.sh`、备份 `settings.json`、
写入 `statusLine` 设置并做一次冒烟验证。如果检测到你已有别的状态栏，它会先问你再替换
（状态栏同一时间只能有一个）。

带参数可以做别的事：`/opencode-go-statusline:setup repair` 在插件升级后重新复制脚本；
`/opencode-go-statusline:setup uninstall` 移除设置。

不想在会话里敲，也可以用终端：

```bash
claude plugin marketplace add Komorebi-GZM/claude-statusline-opencode-go
claude plugin install opencode-go-statusline@opencode-go-statusline
```

### 手动安装（不用插件管理器）

```bash
curl -fsSL https://raw.githubusercontent.com/Komorebi-GZM/claude-statusline-opencode-go/main/scripts/statusline.sh \
  -o ~/.claude/statusline-opencode-go.sh
chmod +x ~/.claude/statusline-opencode-go.sh
```

然后在 `~/.claude/settings.json` 里加：

```json
{
  "statusLine": {
    "type": "command",
    "command": "bash ~/.claude/statusline-opencode-go.sh"
  }
}
```

`type` 和 `command` 两个都是必填。写成空的 `statusLine: {}` 会导致 Claude Code 把**整份**
`settings.json` 判定为无效 —— 见[疑难排查](#疑难排查)。

## 配置项

全部可选。默认直接复用 Claude Code 正在用的端点和 key。

| 变量 | 默认值 | 作用 |
|---|---|---|
| `OPENCODE_GO_API_KEY` | 取 settings 里的 `env.ANTHROPIC_API_KEY` | 查询额度用的 key |
| `OPENCODE_GO_BASE_URL` | 取 settings 里的 `env.ANTHROPIC_BASE_URL`，否则 `https://opencode.ai/zen/go` | Claude Code 实际使用的端点 |
| `STATUSLINE_CACHE_TTL` | `60` | 额度缓存秒数 |
| `STATUSLINE_LANG` | 跟随 `$LANG` | `zh*` 显示中文标签，否则英文 |
| `NO_COLOR` | 未设置 | 设任意值关闭 ANSI 颜色 |
| `STATUSLINE_NO_NETWORK` | 未设置 | 设任意值则完全不发请求（离线用） |
| `STATUSLINE_QUOTA_JSON` | 未设置 | 直接注入额度 JSON，不发请求（测试用） |

## 实现原理

1. Claude Code 把当前会话的 JSON 通过 stdin 传给脚本
   （[官方文档](https://code.claude.com/docs/en/statusline)）。上下文和缓存数据都是本地的，
   随时可用。
2. 额度部分，脚本请求官方文档化端点
   `https://opencode.ai/inference/go/v1/usage`，带 `Authorization: Bearer <key>`。
   如果这个主机不通，会退回 Claude Code 所配置网关上的 `{base}/v1/usage` ——
   目前两者返回同样的结构。
3. 结果缓存 `STATUSLINE_CACHE_TTL` 秒，放在
   `${XDG_CACHE_HOME:-~/.cache}/opencode-go-statusline/`。缓存过期时先渲染旧值、
   后台静默刷新，所以状态栏不会因为等网络而卡住你的输入（实测热路径 < 100ms）。
4. 如果 base URL 不是 `opencode.ai` 域名，额度请求直接跳过 —— 不会对着 Anthropic 端点
   打无意义的 404。

### 兼容性

- **OpenCode Go** —— 完整支持，含额度。
- **Claude.ai Pro/Max 订阅** —— 额度退回 Claude Code 通过 stdin 提供的 `rate_limits`，
  能看到 5 小时窗口和周额度；月额度那边没有，会省略。
- **其他第三方端点** —— 上下文和缓存正常，额度显示 `n/a`。

## 疑难排查

**额度显示 `n/a`**

用 OpenCode 控制台里的 key 手动验证接口：

```bash
curl -sS https://opencode.ai/inference/go/v1/usage -H "Authorization: Bearer $KEY"
```

返回 `401` 说明 key 不对或套餐不含 Go；`404`/`5xx` 说明稍后再试或需要反馈。

**状态栏什么都不显示**

拿一段假数据手动跑一遍，看脚本自己怎么说：

```bash
printf '%s' '{"model":{"display_name":"t"},"context_window":{"used_percentage":10,"context_window_size":1000000}}' \
  | bash ~/.claude/statusline-opencode-go.sh; echo
```

**状态栏消失，插件全变成 `disabled`**

Claude Code 是**整份**校验 `settings.json` 的。任何一个字段不合 schema，整个文件都会被
丢弃，并给出这样的告警：

```
These settings files did not load, so nothing in them is in effect, including hooks and permission rules:
  /Users/you/.claude/settings.json (statusLine.type): Invalid value. Expected one of: "command"
```

最常见的原因就是空的 `statusLine: {}`。先用 `jq . ~/.claude/settings.json` 确认能解析，
再确认 `statusLine` 里 `type` 和 `command` 都在。另外注意：这种情况下 `claude plugin list`
会把插件报成 `disabled`，但**不会**重复那条原因 —— 告警只在会话启动时出现。

## 隐私

脚本从 `~/.claude/settings.json`（或环境变量）读 key，只发给 OpenCode，走的是 Claude Code
本身已经在用的那个主机。没有遥测，没有第三方请求，key 不会被打印。
本地唯一的持久化数据就是缓存目录里的额度 JSON。

## 免责声明

非官方社区项目，与 Anthropic、OpenCode 均无关联。本插件只读取一个官方文档化的接口；
OpenCode 在自己的文档里也说明用量限制可能会调整，所以这些数字仅供参考，
以控制台为准。如果接口地址变更，额度会退回 `n/a`，其余功能不受影响。

## 许可证

[MIT](LICENSE)
