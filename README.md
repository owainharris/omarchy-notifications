# WatchOut

**Beyond notifications.**

An extensible notification center for Omarchy that turns incoming events into actions, from clipboard and AI handoffs to webhooks and custom scripts.

WatchOut replaces the shell's notification daemon from inside `omarchy-shell`. It adds no extra resident process and holds no idle memory of its own.

## What it does

- **Drawer.** Click the bar icon for grouped, stacked notifications. Click a stack to drill into it, then press Escape or Back to return. Each card shows the app, the source ("GitHub · Webhook"), the time, a bold title and a quieter body. The primary actions sit on one row (Approve / Decline, Open, Send to AI). Copy, Snooze, Mute, Hide and Close live behind "…". The drawer can be a solid panel or float its cards over the wallpaper.
- **Bar icon.** A bell with a lightning clapper. It stays neutral at rest, takes the theme accent plus a dot when something is unread, adds a ring while a prompt waits for you, and dims with a slash when muted. It never turns red for ordinary unread notifications. Right-click toggles Do Not Disturb.
- **Settings window.** General, Focus & Workspaces, Apps & Rules, Webhooks, Appearance and Shortcuts, with search, undo and a Test Alert button. Open it from the drawer's gear or with `omarchy-shell kudos.notifications.settings open webhooks`.
- **Focus and workspaces.** Mute popups, sound or both, globally, per app or per workspace (P1 to P6), for a set time or on a schedule. Focus allowlists let chosen apps through.
- **Webhooks with Tailscale Funnel.** An opt-in loopback listener started by systemd socket activation. Every webhook gets a private URL, optional header or HMAC secret, a payload capture, click-to-insert field mapping and filters. Press **Start Tailscale Funnel** in Settings › Webhooks to publish it. WatchOut picks the first Funnel port (10000, 8443, 443) that isn't already serving another app, so your tailnet-only services keep running. It also fills in the webhook address for you.
- **CLI and interactive approvals.** `bin/omarchy-notify send | ask | reply` speaks the standard notification D-Bus API, so scripts can ask a question and wait for Approve, Decline or a typed reply. `bin/cursor-approve-hook` routes Cursor's shell and MCP approvals to WatchOut while Cursor isn't focused.
- **Send to AI.** Hands a notification to Omarchy's default agent (`omarchy-agent-prompt`) with an optional skill. Without that command, WatchOut copies the prompt and tells you so.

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

## Development

```bash
node --test tests/*.test.mjs
omarchy plugin validate ~/.config/omarchy/plugins/kudos.notifications
omarchy agent look plugin ~/.config/omarchy/plugins/kudos.notifications
bin/omarchy-notify-sim test
```

The icon lives in `lib/Brand.js`. `assets/icons/watchout-{normal,unread,ask,muted}.svg` are generated from it (24px grid, 2px strokes, `currentColor` ink), and `tests/brand.test.mjs` fails if they drift.
