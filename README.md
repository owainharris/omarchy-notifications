<div align="center">
  <img src="assets/icons/watchout-bell-unread.svg" alt="WatchOut icon" width="56" height="56" />
  <h1>WatchOut</h1>
  <p><strong>Beyond notifications.</strong></p>
  <p>
    An extensible notification center for Omarchy that turns incoming events into actions,
    from inline approvals and AI handoffs to webhooks and custom scripts.
  </p>
  <p>
    <a href="#features">Features</a> ·
    <a href="#actions-and-custom-scripts">Actions</a> ·
    <a href="#install">Install</a> ·
    <a href="#remove">Remove</a> ·
    <a href="#development">Development</a>
  </p>
</div>

<br />

<div align="center">
  <img src="assets/screenshots/drawer.png" alt="WatchOut floating notification drawer showing inline Cursor approval, GitHub webhook with completed AI action pill, stacked Slack group, and bar icon" width="440" />
</div>

<br />

WatchOut replaces the shell's notification daemon from inside `omarchy-shell`. Open **Settings → Plugins → Import plugin** to review and install a local JSON or ZIP package. A Python helper manages WatchOut plugins. Each enabled Lua plugin runs in its own process.

---

## Features

### Drawer and inline approvals

Click the bar icon to open grouped, stacked notifications. Click any stack to drill into it, then press Escape or Back to return.

- **Clean cards.** Each card shows the app, source ("GitHub · Webhook"), time, title, and body, with a small unread dot instead of a loudly colored card. Primary actions (Approve / Decline, Open, Send to AI) stay on one row while Copy, Snooze, Mute, Hide, and Close sit behind "...".
- **Solid or floating.** Run the drawer as a solid side panel or turn off the drawer background to float cards directly over your wallpaper.
- **Right, left or full screen.** Choose the drawer layout in **Settings › Appearance › Drawer**. Full screen fills the monitor you clicked with equal card columns that scroll; set it from the terminal with `omarchy-shell kudos.notifications.settings drawerLayout full` (`right`, `left` or `full`).
- **Interactive CLI and Cursor approvals.** `bin/omarchy-notify send | ask | reply` speaks standard D-Bus notifications, so shell scripts can pause for Approve, Decline, or a typed reply. `bin/cursor-approve-hook` routes Cursor's shell and MCP approvals to WatchOut when Cursor is not focused.
- **Send to AI.** Hands any notification to Omarchy's default agent (`omarchy-agent-prompt`) with an optional skill. If that command is not installed, WatchOut copies the prompt instead.

---

### Three selectable bar icons and live theming

Pick from three monochrome 24px SVG bar icons in **Settings › Appearance** (Bell, Eye, or Radar). Switching updates the Omarchy bar immediately with no shell restart, or from the terminal with `omarchy-shell kudos.notifications.settings barIcon eye`.

Every icon shares the same four states: neutral at rest, theme accent plus a dot when unread (never red for ordinary notifications), accent plus a ring while an approval waits for you, and dimmed with a slash when muted. Right-click the bar icon to toggle Do Not Disturb.

<p align="center">
  <img src="assets/screenshots/settings-appearance.png" alt="WatchOut Settings Appearance pane showing the Bell, Eye, and Radar bar icon picker, 4-state preview strip, live card preview, and theme controls" width="820" />
</p>

---

### Webhooks with one-click Tailscale Funnel

Receive events from GitHub, Stripe, CI pipelines, or any HTTP sender through an opt-in loopback listener powered by systemd socket activation (0 idle RAM, wakes only on HTTP POST).

- **One-click public access.** Press **Start Funnel** in **Settings › Webhooks** to publish the listener over Tailscale Funnel. WatchOut picks the first free Funnel port (`10000`, `8443`, `443`) so your existing tailnet services keep running, and fills in the public address automatically.
- **Visual field mapping.** Capture a live sample payload, click any template field, then click captured chips (`body.title`, `body.message`, `body.repository.name`) to insert them with a live mapped preview.
- **Auth and filtering.** Protect each webhook with an HMAC-SHA256 signature or shared secret header, and filter deliveries on payload fields (`body.branch = main`, `headers.x-github-event exists`).

<p align="center">
  <img src="assets/screenshots/settings-webhooks.png" alt="WatchOut Settings Webhooks pane showing the listener toggle, one-click Tailscale Funnel button, custom address disclosure, and configured webhooks" width="820" />
</p>

---

### Actions and custom scripts

Rules in **Settings › Actions** match incoming notifications by source (any, desktop, one app, or webhooks), urgency, text or regex, and webhook payload filters. *Manual only* rules appear in the "..." menu of matching cards (history cards included). *Auto-run on arrival* rules fire automatically with per-rule cooldowns (default 10 s) and per-minute limits (default 6).

<p align="center">
  <img src="assets/screenshots/settings-actions.png" alt="WatchOut Settings Actions pane showing an automatic rule sending failed GitHub deploy webhooks to Default AI" width="820" />
</p>

| Action | What it does |
| --- | --- |
| **Default AI** | Sends an instruction to `omarchy-agent-prompt` with an optional skill. Only the fields referenced in your template (`{{summary}}`, `{{body}}`, `{{app}}`, `{{source}}`) are passed as quoted JSON. Every run asks for approval on the card or in Settings and expires after 60 seconds. |
| **Custom script** | Runs your own `0700` executable in `$XDG_DATA_HOME/watchout/actions` with notification JSON on stdin and optional result JSON on stdout. |
| **Forward webhook** | POSTs a templated JSON payload to an `http(s)` endpoint with optional write-only `0600` secret headers (`https://` required except loopback). |
| **Copy to clipboard** | Copies a rendered template such as `{{summary}} · {{body}}` via `wl-copy`. |

Each card shows one quiet status pill for its latest action run (running, completed with the script's message, or failed with the reason). Actions cannot trigger other actions: result cards carry `origin: "action"`, scripts run with `WATCHOUT_ORIGIN=action`, and forwarded webhooks include `X-WatchOut-Origin: action`.

<details>
<summary><strong>Custom script contract (JSON stdin / stdout)</strong></summary>

Scripts live in `$XDG_DATA_HOME/watchout/actions` (default `~/.local/share/watchout/actions`). **Settings › Actions** can install the two bundled examples (`word-count` and `report-summary`) or generate a new executable template. Any language works if the file has a shebang.

A script must be a regular file you own with mode `0700` inside a directory nobody else can write to (symlinks are refused). WatchOut writes one JSON object to stdin and closes it:

```json
{
  "version": 1,
  "rule": { "id": "action-1764141000000", "name": "Explain failed builds" },
  "notification": {
    "key": "n-12-...",
    "app": "GitHub",
    "appKey": "github",
    "source": "webhook",
    "webhookId": "github-deploys",
    "urgency": "normal",
    "summary": "Build failed on main",
    "body": "ci/test exited with code 1 in 42s",
    "ts": 1764141000000
  },
  "trigger": { "mode": "automatic", "runId": "a-...", "ts": 1764141000000 }
}
```

Stdout can be empty (success) or one JSON object:

```json
{ "status": "completed", "message": "12 words", "notify": true }
```

`status` is `completed` (default) or `failed`. `message` (up to 240 characters) appears on the card, and `"notify": true` also displays it as a new notification. Scripts are capped at 10 seconds and 16 KB of output.

</details>

---

### Focus schedules and workspaces

Mute popups, sound, or both globally, per app, or per workspace page (`P1` to `P6`). Overlapping quiet schedules stack into clean lanes on the 24-hour timeline, and Focus allowlists let chosen apps break through.

<p align="center">
  <img src="assets/screenshots/settings-focus.png" alt="WatchOut Settings Focus and Workspaces pane showing stacked 24-hour schedule lanes and P1-P6 workspace mute controls" width="820" />
</p>

---

## Install

```bash
omarchy plugin add https://github.com/owainharris/omarchy-notifications.git --enable
omarchy bar put kudos.notifications --section right
```

Open settings from the drawer's gear icon or with:

```bash
omarchy-shell kudos.notifications.settings open
```

<details>
<summary><strong>Optional: CLI on your PATH</strong></summary>

```bash
ln -s ~/.config/omarchy/plugins/kudos.notifications/bin/omarchy-notify ~/.local/bin/omarchy-notify
omarchy-notify send --app=Build -- "Deploy finished" "main is live"
omarchy-notify ask --app=Script -- "Delete the cache?" "12 GB in ~/.cache"
```

</details>

<details>
<summary><strong>Optional: Cursor approval hook</strong></summary>

Add the hook to `~/.cursor/hooks.json` for `beforeShellExecution` and `beforeMCPExecution` using the absolute path of your plugin folder. While the request is pending, choose **Allow**, **Reject**, or **Reject with feedback**. Feedback goes to the Cursor agent that requested the action. After the card closes, **Open Cursor** takes you back to the editor.

```json
{
  "version": 1,
  "hooks": {
    "beforeShellExecution": [{ "command": "/path/to/kudos.notifications/bin/cursor-approve-hook", "timeout": 130 }],
    "beforeMCPExecution": [{ "command": "/path/to/kudos.notifications/bin/cursor-approve-hook", "timeout": 130 }]
  }
}
```

</details>

<details>
<summary><strong>Optional: Hyprland global shortcuts</strong></summary>

**Settings › Shortcuts** writes `~/.config/hypr/kudos-notifications-shortcuts.lua`. Load it once from `~/.config/hypr/bindings.lua`:

```lua
pcall(require, "hypr.kudos-notifications-shortcuts")
```

</details>

<details>
<summary><strong>Optional: Webhooks CLI controls</strong></summary>

```bash
cd ~/.config/omarchy/plugins/kudos.notifications
bin/webhook-ctl status
bin/webhook-ctl funnel-start   # picks a free Funnel port for the listener
bin/webhook-ctl funnel-stop    # turns off only WatchOut's Funnel
```

</details>

---

## Remove

1. Turn off public access and the webhook listener first, if you enabled webhooks:

   ```bash
   cd ~/.config/omarchy/plugins/kudos.notifications
   bin/webhook-ctl funnel-stop
   bin/webhook-ctl disable
   rm -f ~/.config/systemd/user/kudos-notify-webhook.{socket,service}
   systemctl --user daemon-reload
   ```

2. Remove the plugin:

   ```bash
   omarchy plugin remove kudos.notifications
   ```

3. Clean up anything you added by hand:
   - Remove `pcall(require, "hypr.kudos-notifications-shortcuts")` from `~/.config/hypr/bindings.lua`, delete `~/.config/hypr/kudos-notifications-shortcuts.lua`, and run `hyprctl reload`
   - Remove the Cursor hook entries and `~/.local/bin/omarchy-notify`
   - Delete `~/.local/state/kudos-notifications`, `~/.cache/kudos-notifications`, and `~/.local/share/watchout` to drop history, thumbnails, action scripts, and saved secrets

---

## Compatibility and portability

WatchOut detects optional tools at startup and hides or degrades features cleanly when they are absent (`wl-copy`, `hyprpicker`, `tailscale`, `omarchy-agent-prompt`, and `kudos.pages` are all optional). Teams and Outlook web-app notifications match whichever browser launcher is installed in `~/.local/share/applications`.

<details>
<summary><strong>Preserved IDs and paths (backwards compatibility)</strong></summary>

The WatchOut rename is user-facing only, so existing installs, scripts, and keybindings continue to work:

| Kept as is | Value |
| --- | --- |
| Plugin ID | `kudos.notifications` |
| IPC targets | `notifications`, `kudos.notifications`, `kudos.notifications.drawer`, `kudos.notifications.settings` |
| State folder | `$XDG_STATE_HOME/kudos-notifications` (default `~/.local/state/kudos-notifications`) |
| CLI | `omarchy-notify` |
| Shortcuts file | `~/.config/hypr/kudos-notifications-shortcuts.lua` |
| Webhook units | `kudos-notify-webhook.socket` / `.service` |

</details>

---

## Development

```bash
node --test tests/*.test.mjs
omarchy plugin validate ~/.config/omarchy/plugins/kudos.notifications
omarchy agent look plugin ~/.config/omarchy/plugins/kudos.notifications
node tools/gen-icons.mjs
bin/omarchy-notify-sim test
```

All three icon families (`bell`, `eye`, `radar`) are defined in `lib/Brand.js` and rendered to `assets/icons/watchout-{bell,eye,radar}-{normal,unread,ask,muted}.svg` (24px grid, 2px strokes, `currentColor` ink). `tests/brand.test.mjs` verifies that the generated SVGs never drift from `lib/Brand.js`.

### Write a WatchOut plugin

Start with [Quiet Player or Build Desk](examples/plugins/README.md) for a working rule, Lua subscriptions, host-rendered controls and a global shortcut.
