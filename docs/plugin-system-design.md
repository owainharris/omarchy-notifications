# WatchOut plugin system

Settings owns the lifecycle of each WatchOut plugin. Omarchy continues to install and update WatchOut itself. Keep imported packages under `$XDG_DATA_HOME/watchout/plugins` and the registry, ownership records and recovery journal under `$XDG_STATE_HOME/watchout`, using the standard XDG defaults. A shell plugin checkout can then be replaced without losing installed packages or their order. Product terms and trust decisions are in [CONTEXT.md](../CONTEXT.md).

## Product scope

A plugin can be an entire workflow. It can subscribe to notifications and desktop events, decide which behavior WatchOut applies, keep its own data, offer controls and automate actions across Omarchy. A deployment plugin should be able to replace how WatchOut groups, presents and routes its build notifications, then connect those notifications to its own dashboard and workspace workflow.

The supported Lua API is the path for integration that survives WatchOut upgrades and that WatchOut can track for removal. It expands by domain: notification intake, history and delivery, drawer views and actions, Focus and routing, schedules and data sources, then desktop integrations such as workspaces, windows, apps, shortcuts and shell controls. Each domain should offer both observation and commands or overrides where meaningful. Keep the extension contract versioned so a plugin can combine these capabilities in one package. Plugins can also use their desktop-account access to call local programs, use Omarchy IPC or open their own windows.

V1 host-renders in-app plugin UI as agreed. Design the UI contract around replaceable views and named contributions so a future version can host richer presentation without making plugin authors depend on WatchOut's private QML IDs. Treat additional overrides and UI integrations as API growth. The v1 list below is the first supported set.

## Import, review and activation

1. **Import.** Settings opens the desktop file picker through the XDG FileChooser portal. Accept a local JSON manifest or ZIP with one root `plugin.json` and optional Lua source and assets. Copy the selected bytes into private staging and calculate their digest. A canceled picker returns to the installed list. [Portal OpenFile](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.FileChooser.html)
2. **Verify.** Parse data without running package code. Require a stable ID, name, version, host API major and well-typed contributions. A standalone manifest must be self-contained. ZIP references must resolve to packaged regular files. Use a maintained ZIP library, reject absolute or escaping paths, links and duplicate normalized names, and enforce entry, expanded-byte and manifest complexity limits while reading. Check entrypoint, referenced assets, rule fields and command IDs before enabling Install.
3. **Review once.** Show package identity, local source, version and declared changes. Say “Installing gives this plugin full access to your desktop account. It can read your files, run programs and change desktop settings.” Every package receives this trust. Verification covers format, compatibility and the bytes reviewed. It does not authenticate the publisher. One **Install** click activates those staged bytes. Show the current step (checking files, starting plugin, registering contributions), then the installed row and its status. On failure show the stage, offending file or field and cause, with retry or choose-file recovery.
   - **Optional AI review.** Offer **Review with AI** for the exact staged package. Review its manifest and source as data, without executing it. Look for what it reads, writes, launches or sends, including installation behavior and external changes that removal might leave behind. Show findings with file references, the package digest and any files the review skipped. Use a user-selected reviewer. When review sends files to an external service, show the files and destination and ask before sending. A user can open the package, review it independently or proceed directly to the same **Install** button. AI findings are advisory, and a missing or failed review leaves installation available.
4. **Activate.** Serialize lifecycle changes per ID. Prepare a version directory, compiled rules, UI and an isolated candidate copy of private state. For code packages, start the candidate worker only after review. Require a protocol handshake and successful initialization with host writes buffered and live effects unavailable. Commit the active generation, private-state pointer and ownership changes in one registry transaction, then publish one matching host snapshot. Queue external adapter work in the transaction and reconcile idempotently. Report activation complete only once required adapters succeed. Journal the previous generation until then so interrupted activation or adapter failure can restore it. Direct desktop operations by trusted Lua code fall outside this transaction.
5. **Update.** Importing an existing ID opens an explicit **Update** review showing installed and candidate versions, changed declarations and the full-access disclosure. Keep the installed generation serving during validation. At cutover, quiesce its callbacks and reconcile private writes made after staging, or abort and retry on conflict. Preserve order and settings. Failed verification, startup or cutover keeps or restores the working version and identifies which version is active. Reject stale reviews if the installed generation changed.

## Execution and delivery

Use Lua source for executable plugins, with one supervised worker process per active code package outside omarchy-shell. A manifest-only plugin needs no worker. The shell owns rendering, notification references and policy. Process separation lets it recover from a Lua crash or hang. Workers run as the desktop user. VS Code provides precedents for install-time trust and manifest contributions. Hammerspoon provides a Lua package and ZIP distribution model. [VS Code extension trust](https://code.visualstudio.com/docs/configure/extensions/extension-runtime-security) · [Contribution points](https://code.visualstudio.com/api/references/contribution-points) · [Hammerspoon Spoons](https://github.com/Hammerspoon/hammerspoon/blob/master/SPOONS.md)

Use versioned, size-limited newline-delimited JSON on private process pipes. Give logs a separate bounded stderr stream. Negotiate the API major before initialization. Correlate requests, replies and cancellation by ID. Bind identity and generation to the connection. Enforce deadlines and queue limits per worker. On a timeout, crash or persistent overflow, revoke that generation, terminate its worker and withdraw its active contributions. Show the reason and a restart action. Continue native delivery and other plugins. Reuse the process launch and completion handling patterns in [ActionProcess.qml](../components/ActionProcess.qml) and [action-runner](../bin/action-runner), with streaming framing for long-lived workers.

At activation, compile manifest rules into a bounded list of equality predicates over normalized app key, source, category, urgency and media flag. Fields in a match are ANDed. Omitted decisions abstain. A rule can decide banner and sound independently (on/off) and app coalescing (latest/stack). At intake capture one immutable priority and rule snapshot after identity and media normalization. Traverse active plugins in user order and rules in manifest order, filling each undecided behavior once. New installs go last. Reorder takes effect on the next intake. Settings should show which plugin supplied each effective override while preserving the user's underlying value.

Feed the coalescing decision into the existing signature/time-window check *before* scanning history. Preserve sender replacement and media identity semantics. Compute banner and sound against the native delivery defaults, overlay the winning fields, then publish and deliver once. Keep the existing protection against replaying a sound or automatic action on a coalesced update. Publish a read-only created/updated event after commit with the entry key, revision and effective decisions. Neither disk I/O nor a Lua round trip belongs on this path. A callback can affect subsequent events through supported commands. It cannot revise a delivery already made. Integration points are the replacement scan and delivery gates in [Service.qml](../Service.qml) and the policy functions in [Policy.js](../lib/Policy.js).

## Host API v1

The following Lua bindings are the proposed v1 contract. All host calls return a result or a typed error such as stale, denied, unavailable or invalid. The host tracks each registration and validates arguments on receipt. Package command IDs and resource IDs are local to their owner.

| Binding | Contract |
| --- | --- |
| `events.on(name, fn)` | Subscribe to committed notification.created, notification.updated or settings.changed events. Return a disposable subscription. Deliver immutable values in commit order per worker. |
| `commands.handle(id, fn)` | Attach a callback to a declared command. The host supplies a validated UI or shortcut invocation with an optional entry key and revision. |
| `ui.update(id, model)` | Replace values in a declared card, button, panel or settings view. The manifest supplies field types, labels, command references and package-relative assets. WatchOut renders text, controls, focus and theme using its own components. |
| `settings.get(key)` | Read a declared plugin setting. Host-rendered settings controls validate and persist user edits. |
| `storage.get(key)`, `storage.set(key, value)`, `storage.delete(key)` | Manage JSON values in this plugin's private data. |
| `notifications.post(model)` | Publish an owned notification. Host stamps its origin and routes display through normal policy. Exclude plugin-generated entries from plugin notification subscriptions and automatic actions to prevent cycles across plugins. |
| `shortcuts.register(id, combo, command)` | Register an owned binding through a narrow Omarchy adapter. Report collisions and unavailable integration. Reconcile generated bindings using the existing [shortcut helper](../bin/sync-shortcuts). |
| `approvals.resolve(key, revision, choice)` | Resolve an offered choice on a still-live approval. Check the user's per-plugin Automatic approval access at dispatch, match the current revision and consume the live handle once. A closed, replaced or already answered prompt returns stale. |

Only WatchOut settings can enable Automatic approval access. It starts off per plugin. Turning it off invalidates queued approval requests immediately. This switch governs the WatchOut API. Full desktop-account access applies in either state. Keep shell internals, QML objects and raw sender handles behind WatchOut adapters.

## Ownership and removal

Record owner ID, generation, resource kind, stable local ID and any external handle for each tracked contribution. Keep temporary subscriptions and pending request IDs in the generation's runtime ledger. Disable withdraws active rules and contributions and stops the worker while retaining package, settings and private data. On removal, first persist a removal intent and revoke dispatch. Cancel queued and in-flight calls, dispose handlers, stop managed process groups, and reject late replies by generation. A completed approval cannot be recalled. Let other plugins and the underlying settings immediately supply the vacated decisions.

Reconcile the owner's UI, shortcuts, posted entries, rules, caches, package versions, settings, opt-in and private storage to empty. Preserve shared files by regenerating just the managed bindings from the remaining owners. Retain the removal intent and outstanding handles across restart until cleanup succeeds. Show pending cleanup and its error if an adapter is unavailable. Explain in the removal dialog that direct file edits and other changes made outside WatchOut may remain.

## Acceptance fixtures

**Quiet Player** is a standalone file. Install it with this manifest and send a fresh notification from the matching desktop entry with banners and sound enabled. History gains one entry, with neither a banner nor a sound. An unrelated app follows its usual policy. Disable, restart WatchOut and resend to confirm native behavior. Re-enable and verify the rule returns without a worker.

```json
{
  "id": "example.quiet-player",
  "name": "Quiet Player",
  "version": "1.0.0",
  "api": 1,
  "rules": [
    {"match": {"appKey": "fixture-player"}, "decide": {"banner": false, "sound": false}}
  ]
}
```

**Build Desk** is a ZIP containing plugin.json, main.lua and assets/build.png. Declare a build panel, a “Show last result” command and shortcut, a text setting and a latest-coalescing rule for the fixture build app. Have Lua count committed build revisions in storage, update the panel and post one result on command. Send two matching notifications with the same signature. Expect one history entry with an increased revision and two ordered events. The result button and shortcut each post once without triggering the subscription. Under Focus, a matching banner-on decision shows the build alert. Add a second rule matching fixture-player with banner on. Move Build Desk above Quiet Player and verify only banner changes, while sound stays off.

Use a synthetic live prompt whose sender only records the answer. Expect denied by default, success once after enabling Build Desk's opt-in, and stale on replay. Revoke access before dispatch of a queued request and expect denied. Try an invalid ZIP and an update that fails initialization. Both leave the prior panel, data and shortcut usable. Kill a worker during a callback and verify another plugin still delivers. Remove during queued work, restart midway through cleanup, and verify no owned resource, pending call or private data survives. A direct edit to a disposable fixture file remains, as disclosed.

Add an end-to-end package review fixture. Stage a copy of Build Desk with a known filesystem write and outbound request in its source. Verify that review does not execute it, surfaces those behaviors when found, identifies the reviewed bytes, lists any skipped files and asks before sending source to an external reviewer. Change the source file after staging and verify that Install still targets only the reviewed copy. Skipping AI review leaves the same one-click install flow.

## Build order and open implementation details

1. Implement portal import, manifest checks, registry and recovery, rules, priority and settings management. Exercise Quiet Player, malformed imports and restart during removal.
2. Add ZIP staging, worker protocol, host-rendered UI, storage and shortcut adapters. Exercise Build Desk, competing rules, worker failure and interrupted updates.
3. Add gated live approval resolution and finish the cancellation, stale-generation and crash-recovery fixtures before releasing v1.

Prototype the portal binding on the supported Omarchy session. Select the archive library and registry transaction mechanism. The local Omarchy installation currently provides Lua 5.5.1. Test the helper against the Lua versions shipped by supported Omarchy builds before pinning the authoring baseline. Measure frame sizes, queue limits, callback timeouts and worst-case rule cost against notification bursts before fixing their numeric limits. Verify adapter rollback and private-state conflict handling with injected failures at each cutover step.
