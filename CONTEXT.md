# WatchOut

WatchOut is the Omarchy notification center. Users can extend it by installing packages from its settings.

## Language

**WatchOut plugin**  
An installed extension that adds features to WatchOut or changes its behavior.

**Plugin package**  
A file or ZIP imported through WatchOut settings to install a WatchOut plugin.

**Full desktop-account access**  
The trust granted on installation that lets a WatchOut plugin act with the installing user's desktop-account privileges.

## Relationships

- Installing a **Plugin package** creates a **WatchOut plugin**.
- Every installed **WatchOut plugin** receives **Full desktop-account access**.
- WatchOut settings communicate that trust before installation.

## Example dialogue

> **Developer:** If a user installs a Meeting Mode ZIP, can the plugin act outside WatchOut?
>
> **Domain expert:** Yes. Installing it grants the same desktop-account access the user has.

## Flagged ambiguities

- “Plugin” here means an extension installed into WatchOut. WatchOut itself is an Omarchy shell plugin, and the shell manages that separate lifecycle.
- “Remove completely” still needs a decision about changes a plugin makes outside WatchOut.
