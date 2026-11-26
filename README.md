# WatchOut

**Beyond notifications.**

An extensible notification center for Omarchy that turns incoming events into actions, from clipboard and AI handoffs to webhooks and custom scripts.

WatchOut replaces the shell's notification daemon from inside `omarchy-shell`. It adds no extra resident process and holds no idle memory of its own.

## What it does

- **Drawer.** Click the bar icon for grouped, stacked notifications. Click a stack to drill into it, then press Escape or Back to return. Each card shows the app, the source ("GitHub · Webhook"), the time, a bold title and a quieter body. The primary actions sit on one row (Approve / Decline, Open, Send to AI). Copy, Snooze, Mute, Hide and Close live behind "…". The drawer can be a solid panel or float its cards over the wallpaper.
- **Bar icon.** Pick one of three marks in Settings › Appearance › Bar icon: a bell with a lightning clapper (the default), an eye with a lightning pupil, or a radar sweep. The bar switches as soon as you pick, or script it with `omarchy-shell kudos.notifications.settings barIcon eye`. Every mark stays neutral at rest, takes the theme accent plus a dot when something is unread, adds a ring while a prompt waits for you, and dims with a slash when muted. It never turns red for ordinary unread notifications. Right-click toggles Do Not Disturb.
- **Settings window.** General, Focus & Workspaces, Apps & Rules, Webhooks, Actions, Appearance and Shortcuts, with search, undo and a Test Alert button. Open it from the drawer's gear or with `omarchy-shell kudos.notifications.settings open webhooks`.
- **Focus and workspaces.** Mute popups, sound or both, globally, per app or per workspace (P1 to P6), for a set time or on a schedule. Focus allowlists let chosen apps through.
- **Webhooks with Tailscale Funnel.** An opt-in loopback listener started by systemd socket activation. Every webhook gets a private URL, optional header or HMAC secret, a payload capture, click-to-insert field mapping and filters. Press **Start Funnel** in Settings › Webhooks to publish it. WatchOut picks the first Funnel port (10000, 8443, 443) that isn't already serving another app, so your tailnet-only services keep running. It also fills in the webhook address for you.
- **CLI and interactive approvals.** `bin/omarchy-notify send | ask | reply` speaks the standard notification D-Bus API, so scripts can ask a question and wait for Approve, Decline or a typed reply. `bin/cursor-approve-hook` routes Cursor's shell and MCP approvals to WatchOut while Cursor isn't focused.
- **Send to AI.** Hands a notification to Omarchy's default agent (`omarchy-agent-prompt`) with an optional skill. Without that command, WatchOut copies the prompt and tells you so.
- **Actions.** Rules that run when a notification matches: send it to your AI, run your own script, forward it to another webhook, or copy it. See [Actions and custom scripts](#actions-and-custom-scripts).

## Actions and custom scripts

Settings › Actions holds your rules. Each rule has three parts.

**Trigger.** *Manual only* rules show up in the "…" menu of every card they match, history cards included. *Auto-run on arrival* rules run by themselves when a matching notification comes in. Every rule has a cooldown (10 s by default) and a per-minute limit (6 by default), so a noisy app can't flood it.

**When.** A rule can match on where the notification came from (any, desktop apps, one specific app, or webhooks, optionally one webhook), its urgency, and its title, body or both, by plain text or a regular expression. Webhook rules can also check the JSON payload (`body.action = opened`, `headers.x-github-event exists`). The listener checks those filters when the request arrives, so they only apply to webhooks received after you save the rule. **Test rule** checks a draft against a recent notification or text you type, without running anything.

**Then.** One of four actions:

| Action | What it does |
| --- | --- |
| Default AI | Sends an instruction to `omarchy-agent-prompt`, optionally with a skill. Only the fields your instruction uses (`{{summary}}`, `{{body}}`, `{{app}}`, `{{source}}`) are passed, as quoted JSON rather than instructions. Every run waits for you to approve it on the card or in Settings, and is dropped after 60 seconds. |
| Custom script | Runs a script of yours (below). |
| Forward webhook | POSTs a JSON payload you write to an `http(s)` URL, with `{{placeholders}}` filled in. An optional auth header reads its secret from a private file and needs `https://` (or localhost). The secret is never shown again once saved. |
| Copy to clipboard | Copies a template such as `{{summary}} · {{body}}` with `wl-copy`. |

Templates can use `{{summary}}`, `{{body}}`, `{{app}}`, `{{urgency}}` and `{{source}}`. Each card shows one quiet status line for its latest run: running, done (with the script's message) or failed (with the reason).

### Custom scripts

Scripts live in `$XDG_DATA_HOME/watchout/actions` (default `~/.local/share/watchout/actions`). Settings › Actions can install the two bundled examples, `word-count` and `report-summary`, or start a new script from a template. Any language works if the file has a shebang.

A script must be a regular file you own with mode `0700`, in a folder nobody else can write to. Symlinks are refused. It gets this JSON on stdin:

```json
{
  "version": 1,
  "rule": { "id": "action-1764141000000", "name": "Explain failed builds" },
  "notification": { "key": "n-12-…", "app": "GitHub", "appKey": "github", "source": "webhook",
                    "webhookId": "gh", "urgency": "normal", "summary": "Build failed", "body": "main · step test", "ts": 1764141000000 },
  "trigger": { "mode": "automatic", "runId": "a-…", "ts": 1764141000000 }
}
```

It may print one JSON object on stdout, or nothing:

```json
{ "status": "completed", "message": "12 words", "notify": true }
```

`status` is `completed` (the default) or `failed`. `message` (up to 240 characters) appears on the card, and `"notify": true` also shows it as a new notification. A script gets 10 seconds and 16 KB of output before it is stopped.

### Loop protection

An action can't set off another action. Notifications that actions create are marked as theirs and never match a rule, and forwarded webhooks carry an `X-WatchOut-Origin: action` header, so a forward that lands back on one of your own webhooks doesn't trigger anything either. Scripts run with `WATCHOUT_ORIGIN=action` in their environment, and the bundled `omarchy-notify` marks anything it sends from there the same way. On top of that, at most two actions run at once, 32 can wait in the queue, and automatic runs that hit a cooldown, a minute limit or a full queue are skipped and counted in Settings › Actions.

## Compatibility

WatchOut is the new name for `kudos.notifications`. The rename is user-facing only, so nothing you already set up breaks:

| Kept as is | Value |
| --- | --- |
| Plugin id | `kudos.notifications` |
| IPC targets | `notifications`, `kudos.notifications`, `kudos.notifications.drawer`, `kudos.notifications.settings` |
| State folder | `$XDG_STATE_HOME/kudos-notifications` (default `~/.local/state/kudos-notifications`) |
| CLI | `omarchy-notify` |
| Shortcuts file | `~/.config/hypr/kudos-notifications-shortcuts.lua` |
| Webhook units | `kudos-notify-webhook.socket` / `.service` |

Any rename of these will come with a migration step first.

WatchOut reads optional tools at startup and hides what it can't use. `wl-copy` (falls back to the shell clipboard), `hyprpicker` (the eyedropper hides), `tailscale` (Funnel explains how to install it), `omarchy-agent-prompt` (Send to AI copies instead) and the `kudos.pages` workspace switcher are all optional. Teams and Outlook web app notifications are matched to whichever browser launcher you have installed in `~/.local/share/applications`.

## Install

```bash
omarchy plugin add https://github.com/owainharris/omarchy-notifications.git --enable
omarchy bar put kudos.notifications --section right
```

### Optional: the CLI on your PATH

```bash
ln -s ~/.config/omarchy/plugins/kudos.notifications/bin/omarchy-notify ~/.local/bin/omarchy-notify
omarchy-notify send --app=Build -- "Deploy finished" "main is live"
omarchy-notify ask --app=Script -- "Delete the cache?" "12 GB in ~/.cache"
```

### Optional: Cursor approvals

Add the hook to `~/.cursor/hooks.json` for `beforeShellExecution` and `beforeMCPExecution`, using the absolute path of your plugin folder:

```json
{
  "version": 1,
  "hooks": {
    "beforeShellExecution": [{ "command": "/path/to/kudos.notifications/bin/cursor-approve-hook" }],
    "beforeMCPExecution": [{ "command": "/path/to/kudos.notifications/bin/cursor-approve-hook" }]
  }
}
```

### Optional: global shortcuts

Settings › Shortcuts writes `~/.config/hypr/kudos-notifications-shortcuts.lua`. Load it once from `~/.config/hypr/bindings.lua`:

```lua
pcall(require, "hypr.kudos-notifications-shortcuts")
```

### Optional: webhooks

Turn on **Webhook listener** in Settings › Webhooks, then **New webhook**. To receive events from the internet, press **Start Tailscale Funnel**. If Funnel isn't allowed on your tailnet yet, WatchOut says what to change and links to the right Tailscale page. From a terminal the same controls are:

```bash
bin/webhook-ctl status
bin/webhook-ctl funnel-start   # picks a free Funnel port for the listener
bin/webhook-ctl funnel-stop    # turns off only WatchOut's Funnel
```

## Remove

1. Turn off public access and the listener first, if you used webhooks:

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

3. Clean up what you added by hand:
   - delete the `pcall(require, "hypr.kudos-notifications-shortcuts")` line from `~/.config/hypr/bindings.lua`, remove `~/.config/hypr/kudos-notifications-shortcuts.lua`, then `hyprctl reload`
   - remove the Cursor hook entries and the `~/.local/bin/omarchy-notify` link
   - delete `~/.local/state/kudos-notifications` and `~/.cache/kudos-notifications` to drop history, secrets and thumbnails
   - delete `~/.local/share/watchout` to drop your action scripts and forward secrets

## Development

```bash
node --test tests/*.test.mjs
omarchy plugin validate ~/.config/omarchy/plugins/kudos.notifications
omarchy agent look plugin ~/.config/omarchy/plugins/kudos.notifications
bin/omarchy-notify-sim test
```

The icon lives in `lib/Brand.js`. `assets/icons/watchout-{normal,unread,ask,muted}.svg` are generated from it (24px grid, 2px strokes, `currentColor` ink), and `tests/brand.test.mjs` fails if they drift.
