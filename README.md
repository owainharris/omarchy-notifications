# kudos.notifications

A macOS and Herald inspired notification daemon and Notification Center plugin for the Omarchy shell (Hyprland + Quickshell 0.3.2).

## Features

- **Single-process footprint:** Runs inside `omarchy-shell` as a unified `service` + `bar-widget` plugin (zero extra resident daemons).
- **macOS-style stacked groups:** Collapsible per-app and per-group stacks with peeking depth layers, expand/collapse, clear one, clear group, and clear all (with confirmation when interactive prompts are pending).
- **Interactive actions & inline text push:** Supports `org.freedesktop.Notifications` `actions` (`Approve` / `Decline` / custom) and `inline-reply` (`NotificationReplied`) for both desktop apps and CLI tools.
- **CLI & Cursor integration:**
  - `bin/omarchy-notify`: Zero-idle-RAM Python/Gio D-Bus CLI (`send`, `ask`, `reply`).
  - `bin/cursor-approve-hook`: Cursor `beforeShellExecution` / `beforeMCPExecution` hook for Approve / Decline / Reply notifications when Cursor is unfocused.
  - `bin/omarchy-notify-sim`: Interactive simulation scenarios (`sim mixed`, `sim cursor-burst`, `sim interactive`, `sim media`, `sim 2fa`, `sim markup-safety`, `sim mute-demo`) and isolated end-to-end test suite (`test`).
  - `bin/send-to-agent`: Launches Omarchy's default agent with notification context and a chosen skill (`$computer-use`, `$omarchy-diagnose-crash`, etc.).
- **Granular muting & schedules:** Mute popups, sound, or both globally or per app, timed durations, Focus allowlist, and editable scheduled profiles.
- **Rich media thumbnails:** Separate thumbnail previews for screenshots, `image-data`, and album art, with quiet Now Playing coalescing per player.
- **6-page shared workspace support:** Current-workspace scope toggle, per-page mute chips (`P1`–`P6`), and live unread badges synced to `kudos.pages`.
- **Close, hide, or snooze:** Close removes a notification everywhere, Hide popup takes a banner off screen but keeps it in the center, and Snooze hides it from both for the default time (Settings → General) or a custom number of minutes, then brings it back as new.
- **Sticky banners:** "Keep until closed or acted on" keeps banners up until you close, click, act on, or reply to them; otherwise they hide after the banner duration (2–60 s).
- **Live Design System:** Follow Omarchy, Dark, Light, or Custom theme with Hex/RGB inputs, `/usr/bin/hyprpicker` screen eyedropper, and live padding/border/radius/gap controls.
- **Drawer modes and motion:** Design → Drawer sets the drawer background on/off (off = floating cards over the wallpaper with a pill header), its opacity (0–100%) and color (theme or `#RRGGBB`), and the open animation: `Fan` (dock-folder cascade, 40 ms stagger), `Slide`, `Scale` or `None`. Drawer motion follows this setting rather than `Style.duration`, so it still runs when Hyprland animations are off; `None` is instant. Settings always keep the solid background.
- **Group drill-in:** stacks read as a deck (+8/+16 px layers) with a count chip; clicking one shows only that group (Back, Mute, Clear group) and unfurls its cards. Escape or Back returns. Scriptable with `omarchy-shell kudos.notifications.drawer focusGroup <app>` / `back`.
- **Enter to send:** Return/Enter submits inline replies, the Send-to-Agent instruction, and custom snooze minutes.

## Testing

```bash
node --test tests/policy.test.mjs
omarchy plugin validate .
omarchy-notify-sim test
```
