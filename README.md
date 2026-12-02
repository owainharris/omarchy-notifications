<div align="center">
  <img src="assets/watchout-banner.png" alt="WatchOut for Omarchy. Beyond notifications." width="100%" />
  <p>
    <strong>Notifications of tomorrow</strong><br />
    Bring in external webhooks and turn notifications and events into automated actions.
  </p>
  <p>
    <a href="manifest.json"><img src="assets/badges/omarchy.svg" alt="Omarchy shell plugin" /></a>
    <a href="Service.qml"><img src="assets/badges/quickshell.svg" alt="UI built with Quickshell" /></a>
    <a href="examples/plugins/"><img src="assets/badges/lua.svg" alt="Lua plugin examples" /></a>
  </p>
  <p>
    <a href="#features">Features</a> ·
    <a href="#actions-and-custom-scripts">Actions</a> ·
    <a href="#install">Install</a> ·
    <a href="#remove">Remove</a> ·
    <a href="#development">Development</a>
  </p>
</div>

WatchOut runs inside `omarchy-shell` as the desktop notification daemon. Desktop apps and webhooks share one drawer. Open it from the bar to catch up on messages or answer a pending approval.

---

## Features

### Drawer and inline approvals

Notifications from the same app form a stack. Click a stack to read its messages, then press Escape or Back to return to the drawer.

- **Card actions.** Approval and reply controls stay visible while a request is live. Hover or focus a card for quick actions such as Copy, Snooze, and Mute. The “…” menu lists matching manual rules.
- **Solid or floating.** Run the drawer as a solid side panel or turn off the drawer background to float cards directly over your wallpaper.
- **Right, left or full screen.** Choose the drawer layout in **Settings › Appearance › Drawer**. Full screen fills the monitor you clicked with equal card columns that scroll; set it from the terminal with `omarchy-shell kudos.notifications.settings drawerLayout full` (`right`, `left` or `full`).
- **Interactive CLI and Cursor approvals.** `bin/omarchy-notify send | ask | reply` speaks standard D-Bus notifications, so shell scripts can pause for Approve, Decline, or a typed reply. `bin/cursor-approve-hook` routes Cursor's shell and MCP approvals to WatchOut when Cursor is not focused.
- **AI summary.** Click the ✦ button in the drawer header to have Omarchy's default agent (set with `omarchy default agent`) summarize the drawer in two or three short lines. Anything that needs your approval or reply comes first. Click the button again to hide the summary. In **Settings › Appearance › Drawer & cards**, choose **Button** (the default), **Automatic** (the button, plus a summary on its own when the drawer opens on four or more notifications), or **Off**. The agent runs one turn with its tools off or read-only, from an empty folder. It always uses the agent `omarchy default agent` chose; WatchOut has no agent setting of its own. It works with Codex, Claude Code, Grok, Cursor CLI, Pi, Oh My Pi and a local model.
- **Clear all** sits at the top of the drawer, so you can clear everything without scrolling.
- **Send to AI.** Hands any notification to Omarchy's default agent (`omarchy-agent-prompt`) with an optional skill. If that command is not installed, WatchOut copies the prompt instead.

![A Cursor approval with Allow, Reject and Feedback above a GitHub webhook notification](assets/screenshots/notification-cards.png)

---

### Card styles

Pick a card style in **Settings › Appearance › Card style**. The style applies to notification cards, banners, and the drawer. The Settings window always uses Modern.

- **Modern** is WatchOut's default design. **Color mode** sets its palette: follow Omarchy, Dark, Light, or your own colors.
- **System** uses the colors, corners, and font that Omarchy uses for its own notifications. It updates when you switch Omarchy themes.
- **Retro** shows green text on black with scanlines and a soft glow, like an 80s terminal. Urgent notifications turn amber.
- **Synthwave** shows neon pink and cyan on deep purple. Card edges and text glow, and a sunset line runs along the bottom of each card. Set how strongly they glow with the **Glow** slider. At 0 the glow is off.

To switch from the terminal, run `omarchy-shell kudos.notifications.settings cardStyle retro`. Use `modern`, `system`, `retro`, or `synthwave`.

<p align="center">
  <img src="assets/screenshots/card-styles.png" alt="The same three notifications in the Modern, System, Retro and Synthwave card styles" width="820" />
</p>

### Bar icons and themes

Choose Bell, Eye, or Radar in **Settings › Appearance**, or upload your own PNG or SVG. The bar updates immediately. To select Eye from the terminal, run `omarchy-shell kudos.notifications.settings barIcon eye`.

Every icon shares the same four states: neutral at rest, theme accent plus a dot when unread (never red for ordinary notifications), accent plus a ring while an approval waits for you, and dimmed with a slash when muted. Right-click the bar icon to toggle Do Not Disturb.

<p align="center">
  <img src="assets/screenshots/settings-appearance.png" alt="Appearance settings with a live card preview and the Card style, Color mode and bar icon controls" width="820" />
</p>

---

### Webhooks with one-click Tailscale Funnel

[Set up and test a webhook](docs/webhooks.md), including public delivery through Tailscale Funnel.

Receive events from GitHub, Stripe, CI pipelines, or any HTTP sender through an opt-in loopback listener powered by systemd socket activation (0 idle RAM, wakes only on HTTP POST).

- **One-click public access.** Press **Start Funnel** in **Settings › Webhooks** to publish the listener over Tailscale Funnel. WatchOut picks the first free Funnel port (`10000`, `8443`, `443`) so your existing tailnet services keep running, and fills in the public address automatically.
- **Visual field mapping.** Capture a live sample payload, click any template field, then click captured chips (`body.title`, `body.message`, `body.repository.name`) to insert them with a live mapped preview.
- **Auth and filtering.** Protect each webhook with an HMAC-SHA256 signature or shared secret header, and filter deliveries on payload fields (`body.branch = main`, `headers.x-github-event exists`).

<p align="center">
  <img src="assets/screenshots/settings-webhooks.png" alt="Webhooks settings with the listener, Start Funnel and New webhook controls" width="820" />
</p>

---

### Actions and custom scripts

Rules in **Settings › Actions** match incoming notifications by source (any, desktop, one app, or webhooks), urgency, text or regex, and webhook payload filters. *Manual only* rules appear in the "..." menu of matching cards (history cards included). *Auto-run on arrival* rules fire automatically with per-rule cooldowns (default 10 s) and per-minute limits (default 6).

<p align="center">
  <img src="assets/screenshots/settings-actions.png" alt="Actions settings with New rule and the buttons for installing example scripts" width="820" />
</p>

| Action | What it does |
| --- | --- |
| **Default AI** | Sends an instruction to `omarchy-agent-prompt` with an optional skill. Only the fields referenced in your template (`{{summary}}`, `{{body}}`, `{{app}}`, `{{source}}`) are passed as quoted JSON. Auto-run sends matching arrivals immediately, subject to the rule’s rate limits. Manually triggered runs ask for approval and expire after 60 seconds. |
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
  <img src="assets/screenshots/settings-focus.png" alt="Focus & Workspaces with two scheduled profiles and workspace controls" width="820" />
</p>

---

### Apps and WatchOut plugins

In **Settings › Apps & Rules**, expand an app category to change how its notifications group or whether it can interrupt Focus.

![Apps and Rules with an expanded category and per-app controls](assets/screenshots/settings-apps.png)

In **Settings › Plugins**, import a WatchOut plugin from a JSON or ZIP file. The first enabled plugin with a matching override takes priority. A Python helper manages the packages, and each enabled Lua plugin runs in its own process.

![Plugins settings with the Import plugin button](assets/screenshots/settings-plugins.png)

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

WatchOut uses Omarchy's Quickshell, Hyprland and session D-Bus. Its QML imports Qt Quick 6.11. The helpers use these additional tools:

| Feature | Dependencies |
| --- | --- |
| Notification CLI and package chooser | Python 3 and PyGObject (Arch package `python-gobject`). The chooser also needs a desktop FileChooser portal. |
| WatchOut plugin packages | Python 3 for the host. Executable packages also use `lua` and `setpriv` from `util-linux`. |
| Action rules and incoming webhooks | Node.js. The opt-in HTTP listener uses systemd user socket activation. Tailscale is optional for public delivery. |
| Notification sounds | PipeWire's `pw-play` and a supported sound file. |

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

## License

WatchOut is distributed under the [MIT License](LICENSE).
