local function render(count, result)
  assert(ui.update("build", {text = tostring(count) .. " revisions · " .. result}))
end
local function receive(event)
  if event.appKey ~= "fixture-build" then return end
  local count = (storage.get("count") or 0) + 1
  assert(storage.set("count", count))
  assert(storage.set("last", event.summary))
  render(count, event.summary)
end
events.on("notification.created", receive)
events.on("notification.updated", receive)
commands.handle("last", function()
  assert(notifications.post({summary=settings.get("title"), body=storage.get("last") or "No builds yet"}))
end)
assert(shortcuts.register("last", "SUPER + ALT + B", "last"))
render(storage.get("count") or 0, storage.get("last") or "No builds yet")
