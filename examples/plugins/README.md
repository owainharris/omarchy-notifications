# Write a WatchOut plugin

Import `quiet-player.json` in Settings → Plugins to mute banners and sound for the desktop entry `fixture-player`. For an executable example, import `build-desk.zip`. Its source is in `build-desk/`. Installing either package grants desktop-account access. The digest identifies the selected file. WatchOut does not verify who published it.

## Try Build Desk

Send a pair of notifications while Build Desk is enabled.

```sh
notify-send -h string:desktop-entry:fixture-build 'Build 1' 'Tests passed'
notify-send -h string:desktop-entry:fixture-build 'Build 2' 'Tests passed'
```

The drawer shows one build entry and two revisions in the Build Desk panel. **Show last result** and **Super + Alt + B** post a result. Edit **Result title** in Settings to change its summary. Move Build Desk above Quiet Player to enable banners for the player while keeping sound off.

To package your changes, run this command from the source directory.

```sh
zip -X ../build-desk.zip plugin.json main.lua assets/build.png
```

Import the ZIP again and choose **Update**. WatchOut retains compatible settings, private storage, approval access and priority. Disable stops delivery to a plugin. Remove deletes its registered resources and private data. Changes its Lua code made directly to the desktop can remain.

## Manifest and Lua API

A manifest needs `id`, `name`, `version` and integer `api: 1`. Each rule has a `match` object and a `decide` object. Match fields are `appKey`, `source`, `category`, integer `urgency` and boolean `isMedia`. The first matching decision for each of `banner`, `sound` and `coalesce` wins in Settings order. Banner and sound accept booleans. Coalescing accepts `latest` or `stack`.

A ZIP places `plugin.json` at its root. Set `entrypoint` to the packaged Lua source. Declare commands with an ID and label. Declare views with an ID, label and type (`card`, `panel`, `button` or `settings`). An optional `command` references a declared command and `asset` references a packaged image. Declare settings with an ID, label, type (`text` or `toggle`) and optional default.

The host provides these Lua functions. Host calls return a value on success or `nil, reason` on failure. A missing storage key returns nil.

| Function | Behavior |
| --- | --- |
| `events.on(name, fn)` | Subscribe to `notification.created`, `notification.updated` or `settings.changed`. Call the subscription's `dispose()` to unsubscribe. Notification events include key, revision, appKey, summary, body, actions and delivery decisions. Settings events contain the edited key and value. |
| `commands.handle(id, fn)` | Register the callback for a declared command. |
| `ui.update(id, {text = value})` | Replace the text in a declared view. |
| `settings.get(key)` | Read the current value of a declared setting. |
| `storage.get(key)`, `storage.set(key, value)`, `storage.delete(key)` | Read, write or delete private JSON data. |
| `notifications.post({summary = title, body = detail})` | Post an owned notification and return its key. Plugin posts skip subscriptions and automatic actions. |
| `shortcuts.register(id, combo, command)` | Register or replace a managed shortcut. Use an explicit combo such as `SUPER + ALT + B`. |
| `approvals.resolve(key, revision, choice)` | Answer a live offered `approve` or `decline` action once. The user must first enable Automatic approval access for the plugin. |

Lua runs with the desktop user's permissions. Use stderr for diagnostics. The worker protocol reserves stdin and stdout. Initialization can register contributions and prepare private data. Live notifications and approval calls become available after activation. Callbacks have a four-second deadline and a 64-message queue. If one fails, Settings displays the error and offers Restart.

Review with AI accepts an Ollama-compatible server and model. Settings lists the Lua and JSON files to send before you choose **Send for review**. Binary assets and sources larger than 64 KiB are skipped. You can install without a review.
