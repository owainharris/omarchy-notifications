# WatchOut

WatchOut is the Omarchy notification center. Users can extend it by installing packages from its settings.

## Language

**WatchOut plugin**<br>
An installed extension that adds features to WatchOut or changes its behavior.

**Plugin package**<br>
A file or ZIP imported through WatchOut settings to install a WatchOut plugin.

**Full desktop-account access**<br>
The trust granted on installation that lets a WatchOut plugin act with the installing user's desktop-account privileges.

**Tracked contribution**<br>
A feature, setting, or resource registered through WatchOut and associated with the plugin that owns it.

**Plugin override**<br>
A decision from an active WatchOut plugin that takes precedence over a WatchOut setting for a supported behavior.

**Plugin priority**<br>
The user-editable order WatchOut uses when multiple active plugins override the same behavior.

**Plugin UI contribution**<br>
A card, button, panel, or settings field a plugin supplies for WatchOut to render.

**Automatic approval access**<br>
A per-plugin WatchOut setting allowing it to resolve a live approval through the WatchOut API.

**Package review**
An optional pre-install inspection of the staged plugin package by the user or their chosen AI reviewer.

## Relationships

- Installing a **Plugin package** creates a **WatchOut plugin**.
- Every installed **WatchOut plugin** receives **Full desktop-account access**.
- WatchOut settings communicate that trust before installation and offer **Package review** of the exact bytes staged for installation.
- A **WatchOut plugin** can implement a complete workflow by combining supported WatchOut and Omarchy integrations with direct desktop-account access.
- Active plugins may apply **Plugin overrides** by default. For example, an override can show a banner that a WatchOut Focus setting would otherwise silence.
- For each overridable behavior, the first active plugin in **Plugin priority** that supplies a decision wins. New plugins start at the bottom.
- In the first release, a **WatchOut plugin** extends the WatchOut interface through **Plugin UI contributions**, which WatchOut renders and tracks.
- **Automatic approval access** starts off for every plugin. Enabling it for one plugin gives that plugin access to the approval API. Its desktop-account trust is unchanged.
- Removing a **WatchOut plugin** deletes its installed package and private data and removes every **Tracked contribution** it owns.
- WatchOut reports that changes made directly outside its API may remain after removal.

## Example dialogue

> **Developer:** If a user installs a Meeting Mode ZIP, can the plugin act outside WatchOut?
>
> **Domain expert:** Yes. Installing it grants the same desktop-account access the user has.

> **Developer:** Does removing Meeting Mode also undo changes it made to Hyprland keybinds?
>
> **Domain expert:** WatchOut cleans up the keybinds it registered for Meeting Mode. Edits the plugin made directly to Hyprland may remain.

> **Developer:** Focus would silence a build alert, but Build Desk asks WatchOut to show it. What happens?
>
> **Domain expert:** Build Desk can override the Focus setting and show the alert.

## Flagged ambiguities

- “Plugin” here means an extension installed into WatchOut. WatchOut itself is an Omarchy shell plugin, and the shell manages that separate lifecycle.
- “Remove completely” covers the plugin and the resources WatchOut tracks for it. Changes made directly outside WatchOut are outside that cleanup.
