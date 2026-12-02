# Write a WatchOut plugin

Use a JSON file for rules that change notification delivery. Add Lua when your WatchOut plugin needs to respond to events, run commands, or keep state. Both formats install through **WatchOut Settings → Plugins → Import plugin**. An installed plugin has full access to the user's desktop account.

## Build your first rule

Save this as `quiet-player.json`, import it, review the package, and select **Install**.

```json
{
  "api": 1,
  "id": "example.quiet-player",
  "name": "Quiet Player",
  "version": "1.0.0",
  "rules": [
    {"match": {"appKey": "fixture-player"}, "decide": {"banner": false, "sound": false}}
  ]
}
```

Send a matching notification and open the drawer. The entry appears in history with its banner and sound silenced. New plugins start at the bottom of the priority list. If another plugin already sets either decision for this sender, move Quiet Player above it to test.

```sh
notify-send -h string:desktop-entry:fixture-player 'Playback started'
```

To adapt the rule, replace `fixture-player` with the sender's normalized desktop entry ID, or its lowercase notification app name when it sends no desktop entry. [Example manifest](quiet-player.json).

## Try Build Desk

Import the [Build Desk ZIP](build-desk.zip), install it, then send these notifications. The [manifest](build-desk/plugin.json) declares the panel, command and setting. Its [Lua entrypoint](build-desk/main.lua) subscribes to events, stores the last build result and connects the panel and shortcut to the same command.

```sh
notify-send -h string:desktop-entry:fixture-build 'Build 1' 'Tests passed'
notify-send -h string:desktop-entry:fixture-build 'Build 2' 'Tests passed'
```

The drawer shows one build entry and two revisions in the Build Desk panel. **Show last result** and **Super + Alt + B** post a result. Edit **Result title** in Settings to change its summary. Move Build Desk above Quiet Player to enable banners for the player while keeping sound off.

To package your changes, run this command in the directory containing Build Desk’s `plugin.json`.

```sh
zip -X ../build-desk.zip plugin.json main.lua assets/build.png
```

Import the ZIP again and choose **Update**. WatchOut retains compatible settings, private storage, approval access and priority. Disable stops delivery to a plugin. Remove deletes its registered resources and private data. Changes its Lua code made directly to the desktop can remain.

## Manifest and Lua API

Every manifest needs string fields `id`, `name` and `version`, plus the integer field `"api": 1`. Each rule has a `match` object and a `decide` object. Match fields are `appKey`, `source`, `category`, integer `urgency` and boolean `isMedia`. The first matching decision for each of `banner`, `sound` and `coalesce` wins in Settings order. Banner and sound accept booleans. Coalescing accepts `latest` or `stack`.

A ZIP places `plugin.json` at its root. Set `entrypoint` to the packaged Lua source. Declare commands with an ID and label. Declare views with an ID, label and type (`card`, `panel`, `button` or `settings`). An optional `command` references a declared command and `asset` references a packaged image. Declare settings with an ID, label, type (`text` or `toggle`) and optional default. Text defaults to an empty string and a toggle defaults to `false`.

Plugin IDs, declaration IDs and storage keys use 1–80 lowercase ASCII letters, digits, dots, underscores or hyphens. Start with a letter or digit. The host reserves `constructor`, `prototype` and `__proto__`. Keep the plugin ID stable across updates. Each manifest list accepts up to 64 records. The manifest limit is 64 KiB. A ZIP can contain up to 128 entries and must fit within 8 MiB both compressed and expanded. Use relative paths and regular files for code and assets.

Match fields use exact equality. Every field in a rule must match. An empty `match` applies to every notification. Urgency is `0` for low, `1` for normal and `2` for critical. Common source values are `desktop` and `webhook`. WatchOut checks rules in manifest order within each plugin. Omit a decision to let the next rule or WatchOut setting supply it.

### Lua API v1

The worker supplies the following globals when it loads your entrypoint. Register every declared command during initialization. Host operations such as `ui.update` and `storage.set` return a value on success or `nil, reason` on failure. A missing storage key returns nil. The registration helpers `events.on` and `commands.handle` raise on invalid registration.

| Function | Behavior |
| --- | --- |
| `events.on(name, fn)` | Subscribe to `notification.created`, `notification.updated` or `settings.changed`. Call the subscription's `dispose()` to unsubscribe. Notification events include key, revision, appKey, summary, body, actions and delivery decisions. A settings event is a table keyed by the setting ID, e.g. `{title = "Build complete"}`. |
| `commands.handle(id, fn)` | Register the callback for a declared command. |
| `ui.update(id, {text = value})` | Replace the text in a declared view, up to 4,096 characters. |
| `settings.get(key)` | Read the current value of a declared setting. |
| `storage.get(key)`, `storage.set(key, value)`, `storage.delete(key)` | Read, write or delete private JSON data. Keep total serialized storage below 256 KiB. |
| `notifications.post({summary = title, body = detail})` | Post an owned notification and return its key. Plugin posts skip subscriptions and automatic actions. |
| `shortcuts.register(id, combo, command)` | Register or replace a managed shortcut. Use an explicit combo such as `SUPER + ALT + B`. |
| `approvals.resolve(key, revision, choice)` | Answer a live Cursor approval with an offered `approve` or `decline` action once. The user must first enable Automatic approval access for the plugin. |

### Read a notification event

Both notification callbacks receive a Lua table with `key`, `revision`, `appKey`, `source`, `category`, `isMedia`, `urgency`, `summary`, `body`, `actions` and `decisions`. An update can reuse the same key with a higher revision. Each action has an `id` and a `label`. The `decisions` table contains `showBanner`, `playSound`, `reason`, `activeSource`, `profileName`, `coalesce` and `owners`. For example, `event.decisions.owners.banner` identifies the plugin that supplied the banner override, if any.

Delivery has already happened when a callback runs. Use a manifest rule to change delivery. Use a callback to react to the outcome, as in this excerpt for Build Desk's declared `build` panel.

```lua
events.on("notification.updated", function(event)
  if event.appKey == "fixture-build" then
    assert(ui.update("build", {text = event.summary}))
  end
end)
```

### Debug a worker

Lua runs with the desktop user's permissions. Use `print()` for diagnostics. WatchOut redirects it to stderr. The worker protocol reserves stdin and stdout. Initialization can register contributions and prepare private data. Live notifications and approval calls become available after activation. Callbacks have a four-second deadline and a 64-message queue. If one fails, Settings displays the error and offers Restart.

Review with AI accepts an Ollama-compatible server and model. Settings lists the Lua and JSON files to send before you choose **Send for review**. Binary assets and sources larger than 64 KiB are skipped. You can install without a review.
