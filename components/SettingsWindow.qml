import QtQuick 6.11
import QtQuick.Controls as QQC
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "../lib/Policy.js" as Policy
import "../lib/Brand.js" as Brand

// Standalone Omarchy-native Settings Window for WatchOut (plugin id kudos.notifications).
// Seven panes (General, Focus & Workspaces, Apps & Rules, Webhooks, Actions,
// Appearance, Shortcuts) built from one system: a Section header above an
// elevated card of hairline-divided rows, with inline editors in their own
// card under the list they edit. Search, undo, Test Alert, and keyboard-first
// navigation work across all of them.
FloatingWindow {
  id: win
  required property var service

  title: Brand.NAME + " — Settings"
  visible: true
  color: win.sidebarBg
  implicitWidth: 960
  implicitHeight: 740
  minimumSize: Qt.size(820, 600)

  onVisibleChanged: {
    if (!visible && service) {
      Qt.callLater(function() { if (!win.visible && win.service) win.service.closeSettings() })
    }
  }

  // ------------------------------------------------------------------ state
  readonly property var d: service ? service.design : Policy.normalizeDesign({})
  readonly property var general: service && service.policy && service.policy.general ? service.policy.general : ({})
  readonly property var ws: service && service.policy && service.policy.workspace ? service.policy.workspace : ({ showOnSwitcher: true, badgeStyle: "Dot", mutedPages: [], currentPageOnly: false })
  readonly property var shortcuts: service && service.policy && service.policy.shortcuts ? service.policy.shortcuts : ({ muteAll: "SUPER + ALT + M", muteWorkspace: "SUPER + ALT + W" })
  readonly property var profiles: service && service.policy && service.policy.profiles ? service.policy.profiles : []
  readonly property var webhooksCfg: service && service.policy && service.policy.webhooks ? service.policy.webhooks : ({ enabled: false, port: 8787, baseUrl: "", items: [] })
  readonly property var webhookItems: webhooksCfg.items && webhooksCfg.items.length !== undefined ? webhooksCfg.items : []
  readonly property var webhookStatus: service && service.webhookStatus ? service.webhookStatus : ({ enabled: false, socketActive: false, serviceActive: false, port: 8787, tailscaleHost: "", funnelActive: false, funnelUrl: "", suggestedBaseUrl: "http://127.0.0.1:8787" })
  readonly property bool funnelOn: !!webhookStatus.funnelActive
  readonly property bool funnelErrorShown: !!(service && service.funnelError)
  readonly property string funnelSubtitle: {
    var st = webhookStatus
    if (funnelOn) return "On · " + String(st.funnelUrl || st.suggestedBaseUrl) + " is reachable from the internet and forwards to this computer."
    if (st.tailscaleInstalled === false) return "Tailscale isn't installed, so webhooks only work from this computer."
    if (st.tailscaleInstalled !== undefined && !st.tailscaleRunning) return "Tailscale isn't connected, so webhooks only work from this computer."
    return "Off · only this computer" + (st.tailscaleHost ? " and your tailnet" : "") + " can reach your webhooks. Start Funnel to receive them from services like GitHub."
  }
  // The Funnel error, or a warning when Funnel is on but nothing listens behind it.
  readonly property string funnelProblem: funnelErrorShown ? String(service.funnelError)
    : (funnelOn && !webhookStatus.socketActive ? "Funnel is on, but the listener is off, so requests from the internet get no answer." : "")
  readonly property string appVersion: service && service.manifest && service.manifest.version ? String(service.manifest.version) : "1.4"

  readonly property var paneGroupLabels: ["Notifications", "Automation", "Look"]
  readonly property var paneList: [
    { id: "general",    group: 0, glyph: "\u{f0493}", title: "General",            subtitle: "Notification types, banners, display, and history retention", keywords: "popups sound workspace badges style banner duration keep click copy body media thumbnails bar badge history days max items snooze" },
    { id: "focus",      group: 0, glyph: "\u{f0594}", title: "Focus & Workspaces", subtitle: "Automated quiet schedules, 6-page workspace muting, and profile hotkeys", keywords: "focus schedules timeline profiles night deep work workspace scope mute p1 p2 p3 p4 p5 p6 priority days" },
    { id: "apps",       group: 0, glyph: "\u{f003b}", title: "Apps & Rules",       subtitle: "Per-app mute, stacking vs coalescing, and Focus allowlist", keywords: "apps rules mute coalesce stack allow focus break through" },
    { id: "actions",    group: 1, glyph: "\u{f140c}", title: strings.t("actions.pane.title"), subtitle: strings.t("actions.pane.subtitle"), keywords: "actions automation rules run auto trigger match regex script ai agent approve clipboard copy forward webhook cooldown rate limit" },
    { id: "webhooks",   group: 1, glyph: "\u{f0628}", title: "Webhooks",           subtitle: "Turn requests from other services into notifications, privately or through Tailscale Funnel", keywords: "webhooks http listener tailscale funnel auth header hmac secret capture sample mapping template filter" },
    { id: "plugins",    group: 1, glyph: "\u{f0431}", title: "Plugins",            subtitle: "Install local Lua packages and manage execution priority", keywords: "lua import zip plugins extensions approval" },
    { id: "appearance", group: 2, glyph: "\u{f03d8}", title: "Appearance",         subtitle: "Card style, theme, bar icon, drawer layout, and density", keywords: "card style modern system retro synthwave neon terminal glow bar icon bell eye radar mark theme color mode omarchy dark light custom swatches eyedropper drawer background opacity animation fan slide scale none density compact balanced airy border subtle none reset" },
    { id: "shortcuts",  group: 2, glyph: "\u{f030c}", title: "Shortcuts",          subtitle: "Global Hyprland keybindings and active profile hotkeys", keywords: "shortcuts hotkeys keybindings hyprland mute all workspace profile" }
  ]

  property bool profDeleteArmed: false
  property bool resetDesignArmed: false
  Timer { id: profDelTimer; interval: 3500; onTriggered: win.profDeleteArmed = false }
  Timer { id: resetArmTimer; interval: 3500; onTriggered: win.resetDesignArmed = false }

  property string activePane: service && service.settingsPane ? service.settingsPane : "general"
  property var paneHistory: [activePane]
  property int historyIdx: 0
  property string searchQuery: ""
  property bool helpOpen: false
  property var draft: null
  property var hookDraft: null
  property string hookSecretInput: ""
  property bool hookHasSecret: false
  property string hookMapTarget: "summary"
  property var activeHookInput: null
  property bool showSampleHeaders: false
  // Two-step confirm for destructive editor actions ("rotate" | "delete").
  property string hookArmed: ""
  property var hookSample: null
  property int captureCountdown: 0
  property bool pickingColor: false
  property string testAlertNotice: ""

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }

  // ---- Actions editor state
  property var actDraft: null
  property string actArmed: ""
  property string actFormError: ""
  property string actSecretInput: ""
  property bool actRemoveSecret: false   // "Remove" is staged until Save
  property bool actSaving: false
  property string actNewScript: ""
  property string actTestState: ""      // "" | "pending" | "pass" | "fail"
  property int actTestSeq: 0
  property string actSampleKey: ""      // a recent entry key, or "" for custom text
  property string actSampleSummary: ""
  property string actSampleBody: ""
  property var actSkills: []
  property double actNow: Date.now()
  readonly property var actionRules: service && service.policy && service.policy.actions && service.policy.actions.rules ? service.policy.actions.rules : []
  readonly property var actionApprovals: service && service.actionApprovals ? service.actionApprovals : []
  readonly property var actionScripts: service && service.actionScripts ? service.actionScripts : []
  readonly property var actPlaceholders: ["summary", "body", "app", "urgency", "source"]
  readonly property var actRecentSamples: {
    var out = []
    var list = service && service.entries ? service.entries : []
    for (var i = 0; i < list.length && out.length < 5; i++) {
      if (list[i].origin !== "action" && list[i].key) out.push(list[i])
    }
    return out
  }
  readonly property var actSkillMatches: {
    if (!actDraft) return []
    var q = String(actDraft.skill || "").trim().toLowerCase()
    var out = []
    for (var i = 0; i < actSkills.length && out.length < 8; i++) {
      var s = String(actSkills[i])
      if (s.toLowerCase() === q) return []
      if (!q || s.toLowerCase().indexOf(q) >= 0) out.push(s)
    }
    return out
  }
  readonly property string actScriptsDir: {
    var base = String(Quickshell.env("XDG_DATA_HOME") || "")
    return (base ? base : String(Quickshell.env("HOME") || "~") + "/.local/share") + "/watchout/actions"
  }

  Process {
    id: actSkillProbe
    command: [decodeURIComponent(Qt.resolvedUrl("../bin/send-to-agent").toString().replace(/^file:\/\//, "")), "--skills"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var list = JSON.parse(text)
          win.actSkills = list && list.length !== undefined ? list.filter(function(s) { return /^[\w.-]+$/.test(String(s)) }) : []
        } catch (_) { win.actSkills = [] }
      }
    }
  }

  Timer {
    interval: 1000
    repeat: true
    running: win.activePane === "actions" && win.actionApprovals.length > 0
    onTriggered: win.actNow = Date.now()
  }

  Timer {
    id: actArmTimer
    interval: 3500
    onTriggered: win.actArmed = ""
  }

  readonly property var hookSampleBodyFields: {
    if (!hookSample || !hookSample.fields || hookSample.fields.length === undefined) return []
    var out = []
    for (var i = 0; i < hookSample.fields.length; i++) {
      var f = hookSample.fields[i]
      if (String(f.path || "").indexOf("headers.") !== 0) out.push(f)
    }
    return out
  }

  readonly property var hookSampleHeaderFields: {
    if (!hookSample || !hookSample.fields || hookSample.fields.length === undefined) return []
    var out = []
    for (var i = 0; i < hookSample.fields.length; i++) {
      var f = hookSample.fields[i]
      if (String(f.path || "").indexOf("headers.") === 0) out.push(f)
    }
    return out
  }

  readonly property var hookSampleCtx: {
    var ctx = { body: {}, query: {}, headers: {} }
    if (!hookSample || !hookSample.fields || hookSample.fields.length === undefined) return ctx
    for (var i = 0; i < hookSample.fields.length; i++) {
      var f = hookSample.fields[i]
      var parts = String(f.path || "").split(".")
      if (parts.length < 2) continue
      var cur = ctx
      for (var j = 0; j < parts.length - 1; j++) {
        if (!cur[parts[j]] || typeof cur[parts[j]] !== "object") cur[parts[j]] = {}
        cur = cur[parts[j]]
      }
      cur[parts[parts.length - 1]] = f.value !== undefined ? f.value : f.preview
    }
    return ctx
  }

  // Rendered click URL for the live preview; mirrors WebhookEngine.safeUrl.
  readonly property string hookPreviewUrlRaw: hookDraft ? Policy.renderTemplate(hookDraft.mapping.url, hookSampleCtx) : ""
  readonly property bool hookPreviewUrlOk: /^https?:\/\/[^\s\\\x00-\x1f]+$/i.test(hookPreviewUrlRaw)

  // "" when no filter is set, otherwise "pass" or "drop" for the captured sample.
  readonly property string hookFilterVerdict: {
    if (!hookDraft || !hookSample) return ""
    var p = String(hookDraft.filterPath || "").trim()
    if (!p) return ""
    return Policy.evaluateFilters([{ path: p, op: hookDraft.filterOp || "eq", value: String(hookDraft.filterValue || "") }], hookSampleCtx) ? "pass" : "drop"
  }

  readonly property string liveHookToken: {
    if (!hookDraft) return ""
    for (var i = 0; i < webhookItems.length; i++) {
      if (String(webhookItems[i].id) === String(hookDraft.id)) return String(webhookItems[i].token || "")
    }
    return String(hookDraft.token || "")
  }

  Component.onCompleted: {
    setGroupCollapsed(paneGroup(activePane), false)
    paneEntered(activePane)
  }

  // Refresh what a pane shows from outside the policy when it opens.
  function paneEntered(id) {
    if (!service) return
    if (id === "webhooks") service.refreshWebhookStatus()
    if (id === "actions") service.listActionScripts()
  }

  Timer {
    id: capturePollTimer
    interval: 1000
    repeat: true
    running: win.captureCountdown > 0 && win.hookDraft !== null
    onTriggered: {
      win.captureCountdown = Math.max(0, win.captureCountdown - 1)
      if (win.service && win.hookDraft && win.hookDraft.id) {
        var targetId = win.hookDraft.id
        win.service.readWebhookSampleAsync(targetId, function(s) {
          if (!win.hookDraft || win.hookDraft.id !== targetId) return
          if (s && s.capturedAt && (!win.hookSample || s.capturedAt !== win.hookSample.capturedAt)) {
            win.hookSample = s
            win.captureCountdown = 0
            win.testAlertNotice = "Sample captured (" + (s.fields ? s.fields.length : 0) + " fields)"
            noticeTimer.restart()
          }
        })
      }
    }
  }

  function effectiveWebhookBaseUrl() {
    var b = String(webhooksCfg.baseUrl || "").trim()
    if (b) return b.replace(/\/+$/, "")
    var sug = String(webhookStatus.suggestedBaseUrl || "").trim()
    if (sug) return sug.replace(/\/+$/, "")
    return "http://127.0.0.1:" + Number(webhooksCfg.port || 8787)
  }

  function webhookFullUrl(token) {
    return effectiveWebhookBaseUrl() + "/hooks/" + String(token || "<saving…>")
  }

  function createNewWebhook() {
    if (!service) return
    var id = service.upsertWebhook({
      name: "New Webhook",
      enabled: true,
      authMode: "none",
      authHeader: "X-Webhook-Key",
      hmacHeader: "X-Hub-Signature-256",
      hmacPrefix: "sha256=",
      mapping: { app: "", summary: "{{body.title}}", body: "{{body.message}}", urgency: "normal", url: "", groupKey: "", workspace: 0, icon: "" },
      filters: []
    })
    if (!id) return
    Qt.callLater(function() {
      for (var i = 0; i < win.webhookItems.length; i++) {
        if (win.webhookItems[i].id === id) { win.editWebhook(win.webhookItems[i]); break }
      }
    })
  }

  // Drop keyboard focus first so a focused field commits to the draft it
  // belongs to, instead of keeping stale text when the draft is swapped.
  function releaseHookFocus() {
    activeHookInput = null
    focusScope.forceActiveFocus()
  }

  function closeHookEditor() {
    releaseHookFocus()
    hookDraft = null
    hookSecretInput = ""
    hookArmed = ""
    captureCountdown = 0
  }

  function setHookField(key, v) {
    if (!hookDraft || hookDraft[key] === v) return
    var d2 = JSON.parse(JSON.stringify(hookDraft))
    d2[key] = v
    hookDraft = d2
  }

  function setHookMapping(key, v) {
    if (!hookDraft || hookDraft.mapping[key] === v) return
    var d2 = JSON.parse(JSON.stringify(hookDraft))
    d2.mapping[key] = v
    hookDraft = d2
  }

  function armHook(action) {
    hookArmed = action
    hookArmTimer.restart()
  }

  function editWebhook(h) {
    releaseHookFocus()
    var m = h.mapping || {}
    var f0 = (h.filters && h.filters.length > 0) ? h.filters[0] : { path: "", op: "eq", value: "" }
    hookDraft = {
      id: String(h.id || ""),
      name: String(h.name || "Webhook"),
      token: String(h.token || ""),
      enabled: h.enabled !== false,
      authMode: String(h.authMode || "none"),
      authHeader: String(h.authHeader || "X-Webhook-Key"),
      hmacHeader: String(h.hmacHeader || "X-Hub-Signature-256"),
      hmacPrefix: String(h.hmacPrefix || "sha256="),
      mapping: {
        app: String(m.app || ""),
        summary: String(m.summary || ""),
        body: String(m.body || ""),
        urgency: String(m.urgency || "normal"),
        url: String(m.url || ""),
        groupKey: String(m.groupKey || ""),
        workspace: Number(m.workspace || 0),
        icon: String(m.icon || "")
      },
      filterPath: String(f0.path || ""),
      filterOp: String(f0.op || "eq"),
      filterValue: String(f0.value || "")
    }
    hookSecretInput = ""
    hookHasSecret = false
    hookArmed = ""
    hookMapTarget = "summary"
    activeHookInput = null
    showSampleHeaders = false
    captureCountdown = 0
    hookSample = null
    if (service && hookDraft.id) {
      var hid = hookDraft.id
      service.readWebhookSampleAsync(hid, function(s) { if (win.hookDraft && win.hookDraft.id === hid) win.hookSample = s })
      service.hasWebhookSecret(hid, function(has) { if (win.hookDraft && win.hookDraft.id === hid) win.hookHasSecret = !!has })
    }
    scrollToWebhookEditor()
  }

  function scrollToWebhookEditor() { scrollToItem(webhookEditorCard) }

  function shellSingleQuote(s) {
    return "'" + String(s || "").replace(/'/g, "'\\''") + "'"
  }

  function insertSampleField(pathStr) {
    if (!hookDraft) return
    var k = hookMapTarget || "summary"
    var tok = k === "filterPath" ? pathStr : ("{{" + pathStr + "}}")
    if (activeHookInput && typeof activeHookInput.insertToken === "function") {
      if (k === "filterPath") activeHookInput.setDirectText(tok)
      else activeHookInput.insertToken(tok)
      return
    }
    if (k === "filterPath") {
      setHookField("filterPath", tok)
    } else {
      var cur = String(hookDraft.mapping[k] || "")
      setHookMapping(k, cur ? (cur + (/\s$/.test(cur) ? "" : " ") + tok) : tok)
    }
  }

  readonly property var hookFieldLabels: ({
    summary: "Summary",
    body: "Body",
    app: "App name",
    url: "Click URL",
    groupKey: "Group key",
    icon: "Icon name",
    filterPath: "Filter path"
  })

  Timer {
    id: hookArmTimer
    interval: 3500
    onTriggered: win.hookArmed = ""
  }

  Timer {
    id: noticeTimer
    interval: 3500
    onTriggered: win.testAlertNotice = ""
  }

  Connections {
    target: win.service
    function onSettingsPaneChanged() {
      if (win.service && win.service.settingsPane && win.service.settingsPane !== win.activePane) {
        win.navigateTo(win.service.settingsPane)
      }
    }
  }

  function navigateTo(paneId) {
    var id = String(paneId || "general")
    setGroupCollapsed(paneGroup(id), false)
    if (id === activePane) return
    activePane = id
    if (service && service.settingsPane !== id) service.settingsPane = id
    paneEntered(id)
    var nextHist = paneHistory.slice(0, historyIdx + 1)
    nextHist.push(id)
    paneHistory = nextHist
    historyIdx = nextHist.length - 1
    contentFlick.contentY = 0
  }

  function goBack() {
    if (historyIdx <= 0) return
    historyIdx = historyIdx - 1
    activePane = paneHistory[historyIdx]
    setGroupCollapsed(paneGroup(activePane), false)
    if (service && service.settingsPane !== activePane) service.settingsPane = activePane
    paneEntered(activePane)
    contentFlick.contentY = 0
  }

  function goForward() {
    if (historyIdx >= paneHistory.length - 1) return
    historyIdx = historyIdx + 1
    activePane = paneHistory[historyIdx]
    setGroupCollapsed(paneGroup(activePane), false)
    if (service && service.settingsPane !== activePane) service.settingsPane = activePane
    paneEntered(activePane)
    contentFlick.contentY = 0
  }

  readonly property var currentPaneMeta: {
    for (var i = 0; i < paneList.length; i++) {
      if (paneList[i].id === activePane) return paneList[i]
    }
    return paneList[0]
  }

  function matchesSearch(text) {
    var q = String(searchQuery || "").trim().toLowerCase()
    if (!q) return true
    return String(text || "").toLowerCase().indexOf(q) >= 0
  }

  function paneHasMatch(meta) {
    var q = String(searchQuery || "").trim().toLowerCase()
    if (!q) return false
    return (meta.title + " " + meta.subtitle + " " + meta.keywords).toLowerCase().indexOf(q) >= 0
  }

  // ------------------------------------------------------------------ sidebar groups
  // Collapsed groups live on the service so they survive closing the window.
  property var localCollapsedGroups: []
  readonly property bool serviceKeepsGroups: !!service && service.settingsCollapsedGroups !== undefined
  readonly property var collapsedGroups: serviceKeepsGroups ? service.settingsCollapsedGroups : localCollapsedGroups

  function isGroupCollapsed(group) { return collapsedGroups.indexOf(group) >= 0 }

  function setGroupCollapsed(group, collapsed) {
    if (isGroupCollapsed(group) === !!collapsed) return
    var next = collapsedGroups.filter(function(g) { return g !== group })
    if (collapsed) next.push(group)
    if (serviceKeepsGroups) service.settingsCollapsedGroups = next
    else localCollapsedGroups = next
  }

  function paneGroup(paneId) {
    for (var i = 0; i < paneList.length; i++) if (paneList[i].id === paneId) return paneList[i].group
    return -1
  }

  // ------------------------------------------------------------------ apps
  // Your apps: seen in notifications, or given rules (custom names included).
  // Installed apps: the rest of Omarchy's Apps list, kept in place when a rule
  // is set so rows don't jump.
  readonly property var installedList: service && service.installedApps ? service.installedApps : []
  readonly property var installedKeys: {
    var m = Object.create(null)
    for (var i = 0; i < installedList.length; i++) m[installedList[i].appKey] = true
    return m
  }
  readonly property var yourApps: {
    var apps = service && service.knownApps ? service.knownApps : []
    return apps.filter(function(a) { return a.seen || !installedKeys[a.appKey] })
  }
  readonly property var installedRows: {
    var seen = Object.create(null)
    var apps = service && service.knownApps ? service.knownApps : []
    for (var i = 0; i < apps.length; i++) if (apps[i].seen) seen[apps[i].appKey] = true
    return installedList.filter(function(a) { return !seen[a.appKey] })
  }
  readonly property var actionSenders: {
    var rows = []
    for (var app of installedList)
      rows.push({key: app.appKey, name: app.appName, group: Policy.appGroupLabel(app.group)})

    // Webhook-only senders have their own source selector.
    var desktopKeys = Object.create(null)
    for (var entry of (service && service.entries || [])) {
      if (!Policy.entrySource(entry))
        desktopKeys[Policy.normalizeAppKey(entry.desktopEntry, entry.app)] = true
    }
    var configured = service && service.policy && service.policy.apps || {}
    for (var sender of yourApps) {
      if (!installedKeys[sender.appKey] && (desktopKeys[sender.appKey] || Object.prototype.hasOwnProperty.call(configured, sender.appKey)))
        rows.push({key: sender.appKey, name: sender.appName, group: strings.t("actions.source.senders")})
    }
    return rows
  }

  function senderName(key) {
    var row = actionSenders.find(function(s) { return s.key === key })
    return row ? row.name : key
  }

  function pickActionSource() {
    if (!actDraft || sourcePicker.running) return
    var webhook = actDraft.source === "webhook"
    var rows = webhook ? [{key: "", name: strings.t("actions.source.anyWebhook"), group: ""}]
      .concat(webhookItems.map(function(h) { return {key: h.id, name: h.name, group: ""} })) : actionSenders
    if (!rows.length) return
    var options = []
    var keys = Object.create(null)
    for (var row of rows) {
      var label = String(row.name || row.key).replace(/[\x00-\x1f\x7f]/g, " ").trim()
      var detail = [row.group, row.key].filter(Boolean).join(" · ").replace(/[\x00-\x1f\x7f]/g, " ")
      var value = detail ? label + "\t" + detail : label
      keys[value] = row.key
      options.push("\t" + value)
    }
    sourcePicker.keys = keys
    sourcePicker.draftId = actDraft.id
    sourcePicker.source = actDraft.source
    sourcePicker.command = ["omarchy-menu-select", strings.t(webhook ? "actions.source.pickWebhook" : "actions.source.pickSender")].concat(options)
    sourcePicker.running = true
  }

  Process {
    id: sourcePicker
    property var keys: ({})
    property string draftId: ""
    property string source: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var value = text.replace(/\r?\n$/, "")
        if (win.actDraft && win.actDraft.id === sourcePicker.draftId && win.actDraft.source === sourcePicker.source
            && Object.prototype.hasOwnProperty.call(sourcePicker.keys, value))
          win.setAct(sourcePicker.source === "webhook" ? "webhookId" : "appKey", sourcePicker.keys[value])
      }
    }
    onExited: function(code) {
      if (code > 1 && win.actDraft && win.actDraft.id === draftId && win.actDraft.source === source)
        win.actFormError = strings.t("actions.source.menuError")
    }
  }

  property string appFilter: ""
  readonly property var filteredInstalledRows: {
    var q = appFilter.trim().toLowerCase()
    if (!q) return installedRows
    return installedRows.filter(function(a) {
      return a.appName.toLowerCase().indexOf(q) >= 0
        || a.appKey.indexOf(q) >= 0
        || Policy.appGroupLabel(a.group).toLowerCase().indexOf(q) >= 0
    })
  }
  readonly property var installedAppGroups: Policy.groupInstalledApps(filteredInstalledRows)

  // Collapsed Installed apps categories live on the service so they survive closing the window.
  property var localCollapsedAppGroups: []
  readonly property bool serviceKeepsAppGroups: !!service && service.settingsCollapsedAppGroups !== undefined
  readonly property var collapsedAppGroups: serviceKeepsAppGroups ? service.settingsCollapsedAppGroups : localCollapsedAppGroups

  function isAppGroupCollapsed(groupId) { return collapsedAppGroups.indexOf(groupId) >= 0 }

  function setAppGroupCollapsed(groupId, collapsed) {
    if (isAppGroupCollapsed(groupId) === !!collapsed) return
    var next = collapsedAppGroups.filter(function(g) { return g !== groupId })
    if (collapsed) next.push(groupId)
    if (serviceKeepsAppGroups) service.settingsCollapsedAppGroups = next
    else localCollapsedAppGroups = next
  }

  property bool appAddOpen: false
  property string appAddName: ""
  property string appAddError: ""

  function openAppAdd() {
    appAddOpen = true
    appAddName = ""
    appAddError = ""
    scrollToItem(appAddCard)
    Qt.callLater(function() { if (appAddCard.visible) appAddInput.focusInput() })
  }

  function closeAppAdd() {
    appAddOpen = false
    appAddName = ""
    appAddError = ""
  }

  function submitAppAdd() {
    if (!service) return
    var err = service.addCustomApp(appAddName)
    if (err) { appAddError = err; return }
    closeAppAdd()
  }

  // ------------------------------------------------------------------ setting-level search
  // While searching, the sidebar lists each pane that matches with the
  // settings inside it that match, read from the rows the panes render.
  property var searchResults: []
  property int searchCount: 0
  property int searchCursor: 0
  // The query the results were built for; the empty note waits for it.
  property string searchResultsFor: ""

  onSearchQueryChanged: Qt.callLater(rebuildSearchResults)
  // Rows come and go with the policy and the apps seen; keep results current.
  Connections {
    target: win.service
    function onPolicyChanged() { if (win.searching) Qt.callLater(win.rebuildSearchResults) }
    function onKnownAppsChanged() { if (win.searching) Qt.callLater(win.rebuildSearchResults) }
  }

  function paneItem(paneId) {
    var kids = mainCol.children
    for (var i = 0; i < kids.length; i++) if (kids[i].paneId === paneId) return kids[i]
    return null
  }

  // Rows are anything with a title and searchText. Inline editor Cards are
  // skipped; a Section without rows stands for itself.
  function collectSearchRows(node, out) {
    var kids = node && node.children ? node.children : []
    for (var i = 0; i < kids.length; i++) {
      var k = kids[i]
      if (k.emphasized !== undefined && k.vpad !== undefined) continue
      if (k.searchText !== undefined && typeof k.title === "string") {
        if (k.title.length > 0) out.push({ title: k.title, searchText: String(k.searchText), item: k })
        continue
      }
      if (k.cardVisible !== undefined && k.keywords !== undefined) {
        var before = out.length
        collectSearchRows(k, out)
        if (out.length === before && String(k.title || "").length > 0)
          out.push({ title: String(k.title), searchText: k.title + " " + k.keywords, item: k })
        continue
      }
      collectSearchRows(k, out)
    }
  }

  function rebuildSearchResults() {
    var sameQuery = searchResultsFor === searchQuery
    searchResultsFor = searchQuery
    if (!searching) {
      searchResults = []
      searchCount = 0
      searchCursor = 0
      return
    }
    var groups = []
    var idx = 0
    for (var i = 0; i < paneList.length; i++) {
      var meta = paneList[i]
      var all = []
      collectSearchRows(paneItem(meta.id), all)
      var rows = all.filter(function(r) { return matchesSearch(r.searchText) })
      if (rows.length === 0 && !paneHasMatch(meta)) continue
      var g = { pane: meta.id, title: meta.title, glyph: meta.glyph, headIndex: idx++, rows: [] }
      for (var r = 0; r < rows.length; r++) g.rows.push({ title: rows[r].title, item: rows[r].item, index: idx++ })
      groups.push(g)
    }
    searchResults = groups
    searchCount = idx
    searchCursor = sameQuery ? Math.min(searchCursor, Math.max(0, idx - 1)) : 0
  }

  function moveSearchCursor(step) {
    if (searchCount === 0) return
    searchCursor = Math.max(0, Math.min(searchCount - 1, searchCursor + step))
  }

  // Scroll the sidebar just enough to show a search result.
  function revealInNav(item) {
    var y = item.mapToItem(resultsCol, 0, 0).y
    if (y < navFlick.contentY) navFlick.contentY = y
    else if (y + item.height > navFlick.contentY + navFlick.height)
      navFlick.contentY = Math.min(y + item.height - navFlick.height, Math.max(0, navFlick.contentHeight - navFlick.height))
  }

  function activateSearchCursor() {
    for (var i = 0; i < searchResults.length; i++) {
      var g = searchResults[i]
      if (g.headIndex === searchCursor) { openSearchResult(g.pane, null); return }
      for (var j = 0; j < g.rows.length; j++)
        if (g.rows[j].index === searchCursor) { openSearchResult(g.pane, g.rows[j].item); return }
    }
  }

  // Open a result's pane, keep the search so the pane stays filtered, and
  // bring the matching row into view.
  function openSearchResult(paneId, item) {
    navigateTo(paneId)
    if (item) scrollToItem(item)
  }

  // ------------------------------------------------------------------ tooltips
  property bool tipShown: false
  property double tipHiddenAt: 0
  Timer {
    id: tipTimer
    interval: 500
    onTriggered: win.tipShown = true
  }

  // A tooltip opens after a 500ms hover; moving straight to another one
  // opens it at once.
  function tipEnter(item, label, keyHint, side) {
    tip.anchorItem = item
    tip.label = label
    tip.keyHint = keyHint || ""
    tip.side = side || "below"
    if (tipShown || Date.now() - tipHiddenAt < 300) {
      tipTimer.stop()
      tipShown = true
    } else {
      tipTimer.restart()
    }
  }

  function tipExit(item) {
    if (item && tip.anchorItem !== item) return
    tipTimer.stop()
    if (tipShown) tipHiddenAt = Date.now()
    tipShown = false
  }

  // ------------------------------------------------------------------ actions
  // The editor works on a flat draft so switching action type or source keeps
  // what was typed for the others; actionRuleFromDraft builds the policy shape.
  readonly property string actDefaultMapping: JSON.stringify({ summary: "{{summary}}", body: "{{body}}", app: "{{app}}", urgency: "{{urgency}}" }, null, 2)

  function actionDraftFrom(r, isNew) {
    var m = r.match || {}, t = m.text || {}, a = r.action || {}
    var noText = !t.value && t.mode !== "regex"
    return {
      isNew: isNew,
      id: String(r.id),
      name: String(r.name || ""),
      enabled: r.enabled !== false,
      autoRun: r.autoRun === true,
      cooldownSec: Math.round(Number(r.cooldownMs === undefined ? 10000 : r.cooldownMs) / 1000),
      maxPerMinute: Number(r.maxPerMinute === undefined ? 6 : r.maxPerMinute),
      source: String(m.source || "any"),
      appKey: String(m.appKey || ""),
      webhookId: String(m.webhookId || ""),
      urgency: String(m.urgency || "any"),
      textField: String(t.field || "text"),
      textMode: noText ? "none" : String(t.mode || "contains"),
      textValue: String(t.value || ""),
      filters: (m.filters || []).map(function(f) { return { path: String(f.path), op: String(f.op), value: String(f.value || "") } }),
      type: String(a.type || "default-ai"),
      aiTemplate: a.type === "default-ai" ? String(a.template || "") : strings.t("actions.default.aiTemplate"),
      skill: a.type === "default-ai" ? String(a.skill || "") : "",
      clipTemplate: a.type === "clipboard" ? String(a.template || "") : "{{summary}} · {{body}}",
      scriptRoot: a.type === "script" ? String(a.root || "user") : "user",
      scriptName: a.type === "script" ? String(a.name || "") : "",
      url: a.type === "webhook-forward" ? String(a.url || "") : "",
      mappingText: a.type === "webhook-forward" ? JSON.stringify(a.mapping || {}, null, 2) : actDefaultMapping,
      header: a.type === "webhook-forward" ? String(a.header || "") : "",
      savedHeader: a.type === "webhook-forward" ? String(a.header || "") : ""
    }
  }

  function openActionDraft(d) {
    releaseHookFocus()
    sourcePicker.draftId = ""
    actDraft = d
    actArmed = ""
    actFormError = ""
    actSecretInput = ""
    actRemoveSecret = false
    actNewScript = ""
    resetActTest()
    actSampleKey = actRecentSamples.length > 0 ? String(actRecentSamples[0].key) : ""
    if (service) service.listActionScripts()
    if (actSkills.length === 0 && !actSkillProbe.running) actSkillProbe.running = true
    scrollToItem(actionEditorCard)
  }

  function newActionRule() {
    openActionDraft(actionDraftFrom({ id: "action-" + Date.now(), name: "", match: {}, action: { type: "default-ai", template: strings.t("actions.default.aiTemplate") } }, true))
  }

  function editActionRule(r) { openActionDraft(actionDraftFrom(r, false)) }

  function closeActionEditor() {
    releaseHookFocus()
    sourcePicker.draftId = ""
    actDraft = null
    actArmed = ""
    actFormError = ""
    actSecretInput = ""
    actRemoveSecret = false
    resetActTest()
  }

  function setAct(key, v) {
    if (!actDraft || actDraft[key] === v) return
    var d2 = JSON.parse(JSON.stringify(actDraft))
    d2[key] = v
    actDraft = d2
    actFormError = ""
    resetActTest()
  }

  // Drops any pending test result: it belongs to the draft or sample before the change.
  function resetActTest() {
    actTestSeq++
    actTestState = ""
  }

  function setActFilter(i, key, v) {
    if (!actDraft || !actDraft.filters[i] || actDraft.filters[i][key] === v) return
    var list = JSON.parse(JSON.stringify(actDraft.filters))
    list[i][key] = v
    setAct("filters", list)
  }

  function addActFilter() {
    if (!actDraft || actDraft.filters.length >= 6) return
    setAct("filters", actDraft.filters.concat([{ path: "", op: "eq", value: "" }]))
  }

  function removeActFilter(i) {
    if (!actDraft) return
    var list = actDraft.filters.slice()
    list.splice(i, 1)
    setAct("filters", list)
  }

  function insertIntoTemplate(key, tok) {
    if (!actDraft) return
    var cur = String(actDraft[key] || "")
    setAct(key, cur ? (cur + (/\s$/.test(cur) ? "" : " ") + tok) : tok)
  }

  // Returns { rule } or { error } with a message the user can act on.
  function actionRuleFromDraft(d) {
    var name = String(d.name || "").trim()
    if (!name) return { error: strings.t("actions.error.name") }
    if (d.source === "app" && !d.appKey) return { error: strings.t("actions.error.app") }
    var text = { field: "text", mode: "contains", value: "" }
    if (d.textMode !== "none") {
      if (!String(d.textValue).length) return { error: strings.t("actions.error.text") }
      if (d.textMode === "regex") {
        try { new RegExp(d.textValue, "i") } catch (_) { return { error: strings.t("actions.error.regex") } }
      }
      text = { field: d.textField, mode: d.textMode, value: String(d.textValue) }
    }
    var filters = []
    if (d.source === "webhook") {
      for (var i = 0; i < d.filters.length; i++) {
        var f = d.filters[i]
        if (!String(f.path || "").trim()) return { error: strings.t("actions.error.filterPath") }
        filters.push({ path: String(f.path).trim(), op: f.op, value: f.op === "exists" ? "" : String(f.value || "") })
      }
    }
    var action
    if (d.type === "default-ai") {
      if (!String(d.aiTemplate).trim()) return { error: strings.t("actions.error.template") }
      if (d.skill && !/^[\w.-]+$/.test(d.skill)) return { error: strings.t("actions.error.skill") }
      if (d.skill && actSkills.length > 0 && actSkills.indexOf(d.skill) < 0) return { error: strings.t("actions.error.skillMissing").arg(d.skill) }
      action = { type: "default-ai", template: String(d.aiTemplate), skill: String(d.skill || "") }
    } else if (d.type === "clipboard") {
      if (!String(d.clipTemplate).trim()) return { error: strings.t("actions.error.template") }
      action = { type: "clipboard", template: String(d.clipTemplate) }
    } else if (d.type === "script") {
      if (!d.scriptName) return { error: strings.t("actions.error.script") }
      action = { type: "script", root: d.scriptRoot, name: d.scriptName }
    } else {
      var url = String(d.url || "").trim()
      var header = String(d.header || "").trim()
      if (!/^https?:\/\/[^\s\\{}]+$/i.test(url)) return { error: strings.t("actions.error.url") }
      if (header && !/^(https:\/\/|http:\/\/(localhost|127\.0\.0\.1|\[::1\])([:/?#]|$))/i.test(url)) return { error: strings.t("actions.error.https") }
      if (header && !/^[A-Za-z0-9-]+$/.test(header)) return { error: strings.t("actions.error.header") }
      // The runner can't report whether a secret exists, so one is required whenever the header is new.
      var mapping
      try { mapping = JSON.parse(String(d.mappingText || "{}")) } catch (_) { mapping = null }
      if (!mapping || typeof mapping !== "object" || mapping.length !== undefined) return { error: strings.t("actions.error.mapping") }
      action = { type: "webhook-forward", url: url, mapping: mapping, header: header }
    }
    return { rule: {
      id: d.id, name: name, enabled: d.enabled, autoRun: d.autoRun,
      cooldownMs: Math.max(0, Math.round(Number(d.cooldownSec) || 0)) * 1000,
      maxPerMinute: Math.max(1, Math.round(Number(d.maxPerMinute) || 1)),
      match: { source: d.source, appKey: d.source === "app" ? d.appKey : "", webhookId: d.source === "webhook" ? d.webhookId : "",
        urgency: d.urgency, text: text, filters: filters },
      action: action
    } }
  }

  function saveActionDraft() {
    releaseHookFocus()
    if (!service || !actDraft) return
    if (actSaving) return
    var built = actionRuleFromDraft(actDraft)
    if (built.error) { actFormError = built.error; return }
    var rule = built.rule
    var needsSecret = rule.action.type === "webhook-forward" && rule.action.header.length > 0
    // The runner can't report whether a secret exists, so a header that is new
    // (or whose secret was removed) needs one before the rule can be saved.
    if (needsSecret && (!actDraft.savedHeader || actRemoveSecret) && !actSecretInput) { actFormError = strings.t("actions.error.secret"); return }
    // A new secret for an existing rule goes under a fresh rule ID (see Service.replaceActionRule).
    var oldId = actDraft.id
    var replacing = needsSecret && actSecretInput.length > 0 && !actDraft.isNew
    if (replacing) rule.id = "action-" + Date.now()
    // Same check upsertActionRule applies, before any secret is touched.
    if (!Policy.normalizeActionRule(rule)) { actFormError = strings.t("actions.error.invalid"); return }
    var publish = function() {
      var err = replacing ? service.replaceActionRule(oldId, rule) : service.upsertActionRule(rule)
      if (err) { actFormError = err; return }
      if (win.actRemoveSecret && !needsSecret) service.deleteActionSecret(rule.id)
      testAlertNotice = strings.t("actions.notice.saved")
      noticeTimer.restart()
      if (win.actDraft && win.actDraft.id === oldId) closeActionEditor()
    }
    if (!needsSecret || !actSecretInput) { publish(); return }
    // Publish only after the secret is on disk, so the rule never runs without it.
    actSaving = true
    service.actionCommand(["set-secret", rule.id], { secret: actSecretInput }, function(r) {
      win.actSaving = false
      if (r.status !== "completed") { win.actFormError = String(r.message || strings.t("actions.error.secretWrite")); return }
      publish()
    })
  }

  function deleteActionDraft() {
    if (actSaving) return
    if (actArmed !== "delete") { actArmed = "delete"; actArmTimer.restart(); return }
    var id = actDraft ? actDraft.id : ""
    var wasNew = actDraft ? actDraft.isNew : true
    closeActionEditor()
    if (!service || !id || wasNew) return
    // The secret stays on disk so Undo brings back a rule that still works.
    service.deleteActionRule(id)
    testAlertNotice = strings.t("actions.notice.deleted")
    noticeTimer.restart()
  }

  function actSample() {
    if (!actDraft) return null
    for (var i = 0; i < actRecentSamples.length; i++) {
      if (String(actRecentSamples[i].key) === actSampleKey) return actRecentSamples[i]
    }
    // Custom text inherits the rule's own source, app and urgency, so it tests the text match.
    var urg = { low: 0, normal: 1, critical: 2 }
    var appName = senderName(actDraft.appKey)
    return {
      key: "settings-test", origin: "", actionEvidence: [],
      app: actDraft.source === "app" ? appName : "Test",
      appKey: actDraft.source === "app" ? actDraft.appKey : "test",
      source: actDraft.source === "webhook" ? "webhook" : "desktop",
      webhookId: actDraft.source === "webhook" ? actDraft.webhookId : "",
      urgency: urg[actDraft.urgency] !== undefined ? urg[actDraft.urgency] : 1,
      summary: actSampleSummary, body: actSampleBody
    }
  }

  function testActionDraft() {
    if (!service || !actDraft) return
    var built = actionRuleFromDraft(actDraft)
    if (built.error) { actFormError = built.error; return }
    var sample = actSample()
    if (!sample) return
    var rule = JSON.parse(JSON.stringify(built.rule))
    rule.enabled = true
    var seq = ++actTestSeq
    actTestState = "pending"
    service.testActionRule(rule, sample, function(matched) {
      if (seq === win.actTestSeq) win.actTestState = matched ? "pass" : "fail"
    })
  }

  function actTypeLabel(type) {
    return type === "script" ? strings.t("actions.type.script")
      : type === "webhook-forward" ? strings.t("actions.type.forward")
      : type === "clipboard" ? strings.t("actions.type.clipboard")
      : strings.t("actions.type.ai")
  }

  function actTypeGlyph(type) {
    return type === "script" ? "\u{f0bc3}" : type === "webhook-forward" ? "\u{f062f}" : type === "clipboard" ? "\u{f0a38}" : "\u{f0674}"
  }

  // Starter rules offered when there are none yet. They open as an unsaved draft.
  function startActionTemplate(kind) {
    var id = "action-" + Date.now()
    if (kind === "script") {
      // Draft only: until the example is installed (the editor offers that button),
      // no script is picked, so Save asks for one.
      openActionDraft(actionDraftFrom({ id: id, name: strings.t("actions.templates.scriptName"), match: {},
        action: { type: "script", root: "user", name: hasUserScript("word-count") ? "word-count" : "" } }, true))
      return
    }
    openActionDraft(actionDraftFrom({ id: id, name: strings.t("actions.templates.aiFailedName"),
      match: { text: { field: "text", mode: "contains", value: "failed" } },
      action: { type: "default-ai", template: strings.t("actions.default.aiTemplate") } }, true))
  }

  // What a rule watches: source, urgency, text and filter count.
  function actWhenText(r) {
    var m = r.match || {}
    var when = strings.t("actions.when.any")
    if (m.source === "desktop") when = strings.t("actions.source.desktop")
    else if (m.source === "webhook") {
      when = strings.t("actions.source.webhook")
      for (var i = 0; i < webhookItems.length; i++) if (webhookItems[i].id === m.webhookId) when = String(webhookItems[i].name)
    } else if (m.source === "app") {
      when = senderName(m.appKey)
    }
    var urgencyLabels = { low: strings.t("actions.urgency.low"), normal: strings.t("actions.urgency.normal"), critical: strings.t("actions.urgency.critical") }
    if (urgencyLabels[m.urgency]) when += " · " + urgencyLabels[m.urgency]
    var t = m.text || {}
    if (t.value) when += " · " + (t.mode === "regex" ? "/" + t.value + "/" : "“" + t.value + "”")
    if (m.filters && m.filters.length) when += " · " + strings.tn("actions.filterCount", m.filters.length).arg(Commons.I18n.formatNumber(m.filters.length))
    return when
  }

  // One line: trigger · when → do.
  function describeActionRule(r) {
    return (r.autoRun ? strings.t("actions.trigger.auto") : strings.t("actions.trigger.manual")) + "  ·  " + actWhenText(r) + "  →  " + actTypeLabel(r.action ? r.action.type : "")
  }

  function hasUserScript(name) {
    for (var i = 0; i < actionScripts.length; i++) if (actionScripts[i].root === "user" && actionScripts[i].name === name) return true
    return false
  }

  // ------------------------------------------------------------------ V3 tokens (shared from Service.qml)
  readonly property string uiFont: service ? service.chromeFont : "Adwaita Sans"
  readonly property string monoFont: service ? service.monoFont : Style.font.family
  readonly property string iconFont: service ? service.iconFont : Style.font.family

  readonly property color surface: service ? service.chrome.surface : Commons.Color.popups.background
  readonly property color ink: service ? service.chrome.ink : Commons.Color.popups.text
  readonly property color muted: service ? service.chrome.ink2 : Util.alpha(ink, 0.72)
  readonly property color ink3: service ? service.chrome.ink3 : Util.alpha(ink, 0.58)
  readonly property color dim: service ? service.chrome.ink3 : Util.alpha(ink, 0.55)
  readonly property color disabledInk: service ? service.chrome.ink4 : Util.alpha(ink, 0.40)
  readonly property color accent: service ? service.chrome.accentInk : Commons.Color.accent
  readonly property color danger: service ? service.chrome.dangerInk : Commons.Color.urgent
  readonly property color onAccent: service ? service.chrome.onAccent : Commons.Color.background
  readonly property color onDanger: service ? service.chrome.onDanger : onAccent
  readonly property bool lightSurface: service ? service.chrome.lightSurface : Policy.luminance(surface) > 0.179

  readonly property color okTone: service ? service.chrome.okInk : (lightSurface ? "#286b37" : "#9ece6a")
  readonly property color warnTone: service ? service.chrome.warnInk : (lightSurface ? "#8a5b00" : "#e0af68")
  readonly property color altTone: service ? service.chrome.altInk : (lightSurface ? "#6941c6" : "#bb9af7")

  readonly property color sidebarBg: service ? service.chrome.canvasSurface : (lightSurface ? Qt.darker(surface, 1.04) : Qt.darker(surface, 1.15))
  readonly property color topbarBg: surface
  readonly property color stageBg: service ? service.chrome.wellSurface : (lightSurface ? Qt.darker(surface, 1.04) : Qt.darker(surface, 1.18))
  readonly property color cardBg: service ? service.chrome.cardSurface : Qt.tint(surface, Util.alpha(ink, 0.04))
  readonly property color ctrlBg: service ? service.chrome.selectedSurface : Qt.tint(surface, Util.alpha(ink, 0.08))
  readonly property color activeNavBg: service ? service.chrome.accentSoft : Qt.tint(surface, Util.alpha(accent, 0.14))
  readonly property color activeNavBorder: service ? service.chrome.accentLine : Util.alpha(accent, 0.30)
  readonly property color hairline: service ? service.chrome.hairline : Util.alpha(ink, lightSurface ? 0.08 : 0.06)
  readonly property color edge: service ? service.chrome.borderLine : Util.alpha(ink, lightSurface ? 0.12 : 0.10)
  readonly property color strongLine: service ? service.chrome.strongLine : Util.alpha(ink, lightSurface ? 0.20 : 0.16)
  readonly property color knobColor: ink
  // Sidebar rows: a faint wash on hover and a stronger neutral one when selected.
  readonly property color navHoverBg: Qt.tint(sidebarBg, Util.alpha(ink, lightSurface ? 0.05 : 0.045))
  readonly property color navSelectedBg: Qt.tint(sidebarBg, Util.alpha(ink, lightSurface ? 0.09 : 0.085))
  readonly property color tooltipBg: Qt.tint(surface, Util.alpha(ink, lightSurface ? 0.03 : 0.08))
  // Card system shared by every pane.
  readonly property int cardRadius: Style.space(10)
  readonly property int cardPad: Style.space(16)
  readonly property color cardLine: lightSurface ? edge : hairline
  readonly property bool searching: searchQuery.trim().length > 0

  // Bar icon family (policy.design.barIcon) and the colours the bar draws it in.
  readonly property string barIconFamily: Brand.iconFamily(d.barIcon)
  readonly property var barPreviewColors: Brand.barIconColors({ ink: String(ink), background: String(stageBg), accent: String(accent) })

  // Clock for the Focus timeline needle, ticking only while that pane is open.
  property double nowStamp: Date.now()
  Timer {
    interval: 60000
    repeat: true
    running: win.visible && win.activePane === "focus"
    triggeredOnStart: true
    onTriggered: win.nowStamp = Date.now()
  }

  function profileTone(i) {
    var tones = [altTone, accent, okTone, warnTone]
    return tones[Math.abs(Math.floor(Number(i) || 0)) % tones.length]
  }

  function daysLabel(days) {
    var list = days && days.length !== undefined ? Array.from(days).map(Number).filter(function(n) { return n >= 0 && n <= 6 }) : []
    list.sort(function(a, b) { return a - b })
    var key = list.join(",")
    if (list.length === 0) return "No days"
    if (list.length === 7) return "Every day"
    if (key === "1,2,3,4,5") return "Weekdays"
    if (key === "0,6") return "Weekends"
    var names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    return list.map(function(n) { return names[n] }).join(" ")
  }

  // Scrolls an inline editor into view once the layout has settled.
  function scrollToItem(item) {
    Qt.callLater(function() {
      if (!item || !item.visible) return
      var y = item.mapToItem(mainCol, 0, 0).y + mainCol.y - Style.space(12)
      contentFlick.contentY = Math.max(0, Math.min(y, contentFlick.contentHeight - contentFlick.height))
    })
  }

  // Webhooks › Advanced address: closed by default, open when a custom base
  // URL is set or a search matches its fields; the user's own open/close wins.
  property var hookAdvancedChoice: null
  readonly property string hookAdvancedSearch: "custom base url address funnel reset automatic check again"
  readonly property bool hookAdvancedOpen: hookAdvancedChoice !== null ? !!hookAdvancedChoice
    : (String(webhooksCfg.baseUrl || "").length > 0 || (searching && matchesSearch(hookAdvancedSearch)))
  readonly property string hookAddressSummary: {
    var custom = String(webhooksCfg.baseUrl || "").trim()
    if (!custom) return "Automatic · " + effectiveWebhookBaseUrl()
    if (funnelOn && webhookStatus.funnelUrl && custom.replace(/\/+$/, "") !== String(webhookStatus.funnelUrl).replace(/\/+$/, ""))
      return "Custom, not your Funnel address · " + custom
    return "Custom · " + custom
  }

  // Actions › rate limits stay folded until asked for.
  property bool actLimitsOpen: false

  function motion(ms) { return service && typeof service.motion === "function" ? service.motion(ms) : ms }

  function generalField(key, value) {
    var patch = {}
    patch[key] = value
    if (service) service.put("general", patch)
  }
  function designField(key, value) {
    var patch = {}
    patch[key] = value
    if (service) service.put("design", patch)
  }
  function setColor(key, hex) {
    var patch = {}
    patch[key] = hex
    if (key === "hex") patch.border = "Custom"
    if (service) service.put("design", patch)
  }

  function newDraft() {
    return {
      isNew: true,
      id: "profile-" + Date.now(),
      name: "",
      days: [1, 2, 3, 4, 5],
      start: "09:00",
      end: "12:00",
      priority: 15,
      enabled: true,
      muteBanners: true,
      muteSound: true,
      allowApps: [],
      mutedPages: [],
      shortcut: ""
    }
  }
  function editProfile(p) {
    draft = {
      isNew: false,
      id: String(p.id || ("profile-" + Date.now())),
      name: String(p.name || ""),
      days: (p.days && p.days.length !== undefined) ? Array.from(p.days) : [1, 2, 3, 4, 5],
      start: String(p.start || "09:00"),
      end: String(p.end || "12:00"),
      priority: p.priority !== undefined ? Number(p.priority) : 10,
      enabled: !!p.enabled,
      muteBanners: p.muteBanners !== false,
      muteSound: p.muteSound !== false,
      allowApps: (p.allowApps && p.allowApps.length !== undefined) ? Array.from(p.allowApps) : [],
      mutedPages: (p.mutedPages && p.mutedPages.length !== undefined) ? Array.from(p.mutedPages) : [],
      shortcut: String(p.shortcut || "")
    }
    scrollToProfileEditor()
  }
  function scrollToProfileEditor() { scrollToItem(profileEditorCard) }

  readonly property bool draftTimeValid: {
    if (!draft) return false
    var s = Policy.parseMinutes(draft.start)
    var e = Policy.parseMinutes(draft.end)
    return s >= 0 && e >= 0 && s !== e
  }

  function triggerTestAlert() {
    if (!service) return
    service.sendTestAlert()
    if (general.popupsEnabled === false) {
      testAlertNotice = "Sent to drawer (Show popups is off)"
      noticeTimer.restart()
    } else if (service.doNotDisturb) {
      testAlertNotice = "Sent silently (Focus / Mute is active)"
      noticeTimer.restart()
    } else {
      testAlertNotice = "Test alert sent"
      noticeTimer.restart()
    }
  }

  // Screen eyedropper via hyprpicker
  Process {
    id: picker
    property string target: ""
    command: ["hyprpicker", "-f", "hex"]
    stdout: StdioCollector {
      onStreamFinished: {
        var hex = text.trim()
        if (Policy.hexRgb(hex)) win.setColor(picker.target, hex)
      }
    }
    onExited: win.pickingColor = false
  }
  // Hidden when hyprpicker is not installed; hex inputs still work.
  readonly property bool canPickColor: !service || !service.toolsProbed || service.hasTool("hyprpicker")
  function pickScreenColor(targetKey) {
    if (picker.running || !canPickColor) return
    picker.target = targetKey
    win.pickingColor = true
    picker.running = true
  }

  // ------------------------------------------------------------------ V3 reusable controls (round knobs, neutral S3 segments, keyboard focus)
  component RectSwitch: Rectangle {
    id: sw
    property bool checked: false
    property bool interactive: true
    property string accessibleLabel: ""
    signal toggled(bool value)
    activeFocusOnTab: interactive
    width: Style.space(36)
    height: Style.space(20)
    radius: height / 2
    color: checked ? win.accent : win.strongLine
    border.width: activeFocus ? 2 : 0
    border.color: Util.alpha(win.accent, 0.65)
    opacity: interactive ? 1 : 0.45
    Accessible.role: Accessible.CheckBox
    Accessible.checked: checked
    Accessible.name: accessibleLabel
    Behavior on color { ColorAnimation { duration: win.motion(110) } }
    Keys.onSpacePressed: function(e) { if (sw.interactive) { e.accepted = true; sw.toggled(!sw.checked) } }
    Keys.onReturnPressed: function(e) { if (sw.interactive) { e.accepted = true; sw.toggled(!sw.checked) } }
    Rectangle {
      width: Style.space(14)
      height: width
      radius: width / 2
      y: Style.space(3)
      x: sw.checked ? sw.width - width - Style.space(3) : Style.space(3)
      color: sw.checked ? win.onAccent : win.knobColor
      Behavior on x { NumberAnimation { duration: win.motion(130); easing.type: Easing.OutCubic } }
    }
    MouseArea {
      anchors.fill: parent
      enabled: sw.interactive
      cursorShape: Qt.PointingHandCursor
      onClicked: sw.toggled(!sw.checked)
    }
  }

  component SegControl: Rectangle {
    id: seg
    property var options: []
    property var labels: []
    property string current: ""
    property bool interactive: true
    signal picked(string value)
    height: Style.space(28)
    width: segRow.implicitWidth + Style.space(6)
    radius: Style.space(7)
    color: win.stageBg
    opacity: interactive ? 1 : 0.45
    Row {
      id: segRow
      x: Style.space(3)
      y: Style.space(3)
      height: parent.height - Style.space(6)
      spacing: Style.space(2)
      Repeater {
        model: seg.options
        delegate: Rectangle {
          id: segOpt
          required property var modelData
          required property int index
          readonly property bool isSel: String(modelData) === String(seg.current)
          activeFocusOnTab: seg.interactive
          height: parent.height
          width: Math.max(Style.space(52), optTxt.implicitWidth + Style.space(18))
          radius: Style.space(5)
          color: isSel ? win.ctrlBg : (optArea.containsMouse ? Util.alpha(win.ink, 0.05) : "transparent")
          border.width: segOpt.activeFocus ? 2 : 0
          border.color: Util.alpha(win.accent, 0.65)
          Accessible.role: Accessible.RadioButton
          Accessible.checked: isSel
          Accessible.name: optTxt.text
          Keys.onReturnPressed: function(e) { if (seg.interactive) { e.accepted = true; seg.picked(String(modelData)) } }
          Keys.onSpacePressed: function(e) { if (seg.interactive) { e.accepted = true; seg.picked(String(modelData)) } }
          Text {
            id: optTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: seg.labels.length > index ? String(seg.labels[index]) : String(modelData)
            color: isSel ? win.ink : win.ink3
            font.family: win.uiFont
            font.pixelSize: Style.font.caption
            font.weight: isSel ? Font.Medium : Font.Normal
          }
          MouseArea {
            id: optArea
            anchors.fill: parent
            enabled: seg.interactive
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: seg.picked(String(modelData))
          }
        }
      }
    }
  }

  component ActionBtn: Rectangle {
    id: ab
    property string label: ""
    property string glyph: ""
    property string accessibleLabel: ""
    property bool primary: false
    property bool accentTone: false
    property bool textAccent: false
    property bool ghost: false
    property bool dangerTone: false
    property bool interactive: true
    property string tip: ""
    property string tipKey: ""
    readonly property bool hot: interactive && abArea.containsMouse
    signal clicked()
    activeFocusOnTab: interactive
    height: Style.space(28)
    width: Math.max(Style.space(28), abRow.implicitWidth + (textAccent ? Style.space(12) : Style.space(20)))
    radius: Style.space(7)
    opacity: interactive ? 1 : 0.42
    color: {
      if (primary) return ab.hot ? (win.service ? win.service.chrome.accentHover : Qt.lighter(win.accent, 1.08)) : win.accent
      if (textAccent) return ab.hot ? Util.alpha(win.accent, 0.10) : "transparent"
      if (ghost) return ab.hot ? Util.alpha(win.ink, 0.06) : "transparent"
      if (accentTone) return ab.hot ? Qt.tint(win.activeNavBg, Util.alpha(win.accent, 0.08)) : win.activeNavBg
      if (dangerTone) return ab.hot ? Qt.tint(win.service ? win.service.chrome.dangerSoft : Util.alpha(win.danger, 0.14), Util.alpha(win.danger, 0.08)) : (win.service ? win.service.chrome.dangerSoft : Util.alpha(win.danger, 0.14))
      return ab.hot ? Qt.tint(win.ctrlBg, Util.alpha(win.ink, 0.06)) : win.ctrlBg
    }
    border.width: ab.activeFocus ? 2 : (ghost ? 1 : 0)
    border.color: ab.activeFocus ? Util.alpha(win.accent, 0.65) : win.edge
    Accessible.role: Accessible.Button
    Accessible.name: accessibleLabel.length > 0 ? accessibleLabel : label
    Keys.onReturnPressed: function(e) { if (ab.interactive) { e.accepted = true; ab.clicked() } }
    Keys.onSpacePressed: function(e) { if (ab.interactive) { e.accepted = true; ab.clicked() } }
    Row {
      id: abRow
      anchors.centerIn: parent
      spacing: Style.space(5)
      Text {
        visible: ab.glyph.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: ab.glyph
        color: ab.primary ? win.onAccent : (ab.accentTone || ab.textAccent) ? win.accent : ab.dangerTone ? win.danger : ab.ghost ? win.muted : win.ink
        font.family: win.iconFont
        font.pixelSize: Style.font.bodySmall
      }
      Text {
        visible: ab.label.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: ab.label
        color: ab.primary ? win.onAccent : (ab.accentTone || ab.textAccent) ? win.accent : ab.dangerTone ? win.danger : ab.ghost ? win.muted : win.ink
        font.family: win.uiFont
        font.pixelSize: Style.font.bodySmall
        font.weight: ab.primary ? Font.DemiBold : Font.Medium
      }
    }
    MouseArea {
      id: abArea
      anchors.fill: parent
      // Stays enabled when the button is off so its tooltip still explains it.
      enabled: ab.interactive || ab.tip.length > 0
      hoverEnabled: true
      cursorShape: ab.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
      onClicked: if (ab.interactive) ab.clicked()
      onContainsMouseChanged: {
        if (ab.tip.length === 0) return
        if (containsMouse) win.tipEnter(ab, ab.tip, ab.tipKey, "below")
        else win.tipExit(ab)
      }
    }
  }

  component StepperBox: Rectangle {
    id: sb
    property int value: 0
    property int minVal: 0
    property int maxVal: 100
    property int step: 1
    property string suffix: ""
    property bool interactive: true
    signal changed(int nextVal)
    height: Style.space(28)
    width: Style.space(108)
    radius: Style.space(7)
    color: win.stageBg
    border.width: 1
    border.color: win.edge
    opacity: interactive ? 1 : 0.45
    Row {
      anchors.fill: parent
      Rectangle {
        activeFocusOnTab: sb.interactive
        width: Style.space(28); height: parent.height; radius: Style.space(6)
        color: decHover.containsMouse ? Util.alpha(win.ink, 0.06) : "transparent"
        Accessible.role: Accessible.Button; Accessible.name: "Decrease"
        Keys.onReturnPressed: function(e) { if (sb.interactive && sb.value > sb.minVal) { e.accepted = true; sb.changed(Math.max(sb.minVal, sb.value - sb.step)) } }
        Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "−"; color: sb.interactive && sb.value > sb.minVal ? win.ink : win.disabledInk; font.family: win.uiFont; font.pixelSize: Style.font.body }
        MouseArea { id: decHover; anchors.fill: parent; enabled: sb.interactive; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (sb.value > sb.minVal) sb.changed(Math.max(sb.minVal, sb.value - sb.step)) }
      }
      Text {
        width: sb.width - Style.space(56); height: parent.height
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: String(sb.value) + sb.suffix
        color: win.ink
        font.family: win.monoFont
        font.pixelSize: Style.font.bodySmall
        font.weight: Font.Medium
        font.features: ({ "tnum": 1 })
      }
      Rectangle {
        activeFocusOnTab: sb.interactive
        width: Style.space(28); height: parent.height; radius: Style.space(6)
        color: incHover.containsMouse ? Util.alpha(win.ink, 0.06) : "transparent"
        Accessible.role: Accessible.Button; Accessible.name: "Increase"
        Keys.onReturnPressed: function(e) { if (sb.interactive && sb.value < sb.maxVal) { e.accepted = true; sb.changed(Math.min(sb.maxVal, sb.value + sb.step)) } }
        Text { textFormat: Text.PlainText; anchors.centerIn: parent; text: "+"; color: sb.interactive && sb.value < sb.maxVal ? win.ink : win.disabledInk; font.family: win.uiFont; font.pixelSize: Style.font.body }
        MouseArea { id: incHover; anchors.fill: parent; enabled: sb.interactive; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (sb.value < sb.maxVal) sb.changed(Math.min(sb.maxVal, sb.value + sb.step)) }
      }
    }
  }

  component FieldLabel: Text {
    property bool active: false
    textFormat: Text.PlainText
    elide: Text.ElideRight
    color: active ? win.accent : win.ink3
    font.family: win.uiFont
    font.pixelSize: Style.font.caption
    font.weight: Font.Medium
  }

  component SectionTitle: Text {
    textFormat: Text.PlainText
    elide: Text.ElideRight
    color: win.ink
    font.family: win.uiFont
    font.pixelSize: Style.font.bodySmall
    font.weight: Font.DemiBold
  }

  // One mapping template field. Focusing it makes it the chip insert target.
  component HookMapField: Column {
    id: hmf
    property string key: ""
    property string label: ""
    property string placeholder: ""
    spacing: Style.space(4)
    FieldLabel { width: parent.width; text: hmf.label; active: win.hookMapTarget === hmf.key }
    BoundInput {
      width: parent.width
      placeholder: hmf.placeholder
      highlighted: win.hookMapTarget === hmf.key
      boundText: win.hookDraft ? String(win.hookDraft.mapping[hmf.key] || "") : ""
      onFocused: function(ref) { win.hookMapTarget = hmf.key; win.activeHookInput = ref }
      onEdited: function(v) { win.setHookMapping(hmf.key, v) }
      onCommitted: function(v) { win.setHookMapping(hmf.key, v) }
    }
  }

  component BoundInput: Rectangle {
    id: bi
    property string boundText: ""
    property string placeholder: ""
    property color textColor: win.ink
    property bool interactive: true
    property int echoMode: TextInput.Normal
    property bool highlighted: false
    signal committed(string value)
    signal edited(string value)
    signal focused(var inputRef)
    signal submitted(string value)   // Enter
    function focusInput() { biInput.forceActiveFocus() }
    height: Style.space(28)
    radius: Style.space(5)
    color: win.stageBg
    border.width: 1
    border.color: (biInput.activeFocus || bi.highlighted) ? win.activeNavBorder : win.edge
    opacity: interactive ? 1 : 0.45

    function setDirectText(val) {
      biInput.text = String(val || "")
      biInput.cursorPosition = biInput.text.length
      bi.edited(biInput.text)
      biInput.forceActiveFocus()
    }

    function insertToken(tok) {
      var cur = biInput.text
      var start = Math.min(biInput.selectionStart, biInput.selectionEnd)
      var end = Math.max(biInput.selectionStart, biInput.selectionEnd)
      if (!biInput.activeFocus) {
        start = cur.length
        end = cur.length
      }
      var prefix = cur.slice(0, start)
      var suffix = cur.slice(end)
      var padBefore = (prefix.length > 0 && !/\s$/.test(prefix)) ? " " : ""
      var padAfter = (suffix.length > 0 && !/^\s/.test(suffix)) ? " " : ""
      var next = prefix + padBefore + tok + padAfter + suffix
      biInput.text = next
      biInput.cursorPosition = (prefix + padBefore + tok).length
      bi.edited(next)
      biInput.forceActiveFocus()
    }

    TextInput {
      id: biInput
      anchors.fill: parent
      anchors.leftMargin: Style.space(9)
      anchors.rightMargin: Style.space(9)
      verticalAlignment: TextInput.AlignVCenter
      enabled: bi.interactive
      echoMode: bi.echoMode
      clip: true
      selectByMouse: true
      color: bi.textColor
      font.family: win.uiFont
      font.pixelSize: Style.font.bodySmall
      onActiveFocusChanged: {
        if (activeFocus) bi.focused(bi)
        else cursorPosition = 0
      }
      // Unfocused inputs show the start of long values, not the scrolled tail.
      onTextChanged: if (!activeFocus) cursorPosition = 0
      onTextEdited: bi.edited(text)
      onEditingFinished: bi.committed(text)
      onAccepted: bi.submitted(text)
      Binding {
        target: biInput
        property: "text"
        value: bi.boundText
        when: !biInput.activeFocus
      }
      Text {
        anchors.fill: parent
        verticalAlignment: TextInput.AlignVCenter
        visible: biInput.text.length === 0 && bi.placeholder.length > 0
        textFormat: Text.PlainText
        text: bi.placeholder
        color: win.dim
        font.family: win.uiFont
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
    }
  }

  // Selectable chip used by the Actions pickers (apps, webhooks, scripts, samples).
  component PickChip: Rectangle {
    id: pc
    property string label: ""
    property string hint: ""
    property bool selected: false
    property real maxLabelWidth: Style.space(180)
    signal picked()
    height: Style.space(26)
    width: pcRow.implicitWidth + Style.space(18)
    radius: Style.space(4)
    color: selected ? win.activeNavBg : pcArea.containsMouse ? Util.alpha(win.ink, 0.06) : win.stageBg
    border.width: 1
    border.color: selected ? win.activeNavBorder : pcArea.containsMouse ? win.activeNavBorder : win.edge
    Accessible.role: Accessible.RadioButton
    Accessible.name: label
    Accessible.checked: selected
    Row {
      id: pcRow
      anchors.centerIn: parent
      spacing: Style.space(6)
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, pc.maxLabelWidth)
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: pc.label
        color: pc.selected ? win.accent : win.ink
        font.family: pc.label.indexOf("{{") === 0 ? win.monoFont : win.uiFont
        font.pixelSize: Style.font.caption
        font.weight: pc.selected ? Font.DemiBold : Font.Medium
      }
      Text {
        visible: pc.hint.length > 0
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, Style.space(120))
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: pc.hint
        color: win.dim
        font.family: win.uiFont
        font.pixelSize: Style.font.caption
      }
    }
    MouseArea {
      id: pcArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: pc.picked()
    }
  }

  // Template input with clickable {{placeholder}} chips that insert at the cursor.
  component TemplateField: Column {
    id: tf
    property string label: ""
    property string placeholder: ""
    property string boundText: ""
    property var tokens: win.actPlaceholders
    signal edited(string value)
    spacing: Style.space(6)
    FieldLabel { width: parent.width; text: tf.label }
    BoundInput {
      id: tfInput
      width: parent.width
      placeholder: tf.placeholder
      boundText: tf.boundText
      onEdited: function(v) { tf.edited(v) }
      onCommitted: function(v) { tf.edited(v) }
    }
    Flow {
      width: parent.width
      spacing: Style.space(6)
      Repeater {
        model: tf.tokens
        delegate: PickChip {
          required property var modelData
          label: "{{" + modelData + "}}"
          onPicked: tfInput.insertToken("{{" + modelData + "}}")
        }
      }
    }
  }

  // Multi-line plain-text editor (JSON payload mapping).
  component CodeArea: Rectangle {
    id: ca
    property string boundText: ""
    signal edited(string value)
    function insertToken(tok) {
      var pos = caEdit.activeFocus ? caEdit.cursorPosition : caEdit.length
      caEdit.insert(pos, tok)
      caEdit.cursorPosition = pos + tok.length
      caEdit.forceActiveFocus()
      ca.edited(caEdit.text)
    }
    height: Math.max(Style.space(84), caEdit.contentHeight + Style.space(16))
    radius: Style.space(5)
    color: win.stageBg
    border.width: 1
    border.color: caEdit.activeFocus ? win.activeNavBorder : win.edge
    TextEdit {
      id: caEdit
      x: Style.space(9); y: Style.space(8)
      width: parent.width - Style.space(18)
      height: parent.height - Style.space(16)
      textFormat: TextEdit.PlainText
      wrapMode: TextEdit.WrapAnywhere
      selectByMouse: true
      color: win.ink
      selectionColor: Util.alpha(win.accent, 0.35)
      font.family: win.monoFont
      font.pixelSize: Style.font.caption
      onTextChanged: if (activeFocus) ca.edited(text)
      Binding { target: caEdit; property: "text"; value: ca.boundText; when: !caEdit.activeFocus }
    }
  }

  // Tinted notice block (error, warning, info) with optional trailing button.
  component NoticeBox: Rectangle {
    id: nb
    property string text: ""
    property color tone: win.danger
    property string buttonLabel: ""
    signal buttonClicked()
    width: parent ? parent.width : 0
    height: Math.max(nbText.implicitHeight, nbBtn.visible ? nbBtn.height : 0) + Style.space(20)
    radius: Style.space(6)
    color: Util.alpha(tone, 0.10)
    border.width: 1
    border.color: Util.alpha(tone, 0.40)
    Text {
      id: nbText
      x: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - Style.space(24) - (nbBtn.visible ? nbBtn.width + Style.space(12) : 0)
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: nb.text
      color: nb.tone
      font.family: win.uiFont
      font.pixelSize: Style.font.bodySmall
    }
    ActionBtn {
      id: nbBtn
      visible: nb.buttonLabel.length > 0
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      label: nb.buttonLabel
      onClicked: nb.buttonClicked()
    }
  }

  // ------------------------------------------------------------------ layout system
  // Every pane is the same stack: a Section header (title, optional count and
  // hint, primary action on the right) above one elevated card of rows. Rows
  // draw a hairline above themselves except the first one in a card, so a card
  // never starts or ends with a rule, even while search hides some rows.
  component FlatRow: Item {
    id: fr
    property string title: ""
    property string subtitle: ""
    property bool topRule: true
    property bool dimmed: false
    property bool alert: false        // subtitle is an error
    readonly property string searchText: title + " " + subtitle
    // Narrow window: when the control would leave the text under ~220px, the
    // control drops below the text instead of squeezing it to a few letters.
    readonly property bool stacked: ctrlSlot.implicitWidth > 0 && width - ctrlSlot.implicitWidth - Style.space(20) < Style.space(220)
    default property alias control: ctrlSlot.data
    width: parent ? parent.width : 0
    height: stacked
      ? textCol.implicitHeight + Style.space(10) + ctrlSlot.implicitHeight + Style.space(26)
      : Math.max(Style.space(60), Math.max(textCol.implicitHeight, ctrlSlot.implicitHeight) + Style.space(26))
    visible: win.matchesSearch(searchText)
    Rectangle {
      visible: fr.topRule && fr.y > 0
      anchors.top: parent.top
      width: parent.width
      height: 1
      color: win.hairline
    }
    Column {
      id: textCol
      width: fr.stacked ? fr.width : Math.max(0, fr.width - ctrlSlot.width - Style.space(20))
      y: fr.stacked ? Style.space(13) : Math.round((fr.height - implicitHeight) / 2)
      spacing: Style.space(3)
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: fr.title
        color: fr.dimmed ? win.ink3 : win.ink
        font.family: win.uiFont
        font.pixelSize: Style.font.subtitle
        font.weight: Font.Medium
        elide: Text.ElideRight
      }
      Text {
        visible: fr.subtitle.length > 0
        width: parent.width
        textFormat: Text.PlainText
        text: fr.subtitle
        color: fr.alert ? win.danger : fr.dimmed ? win.disabledInk : win.muted
        font.family: win.uiFont
        font.pixelSize: Style.font.body
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
      }
    }
    Item {
      id: ctrlSlot
      x: fr.stacked ? 0 : fr.width - width
      y: fr.stacked ? textCol.y + textCol.implicitHeight + Style.space(10) : Math.round((fr.height - height) / 2)
      implicitWidth: childrenRect.width
      implicitHeight: childrenRect.height
      width: implicitWidth
      height: implicitHeight
    }
  }

  // The bar icon as the bar draws it: the chosen family, or the uploaded image
  // with an accent dot for unread and prompt, dimmed when muted.
  component BarIconImage: Image {
    id: bii
    property string iconState: "normal"
    readonly property bool custom: win.d.barIcon === "custom"
    smooth: true
    sourceSize.width: width
    sourceSize.height: height
    opacity: iconState === "muted" ? 0.62 : 1
    source: Brand.barIconSource(iconState, win.barPreviewColors, win.d)
    Rectangle {
      visible: bii.custom && (bii.iconState === "unread" || bii.iconState === "ask")
      width: Math.max(4, Math.round(bii.width * 0.32))
      height: width
      radius: width / 2
      anchors.right: parent.right
      anchors.top: parent.top
      color: win.barPreviewColors.accent
    }
  }

  // One app's rules: Focus allowance, stack or coalesce, and mute.
  component AppRuleRow: FlatRow {
    id: arr
    property string appKey: ""
    property string appName: ""
    property bool removable: false
    property string idleSubtitle: ""
    readonly property var rule: win.service && win.service.policy && win.service.policy.apps
      && Object.prototype.hasOwnProperty.call(win.service.policy.apps, appKey) ? win.service.policy.apps[appKey] : null
    readonly property bool isMuted: !!(rule && (rule.muteBanners || rule.muteSound))
    readonly property bool isAllowed: !!(win.service && win.service.policy && win.service.policy.globalMute && win.service.policy.globalMute.allowApps && win.service.policy.globalMute.allowApps.indexOf(appKey) >= 0)
    title: appName
    subtitle: isMuted ? "Muted · no banners or sound"
      : (rule && rule.coalesce === "latest") ? "Updates fold into the latest card"
      : (!rule && !isAllowed && idleSubtitle.length > 0) ? idleSubtitle
      : "Each notification gets its own card"
    dimmed: isMuted
    Row {
      spacing: Style.space(8)
      ActionBtn {
        label: arr.isAllowed ? "Allowed in Focus" : "Allow in Focus"
        accentTone: arr.isAllowed
        onClicked: if (win.service) win.service.toggleGlobalAllowApp(arr.appKey)
      }
      SegControl {
        options: ["Stack", "Coalesce"]
        current: arr.rule && arr.rule.coalesce === "latest" ? "Coalesce" : "Stack"
        onPicked: function(v) { if (win.service) win.service.setAppCoalesce(arr.appKey, arr.appName, v === "Coalesce" ? "latest" : "stack") }
      }
      RectSwitch {
        anchors.verticalCenter: parent.verticalCenter
        checked: !arr.isMuted
        Accessible.role: Accessible.CheckBox
        Accessible.name: arr.appName
        onToggled: function(v) { if (win.service) win.service.setAppMute(arr.appKey, arr.appName, !v, !v, v ? "none" : "forever") }
      }
      ActionBtn {
        objectName: "appRemove"
        visible: arr.removable
        glyph: "\u{f0156}"
        label: ""
        ghost: true
        accessibleLabel: "Remove " + arr.appName
        tip: "Remove " + arr.appName
        onClicked: if (win.service) win.service.removeAppRules(arr.appKey)
      }
    }
  }

  // FlatRow with a status dot, a subtitle that wraps, and an optional detail
  // line (a URL) in the accent colour.
  component StatusRow: Item {
    id: sr
    property string title: ""
    property string subtitle: ""
    property string detail: ""
    property color tone: win.dim
    property bool topRule: true
    readonly property string searchText: title + " " + subtitle
    default property alias control: srSlot.data
    width: parent ? parent.width : 0
    height: Math.max(Style.space(64), Math.max(srText.implicitHeight, srSlot.implicitHeight) + Style.space(26))
    Rectangle { visible: sr.topRule && sr.y > 0; width: parent.width; height: 1; color: win.hairline }
    Rectangle {
      x: 0
      y: srText.y + Style.space(6)
      width: Style.space(8); height: width; radius: width / 2
      color: sr.tone
    }
    Column {
      id: srText
      x: Style.space(20)
      width: Math.max(0, srSlot.x - x - Style.space(20))
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(3)
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: sr.title
        color: win.ink
        font.family: win.uiFont
        font.pixelSize: Style.font.subtitle
        font.weight: Font.Medium
        elide: Text.ElideRight
      }
      Text {
        visible: sr.subtitle.length > 0
        width: parent.width
        textFormat: Text.PlainText
        text: sr.subtitle
        wrapMode: Text.WordWrap
        color: win.muted
        font.family: win.uiFont
        font.pixelSize: Style.font.body
      }
      Text {
        visible: sr.detail.length > 0
        width: parent.width
        topPadding: Style.space(2)
        textFormat: Text.PlainText
        text: sr.detail
        elide: Text.ElideMiddle
        color: win.accent
        font.family: win.monoFont
        font.pixelSize: Style.font.caption
        font.weight: Font.Medium
      }
    }
    Item {
      id: srSlot
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      implicitWidth: childrenRect.width
      implicitHeight: childrenRect.height
      width: implicitWidth
      height: implicitHeight
    }
  }

  // A row that opens or closes the block below it (Advanced address, rate limits).
  component DisclosureRow: Item {
    id: dr
    property string title: ""
    property string subtitle: ""
    property bool open: false
    property bool topRule: true
    property bool framed: false
    property string searchExtra: ""
    readonly property string searchText: title + " " + subtitle + " " + searchExtra
    signal toggled()
    width: parent ? parent.width : 0
    height: Math.max(Style.space(framed ? 44 : 52), drCol.implicitHeight + Style.space(framed ? 16 : 22))
    Accessible.role: Accessible.Button
    Accessible.name: title
    Rectangle {
      visible: dr.framed
      anchors.fill: parent
      radius: Style.space(6)
      color: drArea.containsMouse ? Util.alpha(win.ink, 0.05) : win.stageBg
      border.width: 1
      border.color: win.hairline
    }
    Rectangle { visible: !dr.framed && dr.topRule && dr.y > 0; width: parent.width; height: 1; color: win.hairline }
    Column {
      id: drCol
      anchors.left: parent.left
      anchors.leftMargin: dr.framed ? Style.space(12) : 0
      anchors.right: drChevron.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: dr.title
        color: win.ink
        font.family: win.uiFont
        font.pixelSize: Style.font.subtitle
        font.weight: Font.Medium
        elide: Text.ElideRight
      }
      Text {
        visible: dr.subtitle.length > 0
        width: parent.width
        textFormat: Text.PlainText
        text: dr.subtitle
        color: win.muted
        font.family: win.uiFont
        font.pixelSize: Style.font.body
        elide: Text.ElideMiddle
      }
    }
    Text {
      id: drChevron
      anchors.right: parent.right
      anchors.rightMargin: dr.framed ? Style.space(12) : 0
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: dr.open ? "\u{f0140}" : "\u{f0142}" // md-chevron-down / md-chevron-right
      color: drArea.containsMouse ? win.ink : win.muted
      font.family: win.iconFont
      font.pixelSize: Style.font.body
    }
    MouseArea {
      id: drArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: dr.toggled()
    }
  }

  // Small tinted label used for scannable rule summaries.
  component Pill: Rectangle {
    id: pl
    property string text: ""
    property color tone: win.muted
    property bool strong: false
    height: Style.space(20)
    width: plTxt.width + Style.space(14)
    radius: Style.space(4)
    color: Util.alpha(tone, strong ? 0.16 : 0.07)
    border.width: 1
    border.color: Util.alpha(tone, strong ? 0.5 : 0.24)
    Text {
      id: plTxt
      anchors.centerIn: parent
      width: Math.min(implicitWidth, Style.space(220))
      elide: Text.ElideRight
      textFormat: Text.PlainText
      text: pl.text
      color: pl.tone
      font.family: win.uiFont
      font.pixelSize: Style.font.caption
      font.weight: pl.strong ? Font.DemiBold : Font.Medium
    }
  }

  // One item in a card list (profiles, webhooks, rules): a leading dot or glyph,
  // title, then a subtitle and/or pills, with controls on the right. An accent
  // bar on the card edge marks the item open in the editor below.
  component ListRow: Item {
    id: lr
    property string title: ""
    property string subtitle: ""
    property string glyph: ""
    property bool dot: false
    property color leadColor: win.accent
    property bool editing: false
    property bool dimmed: false
    property var pills: []
    property string searchExtra: ""
    readonly property string searchText: title + " " + subtitle + " " + searchExtra
    default property alias control: lrSlot.data
    width: parent ? parent.width : 0
    height: Math.max(Style.space(62), Math.max(lrCol.implicitHeight, lrSlot.implicitHeight) + Style.space(26))
    visible: win.matchesSearch(searchText)
    Rectangle { visible: lr.y > 0; width: parent.width; height: 1; color: win.hairline }
    Rectangle {
      visible: lr.editing
      x: -win.cardPad + Style.space(4)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(3)
      height: parent.height - Style.space(26)
      radius: width / 2
      color: win.accent
    }
    Item {
      id: lrLead
      width: (lr.dot || lr.glyph.length > 0) ? Style.space(24) : 0
      height: parent.height
      Rectangle {
        visible: lr.dot && lr.glyph.length === 0
        anchors.verticalCenter: parent.verticalCenter
        x: Style.space(1)
        width: Style.space(9); height: width; radius: width / 2
        color: lr.dimmed ? Util.alpha(lr.leadColor, 0.4) : lr.leadColor
      }
      Text {
        visible: lr.glyph.length > 0
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: lr.glyph
        color: lr.dimmed ? win.dim : lr.leadColor
        font.family: win.iconFont
        font.pixelSize: Style.font.body
      }
    }
    Column {
      id: lrCol
      anchors.left: lrLead.right
      anchors.right: lrSlot.left
      anchors.rightMargin: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(5)
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: lr.title
        color: lr.dimmed ? win.muted : win.ink
        font.family: win.uiFont
        font.pixelSize: Style.font.subtitle
        font.weight: Font.Medium
        elide: Text.ElideRight
      }
      Text {
        visible: lr.subtitle.length > 0
        width: parent.width
        textFormat: Text.PlainText
        text: lr.subtitle
        color: win.muted
        font.family: win.uiFont
        font.pixelSize: Style.font.body
        font.features: ({ "tnum": 1 })
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
      }
      Flow {
        visible: lr.pills.length > 0
        width: parent.width
        spacing: Style.space(6)
        Repeater {
          model: lr.pills
          delegate: Pill {
            required property var modelData
            text: String(modelData.text || "")
            tone: modelData.tone !== undefined ? modelData.tone : win.muted
            strong: !!modelData.strong
          }
        }
      }
    }
    Item {
      id: lrSlot
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      implicitWidth: childrenRect.width
      implicitHeight: childrenRect.height
      width: implicitWidth
      height: implicitHeight
    }
  }

  // Quiet in-card message for an empty list.
  component EmptyNote: Text {
    width: parent ? parent.width : 0
    topPadding: Style.space(16)
    bottomPadding: Style.space(16)
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    color: win.muted
    font.family: win.uiFont
    font.pixelSize: Style.font.bodySmall
    lineHeight: 1.15
  }

  // Header + card. Children go into the card; headerActions sit right-aligned
  // beside the title. While searching, a section shows only if one of its rows
  // (anything with searchText) matches, or, for a card without rows, its title
  // or keywords do.
  component Section: Column {
    id: sec
    property string title: ""
    property string count: ""
    property string hint: ""
    property string keywords: ""
    property bool first: false
    property bool cardVisible: true
    property int vpad: Style.space(4)
    property int cardSpacing: 0
    default property alias content: secCol.data
    property alias headerActions: secSlot.data
    readonly property bool matched: {
      if (!win.searching) return true
      var kids = secCol.children
      var searchable = 0
      for (var i = 0; i < kids.length; i++) {
        var t = kids[i].searchText
        if (t === undefined) continue
        searchable++
        if (win.matchesSearch(t)) return true
      }
      return searchable === 0 && win.matchesSearch(sec.title + " " + sec.keywords)
    }
    visible: matched
    width: parent ? parent.width : 0

    Item {
      width: parent.width
      height: (sec.first ? Style.space(14) : Style.space(36)) + secBar.height + Style.space(12)
      Item {
        id: secBar
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Style.space(12)
        width: parent.width
        height: Math.max(secHead.implicitHeight, secSlot.implicitHeight)
        Column {
          id: secHead
          anchors.left: parent.left
          anchors.right: secSlot.left
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(3)
          Row {
            spacing: Style.space(8)
            Text {
              textFormat: Text.PlainText
              text: sec.title
              color: win.ink
              font.family: win.uiFont
              font.pixelSize: Style.fontPx(1.25)
              font.weight: Font.Medium
            }
            Text {
              visible: sec.count.length > 0
              textFormat: Text.PlainText
              text: sec.count
              color: win.ink3
              font.family: win.monoFont
              font.pixelSize: Style.font.caption
              font.weight: Font.Medium
            }
          }
          Text {
            visible: sec.hint.length > 0
            width: parent.width
            textFormat: Text.PlainText
            text: sec.hint
            wrapMode: Text.WordWrap
            color: win.ink3
            font.family: win.uiFont
            font.pixelSize: Style.font.body
          }
        }
        Item {
          id: secSlot
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: childrenRect.width
          implicitHeight: childrenRect.height
          width: implicitWidth
          height: implicitHeight
        }
      }
    }
    Rectangle {
      visible: sec.cardVisible
      width: parent.width
      height: secCol.implicitHeight + sec.vpad * 2
      radius: win.cardRadius
      color: win.cardBg
      border.width: 1
      border.color: win.cardLine
      Column {
        id: secCol
        x: win.cardPad
        y: sec.vpad
        width: parent.width - win.cardPad * 2
        spacing: sec.cardSpacing
      }
    }
  }

  // A card without a header: inline editors that open under their list.
  component Card: Rectangle {
    id: card
    property bool emphasized: false
    property int vpad: Style.space(16)
    property int spacing: Style.space(14)
    default property alias content: cardCol.data
    width: parent ? parent.width : 0
    height: cardCol.implicitHeight + vpad * 2
    radius: win.cardRadius
    color: win.cardBg
    border.width: 1
    border.color: emphasized ? win.activeNavBorder : win.cardLine
    Column {
      id: cardCol
      x: win.cardPad
      y: card.vpad
      width: card.width - win.cardPad * 2
      spacing: card.spacing
    }
  }

  // Numbered step heading inside an editor card.
  component StepHeader: Item {
    id: sth
    property string step: ""
    property string title: ""
    property string hint: ""
    width: parent ? parent.width : 0
    height: Math.max(stBadge.visible ? stBadge.height : 0, sthCol.implicitHeight)
    Rectangle {
      id: stBadge
      visible: sth.step.length > 0
      width: Style.space(22); height: width; radius: width / 2
      color: win.activeNavBg
      border.width: 1
      border.color: win.activeNavBorder
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: sth.step
        color: win.accent
        font.family: win.monoFont
        font.pixelSize: Style.font.caption
        font.weight: Font.Bold
      }
    }
    Column {
      id: sthCol
      x: stBadge.visible ? stBadge.width + Style.space(10) : 0
      width: parent.width - x
      spacing: Style.space(2)
      topPadding: stBadge.visible ? Style.space(2) : 0
      SectionTitle { width: parent.width; text: sth.title; font.pixelSize: Style.font.body }
      FieldLabel { visible: sth.hint.length > 0; width: parent.width; wrapMode: Text.WordWrap; text: sth.hint }
    }
  }

  // Hairline between editor steps.
  component Rule: Rectangle {
    width: parent ? parent.width : 0
    height: 1
    color: win.hairline
  }
  // ------------------------------------------------------------------ window body
  FocusScope {
    id: focusScope
    objectName: "settingsRoot"
    anchors.fill: parent
    focus: true

    readonly property bool typingInInput: !!(focusScope.Window.activeFocusItem && focusScope.Window.activeFocusItem instanceof TextInput)

    Keys.onPressed: function(event) {
      var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
      if (ctrl && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
        var idx = event.key - Qt.Key_1
        if (idx >= 0 && idx < win.paneList.length) {
          win.navigateTo(win.paneList[idx].id)
          event.accepted = true
          return
        }
      }
      if (ctrl && event.key === Qt.Key_Z && !focusScope.typingInInput) {
        if (win.service && win.service.canUndoPolicy) {
          win.service.undoPolicy()
          event.accepted = true
        }
        return
      }
      if (event.text === "?" && !focusScope.typingInInput) {
        win.helpOpen = !win.helpOpen
        event.accepted = true
        return
      }
      if (event.text === "/" && !focusScope.typingInInput) {
        searchField.forceActiveFocus()
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_Escape) {
        if (focusScope.typingInInput) {
          if (searchField.activeFocus && searchField.text.length > 0) {
            searchField.text = ""
            win.searchQuery = ""
          }
          focusScope.forceActiveFocus()
          event.accepted = true
          return
        }
        if (win.helpOpen) { win.helpOpen = false; event.accepted = true; return }
        if (win.searchQuery.length > 0) { win.searchQuery = ""; searchField.text = ""; event.accepted = true; return }
        if (win.draft !== null) { win.draft = null; event.accepted = true; return }
        if (win.hookDraft !== null) { win.hookDraft = null; win.captureCountdown = 0; event.accepted = true; return }
        if (win.actDraft !== null) { win.closeActionEditor(); event.accepted = true; return }
        if (win.appAddOpen) { win.closeAppAdd(); event.accepted = true; return }
        if (win.service) win.service.closeSettings()
        event.accepted = true
      }
    }

    // Window canvas. The sidebar sits on it directly and the panes scroll in
    // an inset sheet beside it.
    Rectangle {
      id: frameRect
      anchors.fill: parent
      color: win.sidebarBg
      border.width: 1
      border.color: win.edge

      // ============================================================== LEFT SIDEBAR
      Item {
        id: sidebar
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Style.space(232)

        // App row: mark, name, version.
        Row {
          id: brandRow
          x: Style.space(14)
          y: Style.space(14)
          height: Style.space(20)
          spacing: Style.space(8)
          // The WatchOut mark as the bar shows it: the picked icon, or the upload.
          BarIconImage {
            objectName: "brandMark"
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(20)
            height: width
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Brand.NAME
            color: win.ink
            font.family: win.uiFont
            font.pixelSize: Style.font.subtitle
            font.weight: Font.Medium
          }
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: win.appVersion
            color: win.ink3
            font.family: win.monoFont
            font.pixelSize: Style.font.caption
          }
        }

        // Search input
        Rectangle {
          id: searchBox
          objectName: "searchBox"
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: brandRow.bottom
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(12)
          anchors.topMargin: Style.space(12)
          height: Style.space(28)
          radius: Style.space(8)
          color: win.stageBg
          border.width: 1
          border.color: searchField.activeFocus ? Util.alpha(win.accent, 0.65) : win.edge
          Behavior on border.color { ColorAnimation { duration: win.motion(150) } }

          Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "\u{f0349}"
            color: win.ink3
            font.family: win.iconFont
            font.pixelSize: Style.font.bodySmall
          }
          TextInput {
            id: searchField
            objectName: "searchField"
            anchors.left: parent.left
            anchors.leftMargin: Style.space(28)
            anchors.right: kbdHint.left
            anchors.rightMargin: Style.space(6)
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            selectByMouse: true
            color: win.ink
            font.family: win.uiFont
            font.pixelSize: Style.font.body
            font.weight: Font.Medium
            Accessible.role: Accessible.EditableText
            Accessible.name: "Search settings"
            onTextChanged: win.searchQuery = text
            onActiveFocusChanged: if (activeFocus) win.tipExit(searchBox)
            Keys.onDownPressed: function(e) { e.accepted = true; win.moveSearchCursor(1) }
            Keys.onUpPressed: function(e) { e.accepted = true; win.moveSearchCursor(-1) }
            Keys.onReturnPressed: function(e) { e.accepted = true; win.activateSearchCursor() }
            Keys.onEnterPressed: function(e) { e.accepted = true; win.activateSearchCursor() }
            Text {
              anchors.fill: parent
              verticalAlignment: TextInput.AlignVCenter
              visible: searchField.text.length === 0
              textFormat: Text.PlainText
              text: "Search…"
              color: win.ink3
              font.family: win.uiFont
              font.pixelSize: Style.font.body
            }
          }
          // Hover for the tooltip over the text area; clicks fall through to
          // the input, and the key chip keeps its own hover.
          MouseArea {
            anchors.left: parent.left
            anchors.right: kbdHint.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.IBeamCursor
            onContainsMouseChanged: containsMouse && !searchField.activeFocus
              ? win.tipEnter(searchBox, "Search settings", "/", "below")
              : win.tipExit(searchBox)
          }
          // "/" key chip, or a clear button while there is text.
          Rectangle {
            id: kbdHint
            anchors.right: parent.right
            anchors.rightMargin: Style.space(5)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(18)
            height: Style.space(18)
            radius: Style.space(5)
            readonly property bool clearing: searchField.text.length > 0
            color: clearing ? (kbdArea.containsMouse ? Util.alpha(win.ink, 0.08) : "transparent") : win.cardBg
            border.width: clearing ? 0 : 1
            border.color: win.edge
            Accessible.role: Accessible.Button
            Accessible.name: clearing ? "Clear search" : "Focus search"
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: kbdHint.clearing ? "\u{f0156}" : "/"
              color: kbdHint.clearing && kbdArea.containsMouse ? win.ink : win.ink3
              font.family: kbdHint.clearing ? win.iconFont : win.monoFont
              font.pixelSize: Style.font.caption
            }
            MouseArea {
              id: kbdArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                if (searchField.text.length > 0) { searchField.text = ""; win.searchQuery = "" }
                searchField.forceActiveFocus()
              }
            }
          }
        }

        // Pane navigation, or setting-level search results while searching.
        Flickable {
          id: navFlick
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: searchBox.bottom
          anchors.bottom: helpRow.top
          anchors.topMargin: Style.space(12)
          anchors.bottomMargin: Style.space(8)
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(12)
          contentWidth: width
          contentHeight: win.searching ? resultsCol.implicitHeight : navCol.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          // Groups of panes. A group header collapses its rows.
          Column {
            id: navCol
            visible: !win.searching
            width: navFlick.width
            spacing: 0

            Repeater {
              model: win.paneGroupLabels
              delegate: Column {
                id: grp
                required property string modelData
                required property int index
                readonly property bool open: !win.isGroupCollapsed(grp.index)
                width: navCol.width
                spacing: Style.space(1)

                Rectangle {
                  id: grpHdr
                  objectName: "groupHeader-" + grp.index
                  width: parent.width
                  height: Style.space(28)
                  radius: Style.space(8)
                  activeFocusOnTab: true
                  color: grpArea.containsMouse ? win.navHoverBg : "transparent"
                  border.width: grpHdr.activeFocus ? 2 : 0
                  border.color: Util.alpha(win.accent, 0.65)
                  Accessible.role: Accessible.Button
                  Accessible.name: grp.modelData + (grp.open ? ", expanded" : ", collapsed")
                  Keys.onReturnPressed: function(e) { e.accepted = true; win.setGroupCollapsed(grp.index, grp.open) }
                  Keys.onSpacePressed: function(e) { e.accepted = true; win.setGroupCollapsed(grp.index, grp.open) }
                  Row {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(5)
                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: grp.modelData
                      color: grpArea.containsMouse ? win.muted : win.ink3
                      font.family: win.uiFont
                      font.pixelSize: Style.font.body
                      font.weight: Font.Medium
                      Behavior on color { ColorAnimation { duration: win.motion(150) } }
                    }
                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: "\u{f0140}"
                      rotation: grp.open ? 0 : -90
                      color: win.ink3
                      font.family: win.iconFont
                      font.pixelSize: Style.font.caption
                      Behavior on rotation { NumberAnimation { duration: win.motion(200); easing.type: Easing.OutCubic } }
                    }
                  }
                  MouseArea {
                    id: grpArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.setGroupCollapsed(grp.index, grp.open)
                  }
                }

                // Rows fold away with height and opacity together.
                Item {
                  id: grpBody
                  width: parent.width
                  height: grp.open ? grpRows.implicitHeight : 0
                  opacity: grp.open ? 1 : 0
                  visible: height > 0
                  clip: true
                  Behavior on height { NumberAnimation { duration: win.motion(200); easing.type: Easing.OutCubic } }
                  Behavior on opacity { NumberAnimation { duration: win.motion(200); easing.type: Easing.OutCubic } }

                  Column {
                    id: grpRows
                    width: parent.width
                    spacing: Style.space(1)
                    Repeater {
                      model: win.paneList.filter(function(p) { return p.group === grp.index })
                      delegate: Rectangle {
                        id: navBtn
                        required property var modelData
                        readonly property bool isActive: win.activePane === modelData.id
                        readonly property bool lit: isActive || navArea.containsMouse
                        activeFocusOnTab: grp.open
                        width: grpRows.width
                        height: Style.space(28)
                        radius: Style.space(8)
                        color: navBtn.isActive ? win.navSelectedBg : (navArea.containsMouse ? win.navHoverBg : "transparent")
                        border.width: navBtn.activeFocus ? 2 : 0
                        border.color: Util.alpha(win.accent, 0.65)
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData.title
                        Accessible.checked: navBtn.isActive
                        Keys.onReturnPressed: function(e) { e.accepted = true; win.navigateTo(modelData.id) }
                        Keys.onSpacePressed: function(e) { e.accepted = true; win.navigateTo(modelData.id) }

                        Text {
                          id: navGlyph
                          anchors.left: parent.left
                          anchors.leftMargin: Style.space(10)
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(16)
                          horizontalAlignment: Text.AlignHCenter
                          textFormat: Text.PlainText
                          text: modelData.glyph
                          color: navBtn.lit ? win.ink : win.ink3
                          font.family: win.iconFont
                          font.pixelSize: Style.font.subtitle
                          Behavior on color { ColorAnimation { duration: win.motion(150) } }
                        }
                        Text {
                          anchors.left: navGlyph.right
                          anchors.leftMargin: Style.space(9)
                          anchors.right: parent.right
                          anchors.rightMargin: Style.space(8)
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: modelData.title
                          color: navBtn.lit ? win.ink : win.muted
                          font.family: win.uiFont
                          font.pixelSize: Style.font.subtitle
                          font.weight: Font.Medium
                          elide: Text.ElideRight
                          Behavior on color { ColorAnimation { duration: win.motion(150) } }
                        }
                        MouseArea {
                          id: navArea
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onClicked: win.navigateTo(modelData.id)
                        }
                      }
                    }
                  }
                }

                Item { width: 1; height: Style.space(10) }
              }
            }
          }

          // Search results: each matching pane, with its matching settings below it.
          Column {
            id: resultsCol
            visible: win.searching
            width: navFlick.width
            spacing: Style.space(1)

            Text {
              visible: win.searchResults.length === 0 && win.searchResultsFor === win.searchQuery
              width: parent.width
              leftPadding: Style.space(10)
              topPadding: Style.space(6)
              wrapMode: Text.WordWrap
              textFormat: Text.PlainText
              text: "No settings match “" + win.searchQuery.trim() + "”"
              color: win.ink3
              font.family: win.uiFont
              font.pixelSize: Style.font.body
            }

            Repeater {
              model: win.searchResults
              delegate: Column {
                id: resGrp
                required property var modelData
                width: resultsCol.width
                spacing: Style.space(1)

                Rectangle {
                  id: resHead
                  readonly property bool current: win.searchCursor === resGrp.modelData.headIndex
                  onCurrentChanged: if (current) win.revealInNav(resHead)
                  width: parent.width
                  height: Style.space(28)
                  radius: Style.space(8)
                  color: current || resHeadArea.containsMouse ? win.navHoverBg : "transparent"
                  Accessible.role: Accessible.Button
                  Accessible.name: resGrp.modelData.title
                  Text {
                    id: resGlyph
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(16)
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.PlainText
                    text: resGrp.modelData.glyph
                    color: win.ink3
                    font.family: win.iconFont
                    font.pixelSize: Style.font.subtitle
                  }
                  Text {
                    anchors.left: resGlyph.right
                    anchors.leftMargin: Style.space(9)
                    anchors.right: parent.right
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: resGrp.modelData.title
                    color: win.ink
                    font.family: win.uiFont
                    font.pixelSize: Style.font.subtitle
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                  }
                  MouseArea {
                    id: resHeadArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.openSearchResult(resGrp.modelData.pane, null)
                  }
                }

                Repeater {
                  model: resGrp.modelData.rows
                  delegate: Rectangle {
                    id: resRow
                    required property var modelData
                    readonly property bool current: win.searchCursor === modelData.index
                    onCurrentChanged: if (current) win.revealInNav(resRow)
                    width: resGrp.width
                    height: Math.max(Style.space(28), resRowText.implicitHeight + Style.space(12))
                    radius: Style.space(8)
                    color: current || resRowArea.containsMouse ? win.navHoverBg : "transparent"
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.title
                    Text {
                      id: resRowText
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(35)
                      anchors.right: parent.right
                      anchors.rightMargin: Style.space(8)
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: resRow.modelData.title
                      color: resRow.current || resRowArea.containsMouse ? win.ink : win.muted
                      font.family: win.uiFont
                      font.pixelSize: Style.font.body
                      font.weight: Font.Medium
                      wrapMode: Text.WordWrap
                      maximumLineCount: 2
                      elide: Text.ElideRight
                    }
                    MouseArea {
                      id: resRowArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: win.openSearchResult(resGrp.modelData.pane, resRow.modelData.item)
                    }
                  }
                }

                Item { width: 1; height: Style.space(8) }
              }
            }
          }
        }

        // Footer: keyboard shortcuts.
        Rectangle {
          id: helpRow
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.leftMargin: Style.space(12)
          anchors.rightMargin: Style.space(12)
          anchors.bottomMargin: Style.space(12)
          height: Style.space(28)
          radius: Style.space(8)
          activeFocusOnTab: true
          color: win.helpOpen ? win.navSelectedBg : (helpArea.containsMouse ? win.navHoverBg : "transparent")
          border.width: helpRow.activeFocus ? 2 : 0
          border.color: Util.alpha(win.accent, 0.65)
          Accessible.role: Accessible.Button
          Accessible.name: "Keyboard shortcuts"
          Keys.onReturnPressed: function(e) { e.accepted = true; win.helpOpen = !win.helpOpen }
          Keys.onSpacePressed: function(e) { e.accepted = true; win.helpOpen = !win.helpOpen }
          Text {
            id: helpGlyph
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(16)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: "\u{f030c}"
            color: helpArea.containsMouse || win.helpOpen ? win.ink : win.ink3
            font.family: win.iconFont
            font.pixelSize: Style.font.subtitle
          }
          Text {
            anchors.left: helpGlyph.right
            anchors.leftMargin: Style.space(9)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Keyboard shortcuts"
            color: helpArea.containsMouse || win.helpOpen ? win.ink : win.muted
            font.family: win.uiFont
            font.pixelSize: Style.font.subtitle
            font.weight: Font.Medium
          }
          Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(5)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(18)
            height: Style.space(18)
            radius: Style.space(5)
            color: win.cardBg
            border.width: 1
            border.color: win.edge
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "?"
              color: win.ink3
              font.family: win.monoFont
              font.pixelSize: Style.font.caption
            }
          }
          MouseArea {
            id: helpArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: win.helpOpen = !win.helpOpen
          }
        }
      }

      // ============================================================== CONTENT SHEET
      Rectangle {
        id: sheet
        anchors.left: sidebar.right
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        anchors.bottomMargin: Style.space(8)
        radius: Style.space(12)
        color: win.surface
        border.width: 1
        border.color: win.edge
      }

      Flickable {
        id: contentFlick
        anchors.fill: sheet
        anchors.margins: 1
        contentWidth: width
        contentHeight: mainCol.implicitHeight + Style.space(56)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        QQC.ScrollBar.vertical: QQC.ScrollBar {
          policy: QQC.ScrollBar.AsNeeded
          topPadding: Style.space(10)
          bottomPadding: Style.space(10)
          contentItem: Rectangle {
            implicitWidth: 5
            radius: 3
            color: Util.alpha(win.ink, 0.20)
          }
        }

        Column {
          id: mainCol
          readonly property real innerW: Math.min(Style.space(640), contentFlick.width - Style.space(64))
          x: Math.round((contentFlick.width - innerW) / 2)
          y: Style.space(36)
          width: innerW
          spacing: 0

          // Single clean Pane Header: title + subtitle on left, quiet Undo + Send test on right
          Item {
            width: parent.width
            height: Math.max(paneHeadCol.implicitHeight, paneActRow.implicitHeight) + Style.space(18)

            Column {
              id: paneHeadCol
              anchors.left: parent.left
              anchors.right: paneActRow.left
              anchors.rightMargin: Style.space(16)
              spacing: Style.space(4)
              Text {
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: win.currentPaneMeta.title
                color: win.ink
                font.family: win.uiFont
                font.pixelSize: Style.font.display
                font.weight: Font.Medium
                font.letterSpacing: -0.16
              }
              Text {
                width: parent.width
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: win.testAlertNotice.length > 0 ? win.testAlertNotice
                  : win.pickingColor ? "Click any pixel to pick a color…"
                  : win.currentPaneMeta.subtitle
                color: win.testAlertNotice.length > 0 ? win.accent
                  : win.pickingColor ? win.warnTone : win.ink3
                font.family: win.uiFont
                font.pixelSize: Style.font.body
              }
            }

            Row {
              id: paneActRow
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.topMargin: Style.space(2)
              spacing: Style.space(8)
              ActionBtn {
                glyph: "\u{f054c}"
                label: ""
                accessibleLabel: "Undo last change"
                tip: "Undo last change"
                tipKey: "Ctrl Z"
                ghost: true
                interactive: !!(win.service && win.service.canUndoPolicy)
                onClicked: if (win.service) win.service.undoPolicy()
              }
              ActionBtn {
                label: "Send test"
                ghost: true
                onClicked: win.triggerTestAlert()
              }
            }
          }

          PluginSettings {
            readonly property string paneId: "plugins"
            visible: win.activePane === "plugins"
            width: parent.width
            bridge: win.service.plugins
            service: win.service
            ink: win.ink
          }

          // ========================================================== PANE 0: GENERAL
          Column {
            readonly property string paneId: "general"
            visible: win.activePane === "general"
            width: parent.width

            Section {
              first: true
              title: "Bar"
              keywords: "bar preview icon workspace switcher"
              // Live bar preview: workspace badges and the WatchOut icon as the bar draws them.
              Item {
                visible: !win.searching
                width: parent.width
                height: Style.space(64)
                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: parent.width
                  height: Style.space(36)
                  radius: Style.space(6)
                  color: win.stageBg
                  border.width: 1
                  border.color: win.hairline

                  Row {
                    anchors.left: parent.left; anchors.leftMargin: Style.space(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(5)
                    Repeater {
                      model: [1, 2, 3, 4, 5, 6]
                      delegate: Rectangle {
                        required property int modelData
                        readonly property bool isCur: modelData === 1
                        readonly property bool hasUnread: modelData === 2 && win.ws.showOnSwitcher !== false
                        readonly property bool isMuted: !!(win.ws.mutedPages && win.ws.mutedPages.indexOf(modelData) >= 0)
                        readonly property string style: String(win.ws.badgeStyle || "Dot")
                        height: Style.space(22)
                        width: (hasUnread && style === "Count") ? Style.space(38) : Style.space(26)
                        radius: Style.space(4)
                        color: isCur ? win.activeNavBg
                          : (hasUnread && style === "Glow") ? Util.alpha(win.accent, 0.24)
                          : hasUnread ? Util.alpha(win.ink, 0.06) : "transparent"
                        border.width: isCur || (hasUnread && (style === "Ring" || style === "Count")) ? 1 : 0
                        border.color: isCur ? win.activeNavBorder : win.accent

                        Row {
                          anchors.centerIn: parent
                          spacing: Style.space(4)
                          Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: String(modelData)
                            color: isCur ? win.accent : isMuted ? win.dim : win.ink
                            font.family: win.monoFont
                            font.pixelSize: Style.font.caption
                            font.weight: isCur ? Font.Bold : Font.Normal
                            font.features: ({ "tnum": 1 })
                          }
                          Rectangle {
                            visible: hasUnread && style === "Count"
                            anchors.verticalCenter: parent.verticalCenter
                            width: Style.space(14); height: Style.space(14); radius: Style.space(7)
                            color: win.accent
                            Text {
                              anchors.centerIn: parent
                              textFormat: Text.PlainText; text: "3"; color: win.onAccent
                              font.family: win.monoFont; font.pixelSize: Style.font.caption - 1; font.weight: Font.Bold
                            }
                          }
                        }
                        Rectangle {
                          visible: hasUnread && style === "Dot"
                          anchors.top: parent.top; anchors.right: parent.right; anchors.margins: Style.space(2)
                          width: Style.space(5); height: width; radius: width / 2
                          color: win.accent
                        }
                        Rectangle {
                          visible: isMuted
                          anchors.top: parent.top; anchors.right: parent.right; anchors.margins: Style.space(2)
                          width: Style.space(5); height: width; radius: width / 2
                          color: win.warnTone
                        }
                      }
                    }
                  }

                  Text {
                    anchors.centerIn: parent
                    visible: parent.width > Style.space(460)
                    textFormat: Text.PlainText
                    text: Qt.formatDateTime(new Date(), "ddd d MMM  HH:mm")
                    color: win.muted
                    font.family: win.uiFont
                    font.pixelSize: Style.font.caption
                    font.features: ({ "tnum": 1 })
                  }

                  // The WatchOut icon as the bar shows it for the chosen badge style.
                  Row {
                    readonly property string bellBadge: String(win.general.badge || "Count")
                    readonly property int cnt: win.service ? Math.max(3, win.service.unreadCount) : 3
                    anchors.right: parent.right; anchors.rightMargin: Style.space(12)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(4)
                    BarIconImage {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(18); height: width
                      iconState: parent.bellBadge === "None" ? "normal" : "unread"
                    }
                    Text {
                      visible: parent.bellBadge === "Count"
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: String(parent.cnt)
                      color: win.barPreviewColors.accent
                      font.family: win.monoFont
                      font.pixelSize: Style.font.caption
                      font.weight: Font.DemiBold
                      font.features: ({ "tnum": 1 })
                    }
                  }
                }
              }
              FlatRow {
                title: "Bar badge"
                subtitle: "How unread notifications show on the bar icon"
                SegControl {
                  options: ["Count", "Dot", "Highlight", "None"]
                  current: String(win.general.badge || "Count")
                  onPicked: function(v) { win.generalField("badge", v) }
                }
              }
            }

            Section {
              title: "Notifications"
              FlatRow {
                title: "Show popups"
                subtitle: "Show banners on screen. Off keeps alerts in the drawer only."
                RectSwitch { checked: win.general.popupsEnabled !== false; onToggled: function(v) { win.generalField("popupsEnabled", v) } }
              }
              FlatRow {
                title: "Play sound"
                subtitle: "Play a subtle chime when new notifications arrive"
                RectSwitch { checked: win.general.soundEnabled !== false; onToggled: function(v) { win.generalField("soundEnabled", v) } }
              }
              FlatRow {
                title: "Show workspace badges"
                subtitle: "Mark unread notifications on P1–P6 in the bar's workspace switcher"
                RectSwitch { checked: win.ws.showOnSwitcher !== false; onToggled: function(v) { if (win.service) win.service.setShowOnSwitcher(v) } }
              }
              FlatRow {
                title: "Workspace badge style"
                subtitle: "How a workspace with unread notifications is marked"
                dimmed: win.ws.showOnSwitcher === false
                SegControl {
                  options: ["Dot", "Count", "Glow", "Ring"]
                  current: String(win.ws.badgeStyle || "Dot")
                  interactive: win.ws.showOnSwitcher !== false
                  onPicked: function(v) { if (win.service) win.service.setWorkspaceBadgeStyle(v) }
                }
              }
            }

            Section {
              title: "Banners"
              FlatRow {
                title: "Banner duration"
                subtitle: win.general.keepBannersUntilActed ? "Off while banners stay until acted on" : "Seconds before a banner tucks into the drawer"
                dimmed: !!win.general.keepBannersUntilActed
                StepperBox {
                  value: Math.round(Policy.clampBannerDuration(win.general.bannerDurationMs !== undefined ? win.general.bannerDurationMs : 7000) / 1000)
                  minVal: 2; maxVal: 60; step: 1; suffix: " s"
                  interactive: !win.general.keepBannersUntilActed
                  onChanged: function(v) { win.generalField("bannerDurationMs", v * 1000) }
                }
              }
              FlatRow {
                title: "Keep banners until acted on"
                subtitle: "Banners stay on screen until you dismiss or answer them"
                RectSwitch { checked: !!win.general.keepBannersUntilActed; onToggled: function(v) { win.generalField("keepBannersUntilActed", v) } }
              }
              FlatRow {
                title: "Click to copy"
                subtitle: "Clicking a notification copies its text instead of focusing the app"
                RectSwitch { checked: !!win.general.clickToCopy; onToggled: function(v) { win.generalField("clickToCopy", v) } }
              }
              FlatRow {
                title: "Show message previews"
                subtitle: "Show body text on cards and banners"
                RectSwitch { checked: win.general.showBody !== false; onToggled: function(v) { win.generalField("showBody", v) } }
              }
              FlatRow {
                title: "Media thumbnails"
                subtitle: win.general.showBody === false ? "Needs message previews" : "Show screenshots and album art inline"
                dimmed: win.general.showBody === false
                RectSwitch {
                  checked: win.general.showMediaThumbnails !== false
                  interactive: win.general.showBody !== false
                  onToggled: function(v) { win.generalField("showMediaThumbnails", v) }
                }
              }
            }

            Section {
              title: "History"
              FlatRow {
                title: "Keep history"
                subtitle: "Days to keep past notifications in the drawer"
                StepperBox {
                  value: Number(win.general.keepDays !== undefined ? win.general.keepDays : 14)
                  minVal: 1; maxVal: 90; step: 1; suffix: " d"
                  onChanged: function(v) { win.generalField("keepDays", v) }
                }
              }
              FlatRow {
                title: "Max stored items"
                subtitle: "Oldest notifications go first past this limit"
                StepperBox {
                  value: Number(win.general.maxItems !== undefined ? win.general.maxItems : 400)
                  minVal: 50; maxVal: 2000; step: 50; suffix: ""
                  onChanged: function(v) { win.generalField("maxItems", v) }
                }
              }
              FlatRow {
                title: "Default snooze"
                subtitle: "Minutes used by the Snooze action on cards"
                StepperBox {
                  value: Policy.clampSnoozeMinutes(win.general.defaultSnoozeMin)
                  minVal: 1; maxVal: 1440; step: 5; suffix: " m"
                  onChanged: function(v) { win.generalField("defaultSnoozeMin", v) }
                }
              }
            }
          }

          // ========================================================== PANE 1: FOCUS & WORKSPACES
          Column {
            readonly property string paneId: "focus"
            visible: win.activePane === "focus"
            width: parent.width

            Section {
              first: true
              title: "Scheduled profiles"
              count: win.profiles.length > 0 ? String(win.profiles.length) : ""
              keywords: "focus schedule timeline profile quiet hours"
              headerActions: ActionBtn {
                label: "New profile"
                glyph: "\u{f0415}"
                textAccent: true
                interactive: !(win.draft && win.draft.isNew)
                onClicked: { win.draft = win.newDraft(); win.scrollToProfileEditor() }
              }

              // 24-hour coverage. Each lane uses soft tint + 3px left cap; overnight spans
              // label only their longer segment so names never clip to "Deep...".
              Item {
                id: timelineBox
                visible: !win.searching && win.profiles.length > 0
                readonly property var layout: Policy.timelineLanes(win.profiles)
                readonly property int laneH: Style.space(22)
                readonly property int laneGap: Style.space(5)
                width: parent.width
                height: Style.space(16) + track.height + Style.space(6) + ticks.height + Style.space(14)

                Item {
                  id: track
                  y: Style.space(16)
                  width: parent.width
                  height: timelineBox.layout.lanes * timelineBox.laneH + (timelineBox.layout.lanes - 1) * timelineBox.laneGap + Style.space(10)
                  Rectangle {
                    anchors.fill: parent
                    radius: Style.space(7)
                    color: win.stageBg
                  }
                  Repeater {
                    model: [0.25, 0.5, 0.75]
                    delegate: Rectangle {
                      required property real modelData
                      x: Math.round(track.width * modelData)
                      y: Style.space(4)
                      width: 1
                      height: track.height - Style.space(8)
                      color: win.hairline
                    }
                  }
                  Repeater {
                    model: timelineBox.layout.items
                    delegate: Repeater {
                      id: laneRep
                      required property var modelData
                      readonly property var prof: win.profiles[modelData.index] || ({})
                      readonly property color tone: win.profileTone(modelData.index)
                      readonly property int longestSegIdx: {
                        var segs = modelData.segments || []
                        var best = 0, bestLen = -1
                        for (var i = 0; i < segs.length; i++) {
                          var len = (segs[i].end || 0) - (segs[i].start || 0)
                          if (len > bestLen) { bestLen = len; best = i }
                        }
                        return best
                      }
                      model: modelData.segments
                      delegate: Rectangle {
                        required property var modelData
                        required property int index
                        x: Math.round(track.width * modelData.start / 1440) + 2
                        y: Style.space(5) + laneRep.modelData.lane * (timelineBox.laneH + timelineBox.laneGap)
                        width: Math.max(Style.space(6), Math.round(track.width * (modelData.end - modelData.start) / 1440) - 4)
                        height: timelineBox.laneH
                        radius: Style.space(5)
                        clip: true
                        color: Qt.tint(win.stageBg, Util.alpha(laneRep.tone, laneRep.prof.enabled ? 0.16 : 0.08))
                        Rectangle {
                          x: 0; y: 0; width: Style.space(3); height: parent.height; radius: Style.space(2)
                          color: Util.alpha(laneRep.tone, laneRep.prof.enabled ? 1.0 : 0.45)
                        }
                        Text {
                          visible: index === laneRep.longestSegIdx && parent.width > Style.space(48)
                          anchors.fill: parent
                          anchors.leftMargin: Style.space(9)
                          anchors.rightMargin: Style.space(6)
                          verticalAlignment: Text.AlignVCenter
                          textFormat: Text.PlainText
                          text: String(laneRep.prof.name || "Profile")
                          color: laneRep.prof.enabled ? laneRep.tone : win.muted
                          font.family: win.uiFont
                          font.pixelSize: Style.font.caption - 1
                          font.weight: Font.Medium
                          elide: Text.ElideRight
                        }
                      }
                    }
                  }
                  // Current time needle in theme accent (no 5th lime-green hue)
                  Rectangle {
                    readonly property real frac: {
                      var dt = new Date(win.nowStamp)
                      return (dt.getHours() * 60 + dt.getMinutes()) / 1440.0
                    }
                    x: Math.round(parent.width * frac) - 1
                    y: -Style.space(2)
                    width: 2
                    height: parent.height + Style.space(4)
                    radius: 1
                    color: win.accent
                  }
                }

                Item {
                  id: ticks
                  anchors.top: track.bottom
                  anchors.topMargin: Style.space(6)
                  width: parent.width
                  height: Style.space(14)
                  Repeater {
                    model: ["00:00", "06:00", "12:00", "18:00", "24:00"]
                    delegate: Text {
                      required property string modelData
                      required property int index
                      x: index === 0 ? 0 : index === 4 ? ticks.width - width : Math.round(ticks.width * index / 4 - width / 2)
                      textFormat: Text.PlainText
                      text: modelData
                      color: win.ink3
                      font.family: win.monoFont
                      font.pixelSize: Style.font.caption - 1
                      font.features: ({ "tnum": 1 })
                    }
                  }
                }
              }

              EmptyNote {
                visible: win.profiles.length === 0
                text: "No profiles yet. A profile quiets banners and sound on a schedule, like weekday evenings or deep-work mornings."
              }

              Repeater {
                model: win.profiles
                delegate: ListRow {
                  id: profRow
                  required property var modelData
                  required property int index
                  dot: true
                  leadColor: win.profileTone(index)
                  dimmed: !modelData.enabled
                  editing: !!(win.draft && String(win.draft.id) === String(modelData.id))
                  title: String(modelData.name || "Untitled")
                  subtitle: {
                    var pages = (modelData.mutedPages && modelData.mutedPages.length > 0)
                      ? ("P" + Array.from(modelData.mutedPages).join(", P"))
                      : "All workspaces"
                    var prio = modelData.priority !== undefined ? ("Priority " + Number(modelData.priority)) : ""
                    return String(modelData.start || "00:00") + "–" + String(modelData.end || "00:00")
                      + "  ·  " + win.daysLabel(modelData.days) + "  ·  " + pages + (prio ? ("  ·  " + prio) : "")
                  }
                  searchExtra: String(modelData.shortcut || "") + " profile schedule"
                  Row {
                    spacing: Style.space(8)
                    Rectangle {
                      visible: String(modelData.shortcut || "").length > 0
                      anchors.verticalCenter: parent.verticalCenter
                      height: Style.space(22)
                      width: Math.min(scTxt.implicitWidth, Style.space(140)) + Style.space(14)
                      radius: Style.space(5)
                      color: win.stageBg
                      border.width: 1
                      border.color: win.hairline
                      Text {
                        id: scTxt
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, Style.space(140))
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: String(modelData.shortcut || "")
                        color: win.ink3
                        font.family: win.monoFont
                        font.pixelSize: Style.font.caption - 1
                      }
                    }
                    ActionBtn {
                      anchors.verticalCenter: parent.verticalCenter
                      label: profRow.editing ? "Done" : "Edit"
                      ghost: !profRow.editing
                      primary: profRow.editing
                      onClicked: if (profRow.editing) win.draft = null; else win.editProfile(profRow.modelData)
                    }
                    RectSwitch {
                      anchors.verticalCenter: parent.verticalCenter
                      checked: !!modelData.enabled
                      accessibleLabel: String(modelData.name || "Profile")
                      onToggled: if (win.service) win.service.toggleProfile(String(modelData.id))
                    }
                  }
                }
              }
            }
            // Inline profile editor, under the list it edits.
            Item { visible: win.draft !== null; width: 1; height: Style.space(12) }
            Card {
              id: profileEditorCard
              visible: win.draft !== null
              emphasized: true
              StepHeader {
                title: win.draft && !win.draft.isNew ? "Edit profile" : "New profile"
                hint: "Quiet banners and sound on these days and hours. Higher priority wins when profiles overlap."
              }
              Row {
                width: parent.width
                spacing: Style.space(20)
                readonly property real colW: (width - Style.space(20)) / 2

                // Left column
                Column {
                  width: parent.colW
                  spacing: Style.space(10)

                  Column {
                    width: parent.width; spacing: Style.space(4)
                    Text { textFormat: Text.PlainText; text: "Name"; color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption }
                    BoundInput {
                      width: parent.width
                      boundText: win.draft ? String(win.draft.name || "") : ""
                      placeholder: "Focus Profile"
                      onEdited: function(v) { if (win.draft) win.draft.name = v }
                      onCommitted: function(v) { if (win.draft) win.draft.name = v }
                    }
                  }

                  Column {
                    width: parent.width; spacing: Style.space(4)
                    Text { textFormat: Text.PlainText; text: "Active days"; color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption }
                    Row {
                      width: parent.width; spacing: Style.space(4)
                      Repeater {
                        model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
                        delegate: Rectangle {
                          required property string modelData
                          required property int index
                          readonly property bool on: !!(win.draft && win.draft.days && win.draft.days.indexOf(index) >= 0)
                          width: (parent.width - Style.space(24)) / 7
                          height: Style.space(26); radius: Style.space(5)
                          color: on ? win.activeNavBg : win.stageBg
                          border.width: 1; border.color: on ? win.activeNavBorder : win.edge
                          Text {
                            anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData
                            color: on ? win.accent : win.muted
                            font.family: win.uiFont; font.pixelSize: Style.font.caption; font.weight: on ? Font.DemiBold : Font.Normal
                          }
                          MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                              if (!win.draft) return
                              var d2 = Object.assign({}, win.draft)
                              var arr = Array.from(d2.days || [])
                              var pos = arr.indexOf(index)
                              if (pos >= 0) arr.splice(pos, 1); else arr.push(index)
                              arr.sort()
                              d2.days = arr
                              win.draft = d2
                            }
                          }
                        }
                      }
                    }
                  }

                  Row {
                    width: parent.width; spacing: Style.space(8)
                    Column {
                      width: (parent.width - Style.space(24)) / 2; spacing: Style.space(4)
                      Text { textFormat: Text.PlainText; text: "Starts (HH:MM)"; color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption }
                      BoundInput {
                        width: parent.width
                        boundText: win.draft ? String(win.draft.start || "09:00") : ""
                        onEdited: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.start = v; win.draft = d2 } }
                        onCommitted: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.start = v; win.draft = d2 } }
                      }
                    }
                    Text { textFormat: Text.PlainText; anchors.bottom: parent.bottom; bottomPadding: Style.space(6); text: "→"; color: win.muted; font.family: win.uiFont }
                    Column {
                      width: (parent.width - Style.space(24)) / 2; spacing: Style.space(4)
                      Text { textFormat: Text.PlainText; text: "Ends (HH:MM)"; color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption }
                      BoundInput {
                        width: parent.width
                        boundText: win.draft ? String(win.draft.end || "12:00") : ""
                        onEdited: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.end = v; win.draft = d2 } }
                        onCommitted: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.end = v; win.draft = d2 } }
                      }
                    }
                  }

                  Column {
                    width: parent.width; spacing: Style.space(4)
                    Text { textFormat: Text.PlainText; text: "Shortcut key (optional)"; color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption }
                    BoundInput {
                      width: parent.width
                      boundText: win.draft ? String(win.draft.shortcut || "") : ""
                      placeholder: "e.g. SUPER + ALT + 1"
                      textColor: win.accent
                      onEdited: function(v) { if (win.draft) win.draft.shortcut = v }
                      onCommitted: function(v) { if (win.draft) win.draft.shortcut = v }
                    }
                  }
                }

                // Right column
                Column {
                  width: parent.colW
                  spacing: Style.space(10)

                  Item {
                    width: parent.width; height: Style.space(26)
                    Text { textFormat: Text.PlainText; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Mute banners"; color: win.ink; font.family: win.uiFont; font.pixelSize: Style.font.bodySmall }
                    RectSwitch {
                      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                      checked: !!(win.draft && win.draft.muteBanners)
                      onToggled: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.muteBanners = v; win.draft = d2 } }
                    }
                  }
                  Item {
                    width: parent.width; height: Style.space(26)
                    Text { textFormat: Text.PlainText; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Mute sound"; color: win.ink; font.family: win.uiFont; font.pixelSize: Style.font.bodySmall }
                    RectSwitch {
                      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                      checked: !!(win.draft && win.draft.muteSound)
                      onToggled: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.muteSound = v; win.draft = d2 } }
                    }
                  }

                  Column {
                    width: parent.width; spacing: Style.space(4)
                    Text { textFormat: Text.PlainText; text: "Target workspaces (empty = all)"; color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption }
                    Row {
                      width: parent.width; spacing: Style.space(4)
                      Repeater {
                        model: [1, 2, 3, 4, 5, 6]
                        delegate: Rectangle {
                          required property int modelData
                          readonly property bool on: !!(win.draft && win.draft.mutedPages && win.draft.mutedPages.indexOf(modelData) >= 0)
                          width: (parent.width - Style.space(20)) / 6
                          height: Style.space(26); radius: Style.space(5)
                          color: on ? win.activeNavBg : win.stageBg
                          border.width: 1; border.color: on ? win.activeNavBorder : win.edge
                          Text {
                            anchors.centerIn: parent; textFormat: Text.PlainText; text: "P" + modelData
                            color: on ? win.accent : win.muted
                            font.family: win.monoFont; font.pixelSize: Style.font.caption; font.weight: on ? Font.DemiBold : Font.Normal
                          }
                          MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                              if (!win.draft) return
                              var d2 = Object.assign({}, win.draft)
                              var arr = Array.from(d2.mutedPages || [])
                              var pos = arr.indexOf(modelData)
                              if (pos >= 0) arr.splice(pos, 1); else arr.push(modelData)
                              arr.sort()
                              d2.mutedPages = arr
                              win.draft = d2
                            }
                          }
                        }
                      }
                    }
                  }

                  Column {
                    width: parent.width; spacing: Style.space(4)
                    Text { textFormat: Text.PlainText; text: "Allowed apps (comma-separated)"; color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption }
                    BoundInput {
                      width: parent.width
                      boundText: win.draft && win.draft.allowApps ? Array.from(win.draft.allowApps).join(", ") : ""
                      placeholder: "cursor, slack"
                      onEdited: function(v) {
                        if (!win.draft) return
                        win.draft.allowApps = v.split(",").map(function(s) { return s.trim() }).filter(Boolean)
                      }
                      onCommitted: function(v) {
                        if (!win.draft) return
                        win.draft.allowApps = v.split(",").map(function(s) { return s.trim() }).filter(Boolean)
                      }
                    }
                  }

                  Item {
                    width: parent.width; height: Style.space(28)
                    Text { textFormat: Text.PlainText; anchors.left: parent.left; anchors.right: prioStepper.left; anchors.rightMargin: Style.space(8); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: "Priority"; color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption }
                    StepperBox {
                      id: prioStepper
                      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                      value: win.draft && win.draft.priority !== undefined ? Number(win.draft.priority) : 10
                      minVal: -999; maxVal: 999; step: 5
                      onChanged: function(v) { if (win.draft) { var d2 = Object.assign({}, win.draft); d2.priority = v; win.draft = d2 } }
                    }
                  }
                }
              }

              // Editor footer
              Rectangle { width: parent.width; height: 1; color: win.hairline }
              Item {
                width: parent.width; height: Style.space(30)
                Text {
                  anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: win.draftTimeValid ? "" : "Enter valid HH:MM start & end times (must differ)"
                  color: !win.draftTimeValid ? win.danger : win.muted
                  font.family: win.uiFont; font.pixelSize: Style.font.caption
                }
                Row {
                  anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(8)
                  ActionBtn {
                    visible: !!(win.draft && !win.draft.isNew)
                    label: win.profDeleteArmed ? "Click again to delete" : "Delete"
                    dangerTone: true
                    onClicked: {
                      if (!win.profDeleteArmed) { win.profDeleteArmed = true; profDelTimer.restart(); return }
                      win.profDeleteArmed = false
                      if (win.service && win.draft) win.service.commitProfile(win.draft.id, null)
                      win.draft = null
                    }
                  }
                  ActionBtn {
                    label: "Cancel"
                    onClicked: win.draft = null
                  }
                  ActionBtn {
                    label: "Save profile"; primary: true
                    interactive: win.draftTimeValid
                    onClicked: {
                      if (win.service && win.draft && win.draftTimeValid) {
                        var p = Object.assign({}, win.draft)
                        delete p.isNew
                        if (!String(p.name || "").trim()) p.name = "Focus Profile"
                        win.service.upsertProfile(p)
                      }
                      win.draft = null
                    }
                  }
                }
              }
            }

            Section {
              title: "Workspaces"
              hint: "Pages P1–P6 of the bar's workspace switcher"
              FlatRow {
                title: "Scope drawer to current page"
                subtitle: "Show only notifications from the active workspace page"
                RectSwitch { checked: !!win.ws.currentPageOnly; onToggled: function(v) { if (win.service) win.service.setCurrentPageOnly(v) } }
              }
              FlatRow {
                title: "Mute workspaces"
                subtitle: "Silence banners and sound on these pages"
                Rectangle {
                  height: Style.space(30)
                  width: pgMuteRow.implicitWidth + Style.space(6)
                  radius: Style.space(7)
                  color: win.stageBg
                  Row {
                    id: pgMuteRow
                    x: Style.space(3); y: Style.space(3)
                    height: parent.height - Style.space(6)
                    spacing: Style.space(2)
                    Repeater {
                      model: [1, 2, 3, 4, 5, 6]
                      delegate: Rectangle {
                        id: pgMuteCell
                        required property int modelData
                        readonly property bool isMuted: !!(win.ws.mutedPages && win.ws.mutedPages.indexOf(modelData) >= 0)
                        activeFocusOnTab: true
                        width: Style.space(42); height: parent.height; radius: Style.space(5)
                        color: isMuted ? win.ctrlBg : (pgArea.containsMouse ? Util.alpha(win.ink, 0.05) : "transparent")
                        border.width: pgMuteCell.activeFocus ? 2 : 0
                        border.color: Util.alpha(win.accent, 0.65)
                        Accessible.role: Accessible.CheckBox
                        Accessible.name: "Mute P" + modelData
                        Accessible.checked: isMuted
                        Keys.onReturnPressed: function(e) { e.accepted = true; if (win.service) win.service.toggleMutedPage(modelData) }
                        Keys.onSpacePressed: function(e) { e.accepted = true; if (win.service) win.service.toggleMutedPage(modelData) }
                        Row {
                          anchors.centerIn: parent
                          spacing: Style.space(3)
                          Text {
                            visible: pgMuteCell.isMuted
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "\u{f009b}"
                            color: win.muted
                            font.family: win.iconFont
                            font.pixelSize: Style.font.caption - 1
                          }
                          Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "P" + modelData
                            color: pgMuteCell.isMuted ? win.ink : win.ink3
                            font.family: win.monoFont
                            font.pixelSize: Style.font.caption
                            font.weight: pgMuteCell.isMuted ? Font.DemiBold : Font.Normal
                            font.features: ({ "tnum": 1 })
                          }
                        }
                        MouseArea {
                          id: pgArea
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onClicked: if (win.service) win.service.toggleMutedPage(modelData)
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          // ========================================================== PANE 2: APPS & RULES
          Column {
            readonly property string paneId: "apps"
            visible: win.activePane === "apps"
            width: parent.width

            Section {
              first: true
              title: "Apps"
              count: win.yourApps.length > 0 ? String(win.yourApps.length) : ""
              hint: "Apps that have notified, and apps you added. Mute one, let it through Focus, or fold its updates into one card"
              keywords: "apps rules mute coalesce stack allow focus add custom"
              headerActions: ActionBtn {
                label: "Add app"
                glyph: "\u{f0415}"
                textAccent: true
                onClicked: win.openAppAdd()
              }
              EmptyNote {
                visible: win.yourApps.length === 0 && !win.appAddOpen
                text: "No apps yet. Pick one from Installed apps below, add one by name, or wait for a notification."
              }
              Repeater {
                model: win.yourApps
                delegate: AppRuleRow {
                  required property var modelData
                  appKey: String(modelData.appKey || "")
                  appName: String(modelData.appName || modelData.appKey || "")
                  // Added by name in Settings: the user's own entry, so it can be removed.
                  removable: !!(rule && rule.custom)
                }
              }
            }

            // Adding an app by name, for senders that aren't in the Apps list.
            Card {
              id: appAddCard
              visible: win.appAddOpen
              emphasized: true
              Column {
                width: parent.width
                spacing: Style.space(6)
                FieldLabel { text: "App name, as it appears on its notifications"; active: true }
                BoundInput {
                  id: appAddInput
                  width: parent.width
                  placeholder: "e.g. Backup script"
                  boundText: win.appAddName
                  onEdited: function(v) { win.appAddName = v; win.appAddError = "" }
                  onSubmitted: function(v) { win.appAddName = v; win.submitAppAdd() }
                }
                Text {
                  visible: win.appAddError.length > 0
                  width: parent.width
                  wrapMode: Text.WordWrap
                  textFormat: Text.PlainText
                  text: win.appAddError
                  color: win.danger
                  font.family: win.uiFont
                  font.pixelSize: Style.font.body
                }
                FieldLabel {
                  width: parent.width
                  wrapMode: Text.WordWrap
                  text: "For apps that aren't in Omarchy's Apps list, such as a script that sends notify-send -a \"My backup script\"."
                }
              }
              Row {
                anchors.right: parent.right
                spacing: Style.space(8)
                ActionBtn { label: "Cancel"; ghost: true; onClicked: win.closeAppAdd() }
                ActionBtn { objectName: "appAddSubmit"; label: "Add app"; primary: true; onClicked: win.submitAppAdd() }
              }
            }

            // Omarchy's Apps list, grouped by category so an app can have rules before it notifies.
            Section {
              title: "Installed apps"
              count: win.installedRows.length > 0 ? String(win.installedRows.length) : ""
              hint: "From Omarchy's Apps list. Set rules before an app sends anything"
              keywords: "installed apps launcher omarchy desktop entries web development office internet media utilities system games"
              headerActions: BoundInput {
                width: Style.space(180)
                placeholder: "Filter apps"
                boundText: win.appFilter
                onEdited: function(v) { win.appFilter = v }
              }
              EmptyNote {
                visible: win.filteredInstalledRows.length === 0
                text: win.appFilter.trim().length > 0 ? "No installed apps match “" + win.appFilter.trim() + "”."
                  : "Every installed app is already in your apps above."
              }
              Repeater {
                model: win.installedAppGroups
                delegate: Column {
                  id: appGrp
                  required property var modelData
                  required property int index
                  readonly property string groupId: String(modelData.id || "other")
                  readonly property string groupLabel: String(modelData.label || "Other")
                  readonly property var groupApps: modelData.apps || []
                  readonly property bool forcedOpen: win.appFilter.trim().length > 0 || win.searching
                  readonly property bool open: forcedOpen || !win.isAppGroupCollapsed(groupId)
                  // Exposes group and member names to Section.matched without defining `title`,
                  // so sidebar search still indexes individual AppRuleRow items inside.
                  readonly property string searchText: {
                    var parts = [groupLabel]
                    for (var i = 0; i < groupApps.length; i++)
                      parts.push(String(groupApps[i].appName || ""), String(groupApps[i].appKey || ""))
                    return parts.join(" ")
                  }
                  width: parent.width
                  visible: !win.searching || win.matchesSearch(searchText)

                  Rectangle {
                    visible: appGrp.y > 0
                    width: parent.width
                    height: 1
                    color: win.hairline
                  }

                  Item {
                    width: parent.width
                    height: Style.space(42)

                    Rectangle {
                      id: appGrpHdr
                      objectName: "appGroupHeader-" + appGrp.groupId
                      anchors.left: parent.left
                      anchors.leftMargin: -Style.space(8)
                      anchors.right: parent.right
                      anchors.rightMargin: -Style.space(8)
                      anchors.verticalCenter: parent.verticalCenter
                      height: Style.space(30)
                      radius: Style.space(7)
                      activeFocusOnTab: true
                      color: appGrpArea.containsMouse ? win.navHoverBg : "transparent"
                      border.width: appGrpHdr.activeFocus ? 2 : 0
                      border.color: Util.alpha(win.accent, 0.65)
                      Accessible.role: Accessible.Button
                      Accessible.name: appGrp.groupLabel + ", " + appGrp.groupApps.length + (appGrp.open ? ", expanded" : ", collapsed")
                      Keys.onReturnPressed: function(e) { e.accepted = true; win.setAppGroupCollapsed(appGrp.groupId, appGrp.open) }
                      Keys.onSpacePressed: function(e) { e.accepted = true; win.setAppGroupCollapsed(appGrp.groupId, appGrp.open) }

                      Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Style.space(8)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(6)
                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: appGrp.groupLabel
                          color: appGrpArea.containsMouse ? win.ink : win.muted
                          font.family: win.uiFont
                          font.pixelSize: Style.font.bodySmall
                          font.weight: Font.DemiBold
                          Behavior on color { ColorAnimation { duration: win.motion(150) } }
                        }
                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: String(appGrp.groupApps.length)
                          color: win.ink3
                          font.family: win.monoFont
                          font.pixelSize: Style.font.caption
                          font.weight: Font.Medium
                          font.features: ({ "tnum": 1 })
                        }
                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: "\u{f0140}"
                          rotation: appGrp.open ? 0 : -90
                          color: win.ink3
                          font.family: win.iconFont
                          font.pixelSize: Style.font.caption
                          Behavior on rotation { NumberAnimation { duration: win.motion(200); easing.type: Easing.OutCubic } }
                        }
                      }

                      MouseArea {
                        id: appGrpArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.setAppGroupCollapsed(appGrp.groupId, appGrp.open)
                      }
                    }
                  }

                  // Category rows fold away with height and opacity together, matching the sidebar.
                  Item {
                    id: appGrpBody
                    objectName: "appGroupBody-" + appGrp.groupId
                    width: parent.width
                    height: appGrp.open ? appGrpList.implicitHeight : 0
                    opacity: appGrp.open ? 1 : 0
                    visible: height > 0
                    clip: true
                    Behavior on height { NumberAnimation { duration: win.motion(200); easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: win.motion(200); easing.type: Easing.OutCubic } }

                    Column {
                      id: appGrpList
                      width: parent.width
                      Repeater {
                        model: appGrp.groupApps
                        delegate: AppRuleRow {
                          required property var modelData
                          appKey: String(modelData.appKey || "")
                          appName: String(modelData.appName || modelData.appKey || "")
                          idleSubtitle: "No notifications yet"
                        }
                      }
                    }
                  }
                }
              }
            }
          }

          // ========================================================== PANE 2B: WEBHOOKS
          Column {
            readonly property string paneId: "webhooks"
            visible: win.activePane === "webhooks"
            width: parent.width

            // Two steps, top to bottom: is the listener on, and can the internet
            // reach it. The address override is tucked into Advanced address.
            Section {
              first: true
              title: "Connection"
              headerActions: ActionBtn {
                label: "Webhook guide"
                ghost: true
                onClicked: Qt.openUrlExternally("https://github.com/owainharris/omarchy-notifications/blob/main/docs/webhooks.md")
              }
              keywords: "listener tailscale funnel public address base url internet advanced"
              StatusRow {
                readonly property bool enabledInPolicy: !!(win.service && win.service.webhooksEnabled)
                tone: win.webhookStatus.socketActive ? win.okTone : (enabledInPolicy ? win.warnTone : win.ink3)
                title: "Webhook listener"
                subtitle: win.webhookStatus.socketActive
                  ? "Listening on 127.0.0.1:" + Number(win.webhookStatus.port || 8787) + " · local requests accepted"
                  : enabledInPolicy
                    ? "Enabled · listener socket is stopped (toggle off and on to retry)"
                    : "Off · webhooks can't reach this computer"
                RectSwitch {
                  checked: !!(win.service && win.service.webhooksEnabled)
                  accessibleLabel: "Webhook listener"
                  onToggled: function(v) { if (win.service) win.service.setWebhooksEnabled(v) }
                }
              }

              StatusRow {
                tone: win.funnelOn ? win.okTone : win.webhookStatus.tailscaleRunning ? win.ink3 : win.warnTone
                title: "Public access (Tailscale Funnel)"
                subtitle: win.funnelOn ? "On · services on the internet can reach your webhooks at" : win.funnelSubtitle
                detail: win.funnelOn ? String(win.webhookStatus.funnelUrl || win.webhookStatus.suggestedBaseUrl || "") : ""
                ActionBtn {
                  label: win.funnelOn
                    ? (win.service && win.service.funnelBusy ? "Stopping…" : "Stop Funnel")
                    : (win.service && win.service.funnelBusy ? "Starting…" : "Start Funnel")
                  glyph: win.funnelOn ? "" : "\u{f0318}"
                  interactive: !!win.service && !win.service.funnelBusy
                  onClicked: win.funnelOn ? win.service.stopFunnel() : win.service.startFunnel()
                }
              }

              // What went wrong and how to fix it, right under the button that failed.
              Item {
                visible: win.funnelProblem.length > 0
                width: parent.width
                height: funnelProblemBox.height + Style.space(14)
                Rectangle {
                  id: funnelProblemBox
                  width: parent.width
                  height: funnelProblemCol.implicitHeight + Style.space(20)
                  radius: Style.space(6)
                  color: Util.alpha(win.funnelErrorShown ? win.danger : win.warnTone, 0.10)
                  border.width: 1
                  border.color: Util.alpha(win.funnelErrorShown ? win.danger : win.warnTone, 0.40)
                  Column {
                    id: funnelProblemCol
                    x: Style.space(12); y: Style.space(10)
                    width: parent.width - Style.space(24)
                    spacing: Style.space(8)
                    Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      wrapMode: Text.Wrap
                      text: win.funnelProblem
                      color: win.funnelErrorShown ? win.danger : win.warnTone
                      font.family: win.uiFont
                      font.pixelSize: Style.font.bodySmall
                    }
                    Row {
                      visible: openTsBtn.visible || listenerOnBtn.visible
                      spacing: Style.space(8)
                      ActionBtn {
                        id: openTsBtn
                        visible: !!(win.service && win.service.funnelActionUrl) && win.funnelErrorShown
                        label: "Open Tailscale"
                        glyph: "\u{f03cc}" // md-open-in-new
                        onClicked: win.service.openExternal(win.service.funnelActionUrl)
                      }
                      ActionBtn {
                        id: listenerOnBtn
                        visible: !win.funnelErrorShown && win.funnelOn && !win.webhookStatus.socketActive
                        label: "Turn on the listener"
                        onClicked: if (win.service) win.service.setWebhooksEnabled(true)
                      }
                    }
                  }
                }
              }

              DisclosureRow {
                title: "Advanced address"
                subtitle: win.hookAddressSummary
                searchExtra: win.hookAdvancedSearch
                open: win.hookAdvancedOpen
                onToggled: win.hookAdvancedChoice = !win.hookAdvancedOpen
              }

              Column {
                // Searchable, so "base url" keeps the Connection section in results.
                readonly property string searchText: win.hookAdvancedSearch
                visible: win.hookAdvancedOpen
                width: parent.width
                spacing: Style.space(10)
                bottomPadding: Style.space(16)
                Column {
                  width: parent.width
                  spacing: Style.space(4)
                  FieldLabel {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: "Custom base URL · goes in front of /hooks/<token> in every webhook URL you copy. Leave empty for automatic."
                  }
                  BoundInput {
                    width: parent.width
                    boundText: String(win.webhooksCfg.baseUrl || "")
                    placeholder: String(win.webhookStatus.suggestedBaseUrl || win.effectiveWebhookBaseUrl())
                    textColor: win.accent
                    onCommitted: function(v) { if (win.service) win.service.setWebhookBaseUrl(v) }
                  }
                }
                Flow {
                  width: parent.width
                  spacing: Style.space(8)
                  ActionBtn {
                    visible: win.funnelOn && String(win.webhooksCfg.baseUrl || "") !== String(win.webhookStatus.funnelUrl || "")
                    label: "Use Funnel address"
                    onClicked: win.service.setWebhookBaseUrl(String(win.webhookStatus.funnelUrl))
                  }
                  ActionBtn {
                    visible: String(win.webhooksCfg.baseUrl || "").length > 0
                    label: "Reset to automatic"
                    onClicked: win.service.setWebhookBaseUrl("")
                  }
                  ActionBtn {
                    label: "Check again"
                    glyph: "\u{f0450}" // md-refresh
                    onClicked: if (win.service) win.service.refreshWebhookStatus()
                  }
                }
              }

              Text {
                visible: !!(win.service && win.service.webhookError && win.service.webhookError.length > 0)
                width: parent.width
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: win.service ? String(win.service.webhookError || "") : ""
                color: win.danger
                font.family: win.uiFont
                font.pixelSize: Style.font.caption
                topPadding: Style.space(4)
                bottomPadding: Style.space(12)
              }
            }

            Section {
              title: "Your webhooks"
              count: win.webhookItems.length > 0 ? String(win.webhookItems.length) : ""
              keywords: "webhook new"
              headerActions: ActionBtn {
                label: "New webhook"
                glyph: "\u{f0415}"
                textAccent: true
                onClicked: win.createNewWebhook()
              }
              EmptyNote {
                visible: win.webhookItems.length === 0
                text: "No webhooks yet. Create one to get a private URL, send a test request to it, then pick which fields become the notification."
              }
              Repeater {
                model: win.webhookItems
                delegate: ListRow {
                  id: hookRow
                  required property var modelData
                  editing: !!(win.hookDraft && win.hookDraft.id === String(modelData.id))
                  dimmed: modelData.enabled === false
                  title: String(modelData.name || "Webhook")
                  subtitle: (modelData.authMode === "header" ? "Secret header" : modelData.authMode === "hmac" ? "Signed (HMAC)" : "No secret")
                    + "  ·  " + Number(modelData.deliveryCount || 0) + " delivered"
                  searchExtra: String(modelData.authMode || "") + " webhook"
                  Row {
                    spacing: Style.space(8)
                    ActionBtn {
                      label: "Copy URL"
                      onClicked: {
                        if (win.service) win.service.copyText(win.webhookFullUrl(hookRow.modelData.token))
                        win.testAlertNotice = "Webhook URL copied"
                        noticeTimer.restart()
                      }
                    }
                    ActionBtn {
                      label: hookRow.editing ? "Done" : "Edit"
                      primary: hookRow.editing
                      onClicked: if (hookRow.editing) win.closeHookEditor(); else win.editWebhook(hookRow.modelData)
                    }
                    RectSwitch {
                      anchors.verticalCenter: parent.verticalCenter
                      checked: hookRow.modelData.enabled !== false
                      Accessible.role: Accessible.CheckBox
                      Accessible.name: String(hookRow.modelData.name || "Webhook")
                      onToggled: function(v) { if (win.service) win.service.upsertWebhook({ id: hookRow.modelData.id, enabled: v }) }
                    }
                  }
                }
              }
            }
            // Inline webhook editor in three steps.
            Item { visible: win.hookDraft !== null; width: 1; height: Style.space(12) }
            Card {
              id: webhookEditorCard
              visible: win.hookDraft !== null
              emphasized: true
              Column {
                id: hookEdCol
                // Narrow editor (the 820px window minimum): the endpoint, capture
                // and filter rows stack so inputs keep a readable width.
                readonly property bool narrow: width < Style.space(500)
                width: parent.width
                spacing: Style.space(14)

                StepHeader { step: "1"; title: "Basics"; hint: "Name the webhook, then paste its URL into the service that sends events." }
                // ---- Endpoint: name + push URL
                Grid {
                  width: parent.width
                  columns: hookEdCol.narrow ? 1 : 2
                  columnSpacing: Style.space(12)
                  rowSpacing: Style.space(10)
                  Column {
                    width: hookEdCol.narrow ? parent.width : Math.round(parent.width * 0.34)
                    spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: "Webhook name" }
                    BoundInput {
                      width: parent.width
                      placeholder: "e.g. GitHub deploys"
                      boundText: win.hookDraft ? String(win.hookDraft.name || "") : ""
                      onEdited: function(v) { win.setHookField("name", v) }
                      onCommitted: function(v) { win.setHookField("name", v) }
                    }
                  }
                  Column {
                    width: hookEdCol.narrow ? parent.width : parent.width - Math.round(parent.width * 0.34) - Style.space(12)
                    spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: "Webhook URL · paste this into the service that sends events" }
                    Row {
                      width: parent.width; spacing: Style.space(6)
                      Rectangle {
                        width: parent.width - copyUrlBtn.width - rotateBtn.width - Style.space(12)
                        height: Style.space(28); radius: Style.space(5)
                        color: win.stageBg; border.width: 1; border.color: win.edge; clip: true
                        Text {
                          anchors.fill: parent; anchors.leftMargin: Style.space(9); anchors.rightMargin: Style.space(9)
                          verticalAlignment: Text.AlignVCenter; elide: Text.ElideMiddle; textFormat: Text.PlainText
                          text: win.hookDraft ? win.webhookFullUrl(win.liveHookToken) : ""
                          color: win.accent; font.family: win.monoFont; font.pixelSize: Style.font.caption
                        }
                      }
                      ActionBtn {
                        id: copyUrlBtn
                        label: "Copy"
                        onClicked: {
                          if (win.service && win.hookDraft) win.service.copyText(win.webhookFullUrl(win.liveHookToken))
                          win.testAlertNotice = "Webhook URL copied"
                          noticeTimer.restart()
                        }
                      }
                      ActionBtn {
                        id: rotateBtn
                        label: win.hookArmed === "rotate" ? "Confirm rotate" : "Rotate"
                        dangerTone: win.hookArmed === "rotate"
                        onClicked: {
                          if (win.hookArmed !== "rotate") { win.armHook("rotate"); return }
                          win.hookArmed = ""
                          if (win.service && win.hookDraft) {
                            win.service.rotateWebhookToken(win.hookDraft.id)
                            win.testAlertNotice = "Token rotated · the old URL stops working"
                            noticeTimer.restart()
                          }
                        }
                      }
                    }
                  }
                }

                Rule {}
                StepHeader { step: "2"; title: "Payload capture & mapping"; hint: "Catch one real request, then choose which of its fields become the notification." }
                // ---- Sample payload capture
                Item {
                  width: parent.width
                  height: hookEdCol.narrow ? capTextCol.height + Style.space(8) + capBtns.height : Math.max(capTextCol.height, capBtns.height)
                  Column {
                    id: capTextCol
                    width: hookEdCol.narrow ? parent.width : parent.width - capBtns.width - Style.space(12)
                    y: hookEdCol.narrow ? 0 : Math.round((parent.height - height) / 2)
                    spacing: Style.space(2)
                    SectionTitle { width: parent.width; text: "Sample payload" }
                    Text {
                      width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText
                      text: win.captureCountdown > 0
                        ? ("Waiting for a POST to the push URL · " + win.captureCountdown + "s left")
                        : (win.hookSample && win.hookSample.fields
                          ? (win.hookSampleBodyFields.length + " payload fields" + (win.hookSampleHeaderFields.length > 0 ? (" · " + win.hookSampleHeaderFields.length + " headers") : "") + ". Click a field, then a chip to insert it.")
                          : "Listen, then send one real or test request to map its fields.")
                      color: win.captureCountdown > 0 ? win.okTone : win.muted
                      font.family: win.uiFont; font.pixelSize: Style.font.caption
                    }
                  }
                  Row {
                    id: capBtns
                    x: hookEdCol.narrow ? 0 : parent.width - width
                    y: hookEdCol.narrow ? capTextCol.height + Style.space(8) : Math.round((parent.height - height) / 2)
                    spacing: Style.space(6)
                    ActionBtn {
                      label: win.captureCountdown > 0 ? ("Listening " + win.captureCountdown + "s") : (win.hookSample ? "Listen again" : "Listen for sample")
                      accentTone: true
                      interactive: win.captureCountdown === 0
                      onClicked: {
                        if (win.service && win.hookDraft) {
                          win.service.startWebhookCapture(win.hookDraft.id)
                          win.captureCountdown = 60
                        }
                      }
                    }
                    ActionBtn {
                      label: "Copy test command"
                      onClicked: {
                        if (win.service && win.hookDraft) {
                          var url = win.webhookFullUrl(win.liveHookToken)
                          var authFlag = ""
                          if (win.hookDraft.authMode === "header") {
                            authFlag = " -H " + win.shellSingleQuote(String(win.hookDraft.authHeader || "X-Webhook-Key") + ": <YOUR_SECRET>")
                          } else if (win.hookDraft.authMode === "hmac") {
                            authFlag = " -H " + win.shellSingleQuote(String(win.hookDraft.hmacHeader || "X-Hub-Signature-256") + ": " + String(win.hookDraft.hmacPrefix || "sha256=") + "<HMAC_HEX>")
                          }
                          var cmd = "curl -X POST -H 'Content-Type: application/json'" + authFlag
                            + " -d '{\"title\":\"Deploy finished\",\"message\":\"v1.5 live\"}' " + win.shellSingleQuote(url)
                          win.service.copyText(cmd)
                          win.testAlertNotice = "Test curl command copied"
                          noticeTimer.restart()
                        }
                      }
                    }
                  }
                }

                // Captured field chips (payload fields first; headers behind a toggle)
                Flow {
                  id: chipFlow
                  readonly property var allFields: win.showSampleHeaders
                    ? win.hookSampleBodyFields.concat(win.hookSampleHeaderFields)
                    : win.hookSampleBodyFields
                  readonly property int cap: 24
                  visible: allFields.length > 0
                  width: parent.width
                  spacing: Style.space(6)
                  Repeater {
                    model: chipFlow.allFields.slice(0, chipFlow.cap)
                    delegate: Rectangle {
                      required property var modelData
                      readonly property bool isHdr: String(modelData.path || "").indexOf("headers.") === 0
                      height: Style.space(26)
                      width: chipRow.width + Style.space(18)
                      radius: Style.space(4)
                      color: chipArea.pressed ? win.activeNavBorder : chipArea.containsMouse ? win.activeNavBg : win.stageBg
                      border.width: 1; border.color: chipArea.containsMouse ? win.activeNavBorder : win.edge
                      Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: Style.space(6)
                        Text {
                          id: chipPath
                          anchors.verticalCenter: parent.verticalCenter
                          width: Math.min(implicitWidth, Style.space(160))
                          elide: Text.ElideMiddle
                          textFormat: Text.PlainText
                          text: String(modelData.path || "")
                          color: isHdr ? win.muted : win.accent
                          font.family: win.monoFont
                          font.pixelSize: Style.font.caption
                          font.weight: Font.DemiBold
                        }
                        Text {
                          anchors.verticalCenter: parent.verticalCenter
                          visible: text.length > 0
                          width: Math.min(implicitWidth, Style.space(84))
                          elide: Text.ElideRight
                          textFormat: Text.PlainText
                          text: String(modelData.preview === undefined ? "" : modelData.preview).replace(/\s+/g, " ")
                          color: win.dim
                          font.family: win.uiFont
                          font.pixelSize: Style.font.caption
                        }
                      }
                      MouseArea {
                        id: chipArea
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: win.insertSampleField(String(modelData.path || ""))
                      }
                    }
                  }
                  Text {
                    visible: chipFlow.allFields.length > chipFlow.cap
                    height: Style.space(26); verticalAlignment: Text.AlignVCenter
                    textFormat: Text.PlainText
                    text: "+" + (chipFlow.allFields.length - chipFlow.cap) + " more · type the path as {{body.…}}"
                    color: win.dim; font.family: win.uiFont; font.pixelSize: Style.font.caption
                  }
                }

                // Insert target + headers toggle
                Item {
                  visible: !!(win.hookSample && win.hookSample.fields && win.hookSample.fields.length > 0)
                  width: parent.width; height: Style.space(24)
                  Row {
                    anchors.left: parent.left
                    anchors.right: hdrToggle.visible ? hdrToggle.left : parent.right
                    anchors.rightMargin: Style.space(12)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(6)
                    Text {
                      id: insertIntoTxt
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: "Chips insert into"
                      color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption
                    }
                    Rectangle {
                      id: targetPill
                      anchors.verticalCenter: parent.verticalCenter
                      height: Style.space(20)
                      width: activeTargetTxt.implicitWidth + Style.space(14)
                      radius: Style.space(4)
                      color: win.activeNavBg
                      border.width: 1; border.color: win.activeNavBorder
                      Text {
                        id: activeTargetTxt
                        anchors.centerIn: parent
                        textFormat: Text.PlainText
                        text: String(win.hookFieldLabels[win.hookMapTarget] || "Summary")
                        color: win.accent; font.family: win.uiFont; font.pixelSize: Style.font.caption; font.weight: Font.DemiBold
                      }
                    }
                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Math.max(0, parent.width - insertIntoTxt.width - targetPill.width - Style.space(12))
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      text: win.hookMapTarget === "filterPath" ? "· replaces path" : "· at cursor"
                      color: win.dim; font.family: win.uiFont; font.pixelSize: Style.font.caption
                    }
                  }
                  ActionBtn {
                    id: hdrToggle
                    visible: win.hookSampleHeaderFields.length > 0
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    height: Style.space(24)
                    label: win.showSampleHeaders ? "Hide headers" : ("Show headers (" + win.hookSampleHeaderFields.length + ")")
                    onClicked: win.showSampleHeaders = !win.showSampleHeaders
                  }
                }

                // ---- Notification mapping
                SectionTitle { width: parent.width; text: "Notification fields" }

                // Live preview, rendered from the captured sample with the
                // same Policy.renderTemplate/evaluateFilters the handler uses.
                Rectangle {
                  id: hookPreview
                  readonly property string urg: win.hookDraft ? String(win.hookDraft.mapping.urgency || "normal") : "normal"
                  visible: !!(win.hookDraft && win.hookSample && win.hookSample.fields && win.hookSample.fields.length > 0)
                  width: parent.width
                  height: hookPrevCol.implicitHeight + Style.space(22)
                  radius: Style.space(6)
                  color: win.stageBg
                  border.width: 1; border.color: win.edge
                  clip: true
                  Rectangle {
                    x: 0; y: 0; width: Style.space(3); height: parent.height
                    color: hookPreview.urg === "critical" ? win.danger : hookPreview.urg === "low" ? win.dim : win.accent
                  }
                  Column {
                    id: hookPrevCol
                    x: Style.space(15); y: Style.space(11)
                    width: parent.width - Style.space(28)
                    spacing: Style.space(3)
                    Item {
                      width: parent.width; height: Math.max(prevAppTxt.implicitHeight, verdictTxt.implicitHeight)
                      Text {
                        id: prevAppTxt
                        anchors.left: parent.left
                        anchors.right: verdictTxt.left; anchors.rightMargin: Style.space(10)
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: "PREVIEW  ·  " + (win.hookDraft ? (Policy.renderTemplate(win.hookDraft.mapping.app, win.hookSampleCtx) || win.hookDraft.name || "Webhook") : "Webhook").toUpperCase()
                          + (hookPreview.urg !== "normal" ? ("  ·  " + hookPreview.urg.toUpperCase()) : "")
                        color: win.muted; font.family: win.uiFont; font.pixelSize: Style.font.caption; font.weight: Font.DemiBold; font.letterSpacing: 0.8
                      }
                      Text {
                        id: verdictTxt
                        anchors.right: parent.right
                        visible: win.hookFilterVerdict.length > 0
                        textFormat: Text.PlainText
                        text: win.hookFilterVerdict === "pass" ? "Sample passes filter" : "Sample would be filtered out"
                        color: win.hookFilterVerdict === "pass" ? win.okTone : win.warnTone
                        font.family: win.uiFont; font.pixelSize: Style.font.caption
                      }
                    }
                    Text {
                      width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
                      text: win.hookDraft ? (Policy.renderTemplate(win.hookDraft.mapping.summary, win.hookSampleCtx) || win.hookDraft.name || "Webhook") : ""
                      color: win.ink; font.family: win.uiFont; font.pixelSize: Style.font.body; font.weight: Font.DemiBold
                    }
                    Text {
                      width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; textFormat: Text.PlainText
                      readonly property string rendered: win.hookDraft ? Policy.renderTemplate(win.hookDraft.mapping.body, win.hookSampleCtx) : ""
                      text: rendered || "No body mapped"
                      color: rendered ? win.muted : win.dim
                      font.family: win.uiFont; font.pixelSize: Style.font.bodySmall
                    }
                    Text {
                      visible: win.hookDraft !== null && String(win.hookDraft.mapping.url || "").trim().length > 0
                      width: parent.width; elide: Text.ElideMiddle; textFormat: Text.PlainText
                      topPadding: Style.space(2)
                      text: win.hookPreviewUrlOk ? ("Opens " + win.hookPreviewUrlRaw)
                        : (win.hookPreviewUrlRaw ? ("Click URL ignored, not http(s): " + win.hookPreviewUrlRaw) : "Click URL renders empty for this sample")
                      color: win.hookPreviewUrlOk ? win.accent : win.warnTone
                      font.family: win.monoFont; font.pixelSize: Style.font.caption
                    }
                  }
                }

                Grid {
                  id: mapGrid
                  width: parent.width
                  columns: 2
                  columnSpacing: Style.space(14)
                  rowSpacing: Style.space(10)
                  readonly property real colW: Math.floor((width - columnSpacing) / 2)

                  HookMapField { width: mapGrid.colW; key: "summary"; label: "Summary"; placeholder: "{{body.title}}" }
                  HookMapField { width: mapGrid.colW; key: "body"; label: "Body"; placeholder: "{{body.message}}" }
                  HookMapField { width: mapGrid.colW; key: "app"; label: "App name · optional"; placeholder: "Defaults to the webhook name" }
                  HookMapField { width: mapGrid.colW; key: "url"; label: "Opens when clicked · http(s) link"; placeholder: "{{body.html_url}}" }
                  HookMapField { width: mapGrid.colW; key: "groupKey"; label: "Stack by · optional"; placeholder: "{{body.repository.name}}" }
                  HookMapField { width: mapGrid.colW; key: "icon"; label: "Icon name · optional"; placeholder: "dialog-information" }
                  Column {
                    width: mapGrid.colW; spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: "Urgency" }
                    SegControl {
                      options: ["low", "normal", "critical"]
                      current: win.hookDraft ? String(win.hookDraft.mapping.urgency || "normal") : "normal"
                      onPicked: function(v) { win.setHookMapping("urgency", v) }
                    }
                  }
                  Column {
                    width: mapGrid.colW; spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: "Workspace · 0 = current" }
                    StepperBox {
                      value: win.hookDraft ? Number(win.hookDraft.mapping.workspace || 0) : 0
                      minVal: 0; maxVal: 6; step: 1; suffix: ""
                      onChanged: function(v) { win.setHookMapping("workspace", v) }
                    }
                  }
                }

                Rule {}
                StepHeader { step: "3"; title: "Optional: authentication & filters"; hint: "Require a secret, or deliver only the requests that match." }
                // ---- Authentication
                Item {
                  width: parent.width; height: Math.max(authTitleCol.implicitHeight, authSeg.height)
                  Column {
                    id: authTitleCol
                    anchors.left: parent.left; anchors.right: authSeg.left; anchors.rightMargin: Style.space(12)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(2)
                    SectionTitle { width: parent.width; text: "Authentication" }
                    FieldLabel {
                      width: parent.width; wrapMode: Text.WordWrap
                      text: !win.hookDraft || win.hookDraft.authMode === "none" ? "Optional. Anyone with the URL can post." : win.hookDraft.authMode === "hmac" ? "Body signed with a shared secret" : "Static key sent in a header"
                    }
                  }
                  SegControl {
                    id: authSeg
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    options: ["None", "Header key", "HMAC-SHA256"]
                    current: !win.hookDraft ? "None" : (win.hookDraft.authMode === "header" ? "Header key" : win.hookDraft.authMode === "hmac" ? "HMAC-SHA256" : "None")
                    onPicked: function(v) { win.setHookField("authMode", v === "Header key" ? "header" : (v === "HMAC-SHA256" ? "hmac" : "none")) }
                  }
                }

                Row {
                  id: authFields
                  readonly property bool isHmac: !!(win.hookDraft && win.hookDraft.authMode === "hmac")
                  visible: !!(win.hookDraft && win.hookDraft.authMode !== "none")
                  width: parent.width; spacing: Style.space(10)
                  Column {
                    width: Math.round(parent.width * 0.34); spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: authFields.isHmac ? "Signature header" : "Header name" }
                    BoundInput {
                      width: parent.width
                      boundText: !win.hookDraft ? "" : (authFields.isHmac ? win.hookDraft.hmacHeader : win.hookDraft.authHeader)
                      onEdited: function(v) { win.setHookField(authFields.isHmac ? "hmacHeader" : "authHeader", v) }
                      onCommitted: function(v) { win.setHookField(authFields.isHmac ? "hmacHeader" : "authHeader", v) }
                    }
                  }
                  Column {
                    visible: authFields.isHmac
                    width: Math.round(parent.width * 0.18); spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: "Prefix" }
                    BoundInput {
                      width: parent.width
                      boundText: win.hookDraft ? String(win.hookDraft.hmacPrefix || "sha256=") : ""
                      onEdited: function(v) { win.setHookField("hmacPrefix", v) }
                      onCommitted: function(v) { win.setHookField("hmacPrefix", v) }
                    }
                  }
                  Column {
                    width: parent.width - Math.round(parent.width * 0.34) - Style.space(10)
                      - (authFields.isHmac ? Math.round(parent.width * 0.18) + Style.space(10) : 0)
                    spacing: Style.space(4)
                    FieldLabel {
                      width: parent.width
                      text: win.hookHasSecret ? "Secret · saved, mode 0600" : "Secret · required"
                      color: (!win.hookHasSecret && win.hookSecretInput.length === 0) ? win.warnTone : win.muted
                    }
                    Row {
                      width: parent.width; spacing: Style.space(6)
                      BoundInput {
                        width: parent.width - (clearSecretBtn.visible ? clearSecretBtn.width + Style.space(6) : 0)
                        boundText: win.hookSecretInput
                        echoMode: TextInput.Password
                        placeholder: win.hookHasSecret ? "Leave blank to keep" : "Paste or type a secret"
                        onEdited: function(v) { win.hookSecretInput = v }
                        onCommitted: function(v) { win.hookSecretInput = v }
                      }
                      ActionBtn {
                        id: clearSecretBtn
                        visible: win.hookHasSecret
                        label: win.hookArmed === "clearSecret" ? "Confirm clear" : "Clear"
                        dangerTone: true
                        onClicked: {
                          if (win.hookArmed !== "clearSecret") { win.armHook("clearSecret"); return }
                          win.hookArmed = ""
                          if (win.service && win.hookDraft) {
                            win.service.setWebhookSecret(win.hookDraft.id, "")
                            win.hookHasSecret = false
                            win.hookSecretInput = ""
                          }
                        }
                      }
                    }
                  }
                }

                // ---- Delivery filter
                Column {
                  width: parent.width; spacing: Style.space(2)
                  SectionTitle { width: parent.width; text: "Only deliver when" }
                  FieldLabel { width: parent.width; text: "Optional. Leave the path empty to deliver every request." }
                }
                Flow {
                  id: filterRow
                  // The operator keeps its natural width; path and value share the
                  // rest. Narrow: path takes a full row, operator + value below.
                  readonly property real flexW: width - opSeg.width - spacing * 2
                  readonly property real pathW: hookEdCol.narrow ? width : Math.round(flexW * 0.55)
                  readonly property real valueW: hookEdCol.narrow ? width - opSeg.width - spacing : flexW - pathW
                  width: parent.width; spacing: Style.space(10)
                  Column {
                    width: filterRow.pathW; spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: "Field path"; active: win.hookMapTarget === "filterPath" }
                    BoundInput {
                      width: parent.width; placeholder: "body.action"
                      highlighted: win.hookMapTarget === "filterPath"
                      boundText: win.hookDraft ? String(win.hookDraft.filterPath || "") : ""
                      onFocused: function(ref) { win.hookMapTarget = "filterPath"; win.activeHookInput = ref }
                      onEdited: function(v) { win.setHookField("filterPath", v) }
                      onCommitted: function(v) { win.setHookField("filterPath", v) }
                    }
                  }
                  Column {
                    width: opSeg.width; spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: "Condition" }
                    SegControl {
                      id: opSeg
                      options: ["eq", "neq", "contains"]
                      current: win.hookDraft ? String(win.hookDraft.filterOp || "eq") : "eq"
                      onPicked: function(v) { win.setHookField("filterOp", v) }
                    }
                  }
                  Column {
                    width: filterRow.valueW; spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: "Value" }
                    BoundInput {
                      width: parent.width; placeholder: "opened"
                      boundText: win.hookDraft ? String(win.hookDraft.filterValue || "") : ""
                      onEdited: function(v) { win.setHookField("filterValue", v) }
                      onCommitted: function(v) { win.setHookField("filterValue", v) }
                    }
                  }
                }

                Rule {}
                // ---- Footer: destructive action kept apart from Save
                Item {
                  width: parent.width; height: Style.space(28)
                  ActionBtn {
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    label: win.hookArmed === "delete" ? "Click again to delete" : "Delete webhook"
                    dangerTone: true
                    onClicked: {
                      if (win.hookArmed !== "delete") { win.armHook("delete"); return }
                      var hid = win.hookDraft ? win.hookDraft.id : ""
                      win.closeHookEditor()
                      if (win.service && hid) win.service.deleteWebhook(hid)
                      win.testAlertNotice = "Webhook deleted"
                      noticeTimer.restart()
                    }
                  }
                  Row {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(8)
                    ActionBtn {
                      label: "Cancel"
                      onClicked: win.closeHookEditor()
                    }
                    ActionBtn {
                      label: "Save webhook"; primary: true
                      onClicked: {
                        win.releaseHookFocus()
                        var d = win.hookDraft
                        if (win.service && d) {
                          var f = []
                          if (String(d.filterPath || "").trim().length > 0) {
                            f.push({ path: String(d.filterPath).trim(), op: d.filterOp || "eq", value: String(d.filterValue || "") })
                          }
                          win.service.upsertWebhook({
                            id: d.id,
                            name: String(d.name || "Webhook").trim() || "Webhook",
                            enabled: d.enabled,
                            authMode: d.authMode,
                            authHeader: d.authHeader,
                            hmacHeader: d.hmacHeader,
                            hmacPrefix: d.hmacPrefix,
                            mapping: d.mapping,
                            filters: f
                          })
                          var addedSecret = win.hookSecretInput.length > 0
                          if (addedSecret) win.service.setWebhookSecret(d.id, win.hookSecretInput)
                          win.testAlertNotice = (d.authMode !== "none" && !addedSecret && !win.hookHasSecret)
                            ? "Saved · set a secret, or requests get 401"
                            : "Webhook saved"
                          noticeTimer.restart()
                        }
                        win.closeHookEditor()
                      }
                    }
                  }
                }
              }
            }
          }

          // ========================================================== PANE 2C: ACTIONS
          Column {
            readonly property string paneId: "actions"
            visible: win.activePane === "actions"
            width: parent.width

            // Pending AI approvals first: they expire, so they never hide below the fold.
            Column {
              visible: win.actionApprovals.length > 0
              width: parent.width
              spacing: Style.space(8)
              bottomPadding: Style.space(10)
              Repeater {
                model: win.actionApprovals
                delegate: Rectangle {
                  id: apCard
                  required property var modelData
                  readonly property int secondsLeft: Math.max(0, Math.ceil((Number(modelData.expiresAt || 0) - win.actNow) / 1000))
                  width: parent.width
                  height: apCol.implicitHeight + Style.space(28)
                  radius: win.cardRadius
                  color: Qt.tint(win.cardBg, Util.alpha(win.accent, 0.07))
                  border.width: 1
                  border.color: win.activeNavBorder
                  Column {
                    id: apCol
                    x: Style.space(16); y: Style.space(14)
                    width: parent.width - Style.space(32)
                    spacing: Style.space(8)
                    Item {
                      width: parent.width
                      height: apTitle.implicitHeight
                      Text {
                        id: apTitle
                        anchors.left: parent.left
                        anchors.right: apTime.left
                        anchors.rightMargin: Style.space(12)
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: "\u{f0674}  " + strings.t("actions.approval.title").arg(String(apCard.modelData.rule ? apCard.modelData.rule.name : ""))
                        color: win.accent
                        font.family: win.iconFont
                        font.pixelSize: Style.font.body
                        font.weight: Font.DemiBold
                      }
                      Text {
                        id: apTime
                        anchors.right: parent.right
                        textFormat: Text.PlainText
                        text: strings.t("actions.approval.expires").arg(Commons.I18n.formatNumber(apCard.secondsLeft))
                        color: apCard.secondsLeft <= 10 ? win.warnTone : win.dim
                        font.family: win.monoFont
                        font.pixelSize: Style.font.caption
                        font.features: ({ "tnum": 1 })
                      }
                    }
                    Text {
                      width: parent.width
                      elide: Text.ElideRight
                      textFormat: Text.PlainText
                      text: String(apCard.modelData.notification ? (apCard.modelData.notification.app + " · " + apCard.modelData.notification.summary) : "")
                      color: win.muted
                      font.family: win.uiFont
                      font.pixelSize: Style.font.caption
                    }
                    Rectangle {
                      width: parent.width
                      height: apPrompt.implicitHeight + Style.space(16)
                      radius: Style.space(5)
                      color: win.stageBg
                      border.width: 1
                      border.color: win.edge
                      Text {
                        id: apPrompt
                        x: Style.space(10); y: Style.space(8)
                        width: parent.width - Style.space(20)
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 8
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: String(apCard.modelData.prompt || "")
                        color: win.ink
                        font.family: win.monoFont
                        font.pixelSize: Style.font.caption
                      }
                    }
                    Row {
                      spacing: Style.space(8)
                      ActionBtn {
                        label: strings.t("actions.approval.approve")
                        glyph: "\u{f012c}"
                        primary: true
                        onClicked: {
                          var err = win.service ? win.service.approveAction(apCard.modelData.approvalId) : ""
                          win.testAlertNotice = err ? err : strings.t("actions.notice.approved")
                          noticeTimer.restart()
                        }
                      }
                      ActionBtn {
                        label: strings.t("actions.approval.deny")
                        onClicked: if (win.service) win.service.denyAction(apCard.modelData.approvalId)
                      }
                    }
                  }
                }
              }
            }

            NoticeBox {
              visible: !!(win.service && String(win.service.actionError || "").length > 0)
              text: win.service ? String(win.service.actionError || "") : ""
              buttonLabel: strings.t("actions.dismiss")
              onButtonClicked: if (win.service) win.service.actionError = ""
            }
            Item { visible: !!(win.service && String(win.service.actionError || "").length > 0); width: 1; height: Style.space(8) }
            NoticeBox {
              readonly property int skipped: win.service ? Number(win.service.actionSkippedCount || 0) : 0
              visible: skipped > 0
              tone: win.warnTone
              text: strings.tn("actions.skipped", skipped).arg(Commons.I18n.formatNumber(skipped))
              buttonLabel: strings.t("actions.clear")
              onButtonClicked: if (win.service) win.service.actionSkippedCount = 0
            }

            Section {
              first: win.actionApprovals.length === 0 && !(win.service && (String(win.service.actionError || "").length > 0 || Number(win.service.actionSkippedCount || 0) > 0))
              title: strings.t("actions.rules.title")
              count: win.actionRules.length > 0 ? Commons.I18n.formatNumber(win.actionRules.length) : ""
              keywords: "rules new template"
              cardVisible: win.actionRules.length > 0 || !win.actDraft
              headerActions: ActionBtn {
                label: strings.t("actions.rules.new")
                glyph: "\u{f0415}"
                textAccent: true
                interactive: !(win.actDraft && win.actDraft.isNew)
                onClicked: win.newActionRule()
              }

              // Empty state: what a rule does, and two starters that open a filled-in draft.
              Column {
                visible: win.actionRules.length === 0 && !win.actDraft
                width: parent.width
                spacing: Style.space(12)
                topPadding: Style.space(16)
                bottomPadding: Style.space(16)
                Text {
                  width: parent.width
                  wrapMode: Text.WordWrap
                  textFormat: Text.PlainText
                  text: strings.t("actions.rules.empty")
                  color: win.muted
                  font.family: win.uiFont
                  font.pixelSize: Style.font.bodySmall
                }
                FieldLabel { width: parent.width; text: strings.t("actions.templates.title") }
                Flow {
                  width: parent.width
                  spacing: Style.space(8)
                  ActionBtn {
                    label: strings.t("actions.templates.aiFailed")
                    glyph: "\u{f0674}"
                    accentTone: true
                    onClicked: win.startActionTemplate("ai-failed")
                  }
                  ActionBtn {
                    label: strings.t("actions.templates.script")
                    glyph: "\u{f0bc3}"
                    onClicked: win.startActionTemplate("script")
                  }
                }
              }

              Repeater {
                model: win.actionRules
                delegate: ListRow {
                  id: ruleRow
                  required property var modelData
                  readonly property string type: modelData.action ? String(modelData.action.type || "") : ""
                  glyph: win.actTypeGlyph(type)
                  leadColor: win.accent
                  dimmed: modelData.enabled === false
                  editing: !!(win.actDraft && win.actDraft.id === String(modelData.id))
                  title: String(modelData.name || "") + (modelData.autoRun ? "  ·  AUTO" : "  ·  MANUAL")
                  subtitle: "When " + win.actWhenText(modelData) + "  →  " + win.actTypeLabel(type)
                  searchExtra: win.describeActionRule(modelData)
                  Row {
                    spacing: Style.space(8)
                    ActionBtn {
                      anchors.verticalCenter: parent.verticalCenter
                      label: ruleRow.editing ? strings.t("actions.done") : strings.t("actions.edit")
                      ghost: !ruleRow.editing
                      primary: ruleRow.editing
                      onClicked: if (ruleRow.editing) win.closeActionEditor(); else win.editActionRule(ruleRow.modelData)
                    }
                    RectSwitch {
                      anchors.verticalCenter: parent.verticalCenter
                      checked: ruleRow.modelData.enabled !== false
                      accessibleLabel: String(ruleRow.modelData.name || "")
                      onToggled: function(v) {
                        if (!win.service) return
                        var r = JSON.parse(JSON.stringify(ruleRow.modelData))
                        r.enabled = v
                        win.service.upsertActionRule(r)
                        if (ruleRow.editing) win.setAct("enabled", v)
                      }
                    }
                  }
                }
              }
            }

            Item { visible: win.actDraft !== null; width: 1; height: Style.space(12) }
            // Inline rule editor: name, then When, Do, Limits & test, then Save.
            Card {
              id: actionEditorCard
              visible: win.actDraft !== null
              emphasized: true
              Column {
                id: actEdCol
                readonly property bool narrow: width < Style.space(560)
                readonly property var d: win.actDraft || win.actionDraftFrom({ id: "x", match: {}, action: {} }, true)
                width: parent.width
                spacing: Style.space(14)

                // ---- Identity
                Item {
                  width: parent.width
                  height: Math.max(actNameCol.implicitHeight, actEnabledCol.implicitHeight)
                  Column {
                    id: actNameCol
                    anchors.left: parent.left
                    anchors.right: actEnabledCol.left
                    anchors.rightMargin: Style.space(16)
                    spacing: Style.space(4)
                    FieldLabel { width: parent.width; text: strings.t("actions.field.name") }
                    BoundInput {
                      width: parent.width
                      placeholder: strings.t("actions.field.namePlaceholder")
                      boundText: actEdCol.d.name
                      onEdited: function(v) { win.setAct("name", v) }
                      onCommitted: function(v) { win.setAct("name", v) }
                    }
                  }
                  Column {
                    id: actEnabledCol
                    anchors.right: parent.right
                    spacing: Style.space(8)
                    FieldLabel { text: strings.t("actions.field.enabled") }
                    RectSwitch {
                      checked: actEdCol.d.enabled
                      Accessible.role: Accessible.CheckBox
                      Accessible.name: strings.t("actions.field.enabled")
                      onToggled: function(v) { win.setAct("enabled", v) }
                    }
                  }
                }

                Rule {}
                StepHeader { step: "1"; title: strings.t("actions.step.when"); hint: strings.t("actions.step.whenHint") }
                Column {
                  width: parent.width
                  spacing: Style.space(6)
                  FieldLabel { text: strings.t("actions.field.source") }
                  SegControl {
                    options: ["any", "desktop", "app", "webhook"]
                    labels: [strings.t("actions.source.any"), strings.t("actions.source.desktop"), strings.t("actions.source.app"), strings.t("actions.source.webhook")]
                    current: actEdCol.d.source
                    onPicked: function(v) { win.setAct("source", v) }
                  }
                  Row {
                    visible: actEdCol.d.source === "app"
                    width: parent.width
                    spacing: Style.space(8)
                    ActionBtn {
                      id: chooseSender
                      label: strings.t("actions.source.pickSender")
                      interactive: win.actionSenders.length > 0 && !sourcePicker.running
                      onClicked: win.pickActionSource()
                    }
                    BoundInput {
                      width: parent.width - chooseSender.width - parent.spacing
                      placeholder: strings.t("actions.source.senderId")
                      boundText: actEdCol.d.appKey
                      onEdited: function(v) { win.setAct("appKey", v.trim() ? Policy.normalizeAppKey(v, "") : "") }
                    }
                  }
                  Row {
                    visible: actEdCol.d.source === "webhook"
                    width: parent.width
                    spacing: Style.space(8)
                    ActionBtn {
                      id: chooseWebhook
                      label: strings.t("actions.source.pickWebhook")
                      interactive: !sourcePicker.running
                      onClicked: win.pickActionSource()
                    }
                    FieldLabel {
                      anchors.verticalCenter: parent.verticalCenter
                      width: parent.width - chooseWebhook.width - parent.spacing
                      elide: Text.ElideRight
                      text: {
                        var hook = win.webhookItems.find(function(h) { return h.id === actEdCol.d.webhookId })
                        return hook ? hook.name : actEdCol.d.webhookId || strings.t("actions.source.anyWebhook")
                      }
                    }
                  }
                }
                Flow {
                  width: parent.width
                  spacing: Style.space(14)
                  Column {
                    spacing: Style.space(4)
                    FieldLabel { text: strings.t("actions.field.urgency") }
                    SegControl {
                      options: ["any", "low", "normal", "critical"]
                      labels: [strings.t("actions.urgency.any"), strings.t("actions.urgency.low"), strings.t("actions.urgency.normal"), strings.t("actions.urgency.critical")]
                      current: actEdCol.d.urgency
                      onPicked: function(v) { win.setAct("urgency", v) }
                    }
                  }
                  Column {
                    spacing: Style.space(4)
                    FieldLabel { text: strings.t("actions.field.text") }
                    SegControl {
                      options: ["none", "contains", "regex"]
                      labels: [strings.t("actions.text.none"), strings.t("actions.text.contains"), strings.t("actions.text.regex")]
                      current: actEdCol.d.textMode
                      onPicked: function(v) { win.setAct("textMode", v) }
                    }
                  }
                  Column {
                    visible: actEdCol.d.textMode !== "none"
                    spacing: Style.space(4)
                    FieldLabel { text: strings.t("actions.field.textIn") }
                    SegControl {
                      options: ["summary", "body", "text"]
                      labels: [strings.t("actions.text.summary"), strings.t("actions.text.body"), strings.t("actions.text.either")]
                      current: actEdCol.d.textField
                      onPicked: function(v) { win.setAct("textField", v) }
                    }
                  }
                }
                BoundInput {
                  visible: actEdCol.d.textMode !== "none"
                  width: parent.width
                  placeholder: actEdCol.d.textMode === "regex" ? "^build (failed|broken)" : strings.t("actions.text.placeholder")
                  boundText: actEdCol.d.textValue
                  onEdited: function(v) { win.setAct("textValue", v) }
                  onCommitted: function(v) { win.setAct("textValue", v) }
                }

                // Payload filters: webhooks only, checked by the listener when the request arrives.
                Column {
                  visible: actEdCol.d.source === "webhook"
                  width: parent.width
                  spacing: Style.space(8)
                  Column {
                    width: parent.width
                    spacing: Style.space(2)
                    FieldLabel { width: parent.width; text: strings.t("actions.filters.title"); color: win.ink }
                    FieldLabel { width: parent.width; wrapMode: Text.WordWrap; text: strings.t("actions.filters.hint") }
                  }
                  Repeater {
                    model: actEdCol.d.filters.length
                    delegate: Flow {
                      id: filterLine
                      required property int index
                      readonly property var f: actEdCol.d.filters[index] || ({ path: "", op: "eq", value: "" })
                      readonly property real flexW: width - flOp.width - flRemove.width - spacing * 3
                      width: parent.width
                      spacing: Style.space(8)
                      BoundInput {
                        width: actEdCol.narrow ? filterLine.width
                          : filterLine.f.op === "exists" ? filterLine.flexW + filterLine.spacing : Math.round(filterLine.flexW * 0.5)
                        placeholder: "body.action"
                        boundText: filterLine.f.path
                        onEdited: function(v) { win.setActFilter(filterLine.index, "path", v) }
                        onCommitted: function(v) { win.setActFilter(filterLine.index, "path", v) }
                      }
                      SegControl {
                        id: flOp
                        options: ["exists", "eq", "neq", "contains"]
                        labels: [strings.t("actions.filters.exists"), "=", "≠", strings.t("actions.text.contains")]
                        current: filterLine.f.op
                        onPicked: function(v) { win.setActFilter(filterLine.index, "op", v) }
                      }
                      BoundInput {
                        visible: filterLine.f.op !== "exists"
                        width: actEdCol.narrow ? filterLine.width - flOp.width - flRemove.width - filterLine.spacing * 2 : filterLine.flexW - Math.round(filterLine.flexW * 0.5)
                        placeholder: "opened"
                        boundText: filterLine.f.value
                        onEdited: function(v) { win.setActFilter(filterLine.index, "value", v) }
                        onCommitted: function(v) { win.setActFilter(filterLine.index, "value", v) }
                      }
                      ActionBtn {
                        id: flRemove
                        glyph: "\u{f0156}"
                        Accessible.name: strings.t("actions.filters.remove")
                        onClicked: win.removeActFilter(filterLine.index)
                      }
                    }
                  }
                  ActionBtn {
                    visible: actEdCol.d.filters.length < 6
                    label: strings.t("actions.filters.add")
                    glyph: "\u{f0415}"
                    onClicked: win.addActFilter()
                  }
                }

                Rule {}
                StepHeader { step: "2"; title: strings.t("actions.step.do"); hint: strings.t("actions.step.doHint") }
                Column {
                  spacing: Style.space(4)
                  FieldLabel { text: strings.t("actions.field.trigger") }
                  SegControl {
                    options: ["manual", "auto"]
                    labels: [strings.t("actions.trigger.manual"), strings.t("actions.trigger.autoLong")]
                    current: actEdCol.d.autoRun ? "auto" : "manual"
                    onPicked: function(v) { win.setAct("autoRun", v === "auto") }
                  }
                }
                FieldLabel {
                  width: parent.width
                  wrapMode: Text.WordWrap
                  text: actEdCol.d.autoRun ? strings.t("actions.trigger.autoHint") : strings.t("actions.trigger.manualHint")
                }
                FieldLabel { text: strings.t("actions.field.action") }
                SegControl {
                  options: ["default-ai", "script", "webhook-forward", "clipboard"]
                  labels: [strings.t("actions.typeShort.ai"), strings.t("actions.typeShort.script"), strings.t("actions.typeShort.forward"), strings.t("actions.typeShort.clipboard")]
                  current: actEdCol.d.type
                  onPicked: function(v) { win.setAct("type", v) }
                }

                // Send to default AI
                Column {
                  visible: actEdCol.d.type === "default-ai"
                  width: parent.width
                  spacing: Style.space(10)
                  TemplateField {
                    width: parent.width
                    label: strings.t("actions.ai.instruction")
                    // The AI prompt quotes only these fields (ActionsEngine.aiPrompt).
                    tokens: ["summary", "body", "app", "source"]
                    placeholder: strings.t("actions.default.aiTemplate")
                    boundText: actEdCol.d.aiTemplate
                    onEdited: function(v) { win.setAct("aiTemplate", v) }
                  }
                  Column {
                    width: parent.width
                    spacing: Style.space(6)
                    FieldLabel { text: strings.t("actions.ai.skill") }
                    BoundInput {
                      width: Math.min(parent.width, Style.space(280))
                      placeholder: strings.t("actions.ai.skillPlaceholder")
                      boundText: actEdCol.d.skill
                      onEdited: function(v) { win.setAct("skill", v.replace(/^\$/, "")) }
                      onCommitted: function(v) { win.setAct("skill", v.replace(/^\$/, "")) }
                    }
                    Flow {
                      visible: actEdCol.d.skill.length > 0 && win.actSkillMatches.length > 0
                      width: parent.width
                      spacing: Style.space(6)
                      Repeater {
                        model: win.actSkillMatches
                        delegate: PickChip {
                          required property var modelData
                          label: "$" + modelData
                          onPicked: win.setAct("skill", String(modelData))
                        }
                      }
                    }
                  }
                  FieldLabel { width: parent.width; wrapMode: Text.WordWrap; text: strings.t(actEdCol.d.autoRun ? "actions.ai.autoHint" : "actions.ai.approvalHint") }
                }

                // Custom script
                Column {
                  visible: actEdCol.d.type === "script"
                  width: parent.width
                  spacing: Style.space(10)
                  Column {
                    width: parent.width
                    spacing: Style.space(6)
                    FieldLabel { text: strings.t("actions.script.pick") }
                    Flow {
                      width: parent.width
                      spacing: Style.space(6)
                      Repeater {
                        model: win.actionScripts
                        delegate: PickChip {
                          required property var modelData
                          label: String(modelData.name)
                          hint: modelData.root === "plugin" ? strings.t("actions.script.bundled") : ""
                          selected: actEdCol.d.scriptName === String(modelData.name) && actEdCol.d.scriptRoot === String(modelData.root)
                          onPicked: { win.setAct("scriptRoot", String(modelData.root)); win.setAct("scriptName", String(modelData.name)) }
                        }
                      }
                      FieldLabel {
                        visible: win.actionScripts.length === 0
                        height: Style.space(26); verticalAlignment: Text.AlignVCenter
                        text: strings.t("actions.script.none")
                      }
                    }
                  }
                  Flow {
                    width: parent.width
                    spacing: Style.space(8)
                    ActionBtn {
                      visible: !win.hasUserScript("word-count")
                      label: strings.t("actions.script.install").arg("word-count")
                      glyph: "\u{f0415}"
                      onClicked: if (win.service) win.service.installExampleActionScript("word-count")
                    }
                    ActionBtn {
                      visible: !win.hasUserScript("report-summary")
                      label: strings.t("actions.script.install").arg("report-summary")
                      glyph: "\u{f0415}"
                      onClicked: if (win.service) win.service.installExampleActionScript("report-summary")
                    }
                    Row {
                      spacing: Style.space(6)
                      BoundInput {
                        id: newScriptInput
                        width: Style.space(160)
                        placeholder: "my-script"
                        boundText: win.actNewScript
                        onEdited: function(v) { win.actNewScript = v }
                        onCommitted: function(v) { win.actNewScript = v }
                      }
                      ActionBtn {
                        readonly property bool valid: /^[a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,79}$/.test(win.actNewScript) && !win.hasUserScript(win.actNewScript)
                        label: strings.t("actions.script.new")
                        glyph: "\u{f0415}"
                        interactive: valid
                        onClicked: {
                          if (!win.service) return
                          var n = win.actNewScript
                          win.service.createCustomActionScript(n)
                          win.setAct("scriptRoot", "user")
                          win.setAct("scriptName", n)
                          win.actNewScript = ""
                        }
                      }
                    }
                  }
                  FieldLabel { width: parent.width; wrapMode: Text.WordWrap; text: strings.t("actions.script.contract") }
                  Item {
                    width: parent.width
                    height: Math.max(scriptDirTxt.implicitHeight, openDirBtn.height)
                    Text {
                      id: scriptDirTxt
                      anchors.left: parent.left
                      anchors.right: openDirBtn.left
                      anchors.rightMargin: Style.space(10)
                      anchors.verticalCenter: parent.verticalCenter
                      elide: Text.ElideMiddle
                      textFormat: Text.PlainText
                      text: win.actScriptsDir
                      color: win.dim
                      font.family: "monospace"
                      font.pixelSize: Style.font.caption
                    }
                    ActionBtn {
                      id: openDirBtn
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      visible: win.actionScripts.some(function(s) { return s.root === "user" })
                      label: strings.t("actions.script.openFolder")
                      glyph: "\u{f0dcf}"
                      onClicked: Quickshell.execDetached(["xdg-open", win.actScriptsDir])
                    }
                  }
                }

                // Webhook forward
                Column {
                  visible: actEdCol.d.type === "webhook-forward"
                  width: parent.width
                  spacing: Style.space(10)
                  Column {
                    width: parent.width
                    spacing: Style.space(4)
                    FieldLabel { text: strings.t("actions.forward.url") }
                    BoundInput {
                      width: parent.width
                      placeholder: "https://example.com/hooks/notify"
                      textColor: win.accent
                      boundText: actEdCol.d.url
                      onEdited: function(v) { win.setAct("url", v) }
                      onCommitted: function(v) { win.setAct("url", v) }
                    }
                  }
                  Grid {
                    id: fwdAuthGrid
                    width: parent.width
                    columns: actEdCol.narrow ? 1 : 2
                    columnSpacing: Style.space(12)
                    rowSpacing: Style.space(10)
                    readonly property real colW: actEdCol.narrow ? width : Math.floor((width - columnSpacing) / 2)
                    Column {
                      width: fwdAuthGrid.colW
                      spacing: Style.space(4)
                      FieldLabel { width: parent.width; text: strings.t("actions.forward.header") }
                      BoundInput {
                        width: parent.width
                        placeholder: "Authorization"
                        boundText: actEdCol.d.header
                        onEdited: function(v) { win.setAct("header", v) }
                        onCommitted: function(v) { win.setAct("header", v) }
                      }
                    }
                    Column {
                      width: fwdAuthGrid.colW
                      spacing: Style.space(4)
                      FieldLabel { width: parent.width; text: strings.t("actions.forward.secret") }
                      Row {
                        width: parent.width
                        spacing: Style.space(6)
                        BoundInput {
                          width: parent.width - actClearSecretBtn.width - Style.space(6)
                          echoMode: TextInput.Password
                          interactive: actEdCol.d.header.length > 0
                          placeholder: win.actRemoveSecret ? strings.t("actions.forward.secretRemoved") : strings.t("actions.forward.secretPlaceholder")
                          boundText: win.actSecretInput
                          onEdited: function(v) { win.actSecretInput = v }
                          onCommitted: function(v) { win.actSecretInput = v }
                        }
                        ActionBtn {
                          id: actClearSecretBtn
                          label: strings.t("actions.forward.removeSecret")
                          interactive: !actEdCol.d.isNew && !win.actRemoveSecret
                          onClicked: {
                            if (!win.actDraft) return
                            win.actRemoveSecret = true
                            win.actSecretInput = ""
                          }
                        }
                      }
                    }
                  }
                  Column {
                    width: parent.width
                    spacing: Style.space(6)
                    FieldLabel { text: strings.t("actions.forward.mapping") }
                    CodeArea {
                      id: mappingArea
                      width: parent.width
                      boundText: actEdCol.d.mappingText
                      onEdited: function(v) { win.setAct("mappingText", v) }
                    }
                    Flow {
                      width: parent.width
                      spacing: Style.space(6)
                      Repeater {
                        model: win.actPlaceholders
                        delegate: PickChip {
                          required property var modelData
                          label: "{{" + modelData + "}}"
                          onPicked: mappingArea.insertToken("{{" + modelData + "}}")
                        }
                      }
                    }
                  }
                }

                // Copy to clipboard
                TemplateField {
                  visible: actEdCol.d.type === "clipboard"
                  width: parent.width
                  label: strings.t("actions.clipboard.template")
                  placeholder: "{{summary}} · {{body}}"
                  boundText: actEdCol.d.clipTemplate
                  onEdited: function(v) { win.setAct("clipTemplate", v) }
                }

                Rule {}
                StepHeader { step: "3"; title: strings.t("actions.step.limits"); hint: strings.t("actions.step.limitsHint") }
                DisclosureRow {
                  framed: true
                  title: strings.t("actions.limits.title")
                  subtitle: strings.t("actions.limits.summary").arg(Commons.I18n.formatNumber(actEdCol.d.cooldownSec)).arg(Commons.I18n.formatNumber(actEdCol.d.maxPerMinute))
                  open: win.actLimitsOpen
                  onToggled: win.actLimitsOpen = !win.actLimitsOpen
                }
                Flow {
                  visible: win.actLimitsOpen
                  width: parent.width
                  spacing: Style.space(14)
                  Column {
                    spacing: Style.space(4)
                    FieldLabel { text: strings.t("actions.field.cooldown") }
                    StepperBox {
                      value: actEdCol.d.cooldownSec
                      minVal: 0; maxVal: 3600; step: 5; suffix: "s"
                      onChanged: function(v) { win.setAct("cooldownSec", v) }
                    }
                  }
                  Column {
                    spacing: Style.space(4)
                    FieldLabel { text: strings.t("actions.field.perMinute") }
                    StepperBox {
                      value: actEdCol.d.maxPerMinute
                      minVal: 1; maxVal: 60; step: 1
                      onChanged: function(v) { win.setAct("maxPerMinute", v) }
                    }
                  }
                }

                Column {
                  width: parent.width
                  spacing: Style.space(2)
                  SectionTitle { width: parent.width; text: strings.t("actions.section.test") }
                  FieldLabel { width: parent.width; wrapMode: Text.WordWrap; text: strings.t("actions.test.hint") }
                }
                Flow {
                  width: parent.width
                  spacing: Style.space(6)
                  Repeater {
                    model: win.actRecentSamples
                    delegate: PickChip {
                      required property var modelData
                      label: String(modelData.app || "")
                      hint: String(modelData.summary || "")
                      selected: win.actSampleKey === String(modelData.key)
                      onPicked: { win.actSampleKey = String(modelData.key); win.resetActTest() }
                    }
                  }
                  PickChip {
                    label: strings.t("actions.test.custom")
                    selected: win.actSampleKey === ""
                    onPicked: { win.actSampleKey = ""; win.resetActTest() }
                  }
                }
                Grid {
                  id: customSampleGrid
                  visible: win.actSampleKey === ""
                  width: parent.width
                  columns: actEdCol.narrow ? 1 : 2
                  columnSpacing: Style.space(12)
                  rowSpacing: Style.space(10)
                  readonly property real colW: actEdCol.narrow ? width : Math.floor((width - columnSpacing) / 2)
                  BoundInput {
                    width: customSampleGrid.colW
                    placeholder: strings.t("actions.test.summary")
                    boundText: win.actSampleSummary
                    onEdited: function(v) { win.actSampleSummary = v; win.resetActTest() }
                    onCommitted: function(v) { win.actSampleSummary = v }
                  }
                  BoundInput {
                    width: customSampleGrid.colW
                    placeholder: strings.t("actions.test.body")
                    boundText: win.actSampleBody
                    onEdited: function(v) { win.actSampleBody = v; win.resetActTest() }
                    onCommitted: function(v) { win.actSampleBody = v }
                  }
                }
                Row {
                  width: parent.width
                  spacing: Style.space(12)
                  ActionBtn {
                    id: testRuleBtn
                    label: strings.t("actions.test.run")
                    glyph: "\u{f0668}"
                    accentTone: true
                    interactive: win.actTestState !== "pending"
                    onClicked: win.testActionDraft()
                  }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - testRuleBtn.width - parent.spacing
                    visible: win.actTestState.length > 0
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: win.actTestState === "pass" ? "\u{f012c}  " + strings.t("actions.test.pass")
                      : win.actTestState === "fail" ? "\u{f0156}  " + (actEdCol.d.source === "webhook" && actEdCol.d.filters.length > 0
                        ? strings.t("actions.test.failFilters") : strings.t("actions.test.fail"))
                      : strings.t("actions.test.pending")
                    color: win.actTestState === "pass" ? win.okTone : win.actTestState === "fail" ? win.warnTone : win.muted
                    font.family: win.iconFont
                    font.pixelSize: Style.font.bodySmall
                    font.weight: Font.Medium
                  }
                }

                NoticeBox {
                  visible: win.actFormError.length > 0
                  text: win.actFormError
                }

                Rule {}
                // ---- Footer: destructive action kept apart from Save
                Item {
                  width: parent.width; height: Style.space(28)
                  ActionBtn {
                    visible: !actEdCol.d.isNew
                    interactive: !win.actSaving
                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                    label: win.actArmed === "delete" ? strings.t("actions.deleteConfirm") : strings.t("actions.delete")
                    dangerTone: true
                    onClicked: win.deleteActionDraft()
                  }
                  Row {
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Style.space(8)
                    ActionBtn { label: strings.t("actions.cancel"); onClicked: win.closeActionEditor() }
                    ActionBtn { label: strings.t("actions.save"); primary: true; interactive: !win.actSaving; onClicked: win.saveActionDraft() }
                  }
                }
              }
            }
          }

          // ========================================================== PANE 3: APPEARANCE
          Column {
            readonly property string paneId: "appearance"
            visible: win.activePane === "appearance"
            width: parent.width

            // Live preview: single clean well stage showing real V3 Cursor approval + Slack stack cards.
            Section {
              first: true
              title: "Live preview"
              count: Policy.CARD_STYLE_LABELS[win.service ? win.service.cardStyle : "modern"] + " · " + (win.d.showDrawerBackground === false ? "Floating" : ("Drawer " + Math.round(opacitySlider.value) + "%")) + " · " + String(win.d.density || "Balanced") + " · " + String(win.d.openAnimation || "Fan")
              keywords: "live preview banner drawer"
              vpad: Style.space(14)
              // Real cards on the drawer surface, so the preview matches the chosen card style.
              Rectangle {
                id: previewStage
                width: parent.width
                height: previewCards.height + Style.space(28)
                radius: Style.space(10)
                color: win.service ? (win.d.showDrawerBackground === false ? win.stageBg : win.service.surface) : win.stageBg
                clip: true
                Column {
                  id: previewCards
                  x: Math.max(Style.space(14), (parent.width - width) / 2)
                  y: Style.space(14)
                  width: Math.min(parent.width - Style.space(28), Style.space(460))
                  spacing: win.service && win.service.densityMetrics ? Style.space(win.service.densityMetrics.gap) : Style.space(8)
                  NotificationCard {
                    objectName: "previewApprovalCard"
                    width: parent.width
                    service: win.service
                    strings: strings
                    unread: true
                    entry: ({ app: "Cursor", desktopEntry: "cursor", summary: "Approve shell command?",
                              body: "npm test -- --watch=false", ts: Date.now() - 30000, urgency: 1, live: true,
                              actions: [{ id: "allow", label: "Allow" }, { id: "reject", label: "Reject" }] })
                  }
                  NotificationCard {
                    objectName: "previewMessageCard"
                    width: parent.width
                    service: win.service
                    strings: strings
                    unread: true
                    entry: ({ app: "Slack", desktopEntry: "slack", summary: "Maya Chen in #design",
                              body: "Eye and Radar icons look crisp at 16px.", ts: Date.now() - 180000, urgency: 1 })
                  }
                }
              }
            }

            Section {
              title: "Theme & bar icon"
              keywords: "card style modern system retro synthwave neon terminal glow bar icon bell eye radar mark logo theme color mode omarchy dark light custom upload own png svg"
              FlatRow {
                title: "Card style"
                subtitle: win.d.cardStyle === "system" ? "Uses your Omarchy theme's notification colors, corners and font, and updates with the theme"
                  : win.d.cardStyle === "retro" ? "Green phosphor text on black, with scanlines and glow"
                  : win.d.cardStyle === "synthwave" ? "Neon pink and cyan on deep purple, with glowing edges and text"
                  : "WatchOut's own design. Color mode sets its palette."
                SegControl {
                  objectName: "cardStyleControl"
                  options: Policy.CARD_STYLES
                  labels: Policy.CARD_STYLES.map(function(k) { return Policy.CARD_STYLE_LABELS[k] })
                  current: String(win.d.cardStyle || "modern")
                  onPicked: function(v) { win.designField("cardStyle", v) }
                }
              }
              FlatRow {
                objectName: "glowAmountRow"
                visible: String(win.d.cardStyle || "modern") === "synthwave" && win.matchesSearch(searchText)
                title: "Glow"
                subtitle: "How strongly cards and text glow. 0 turns the glow off."
                Row {
                  spacing: Style.space(10)
                  QQC.Slider {
                    id: glowAmountSlider
                    objectName: "glowAmountSlider"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(150)
                    height: Style.space(24)
                    from: 0; to: 100; stepSize: 5
                    Accessible.name: "Glow"
                    Binding {
                      target: glowAmountSlider
                      property: "value"
                      value: Number(win.d.glowAmount !== undefined ? win.d.glowAmount : 60)
                      when: !glowAmountSlider.pressed
                    }
                    onPressedChanged: {
                      if (!pressed) {
                        var rounded = Math.round(value)
                        if (rounded !== Number(win.d.glowAmount)) win.designField("glowAmount", rounded)
                      }
                    }
                    Keys.onReleased: function(e) {
                      var rounded = Math.round(value)
                      if (rounded !== Number(win.d.glowAmount)) win.designField("glowAmount", rounded)
                    }
                    background: Rectangle {
                      x: glowAmountSlider.leftPadding
                      y: glowAmountSlider.topPadding + glowAmountSlider.availableHeight / 2 - height / 2
                      width: glowAmountSlider.availableWidth
                      height: 5
                      radius: 3
                      color: win.stageBg
                      Rectangle {
                        width: glowAmountSlider.visualPosition * parent.width
                        height: parent.height
                        radius: 3
                        color: win.accent
                      }
                    }
                    handle: Rectangle {
                      x: glowAmountSlider.leftPadding + glowAmountSlider.visualPosition * (glowAmountSlider.availableWidth - width)
                      y: glowAmountSlider.topPadding + glowAmountSlider.availableHeight / 2 - height / 2
                      width: 14; height: 14; radius: 7
                      color: win.ink
                      border.width: glowAmountSlider.activeFocus ? 2 : 0; border.color: win.accent
                    }
                  }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(38); horizontalAlignment: Text.AlignRight
                    textFormat: Text.PlainText
                    text: Math.round(glowAmountSlider.value) + "%"
                    color: win.ink
                    font.family: win.monoFont; font.pixelSize: Style.font.caption
                    font.features: ({ "tnum": 1 })
                  }
                }
              }
              FlatRow {
                visible: String(win.d.cardStyle || "modern") === "modern" && win.matchesSearch(searchText)
                title: "Color mode"
                subtitle: "Follow the Omarchy theme live, or choose a fixed palette"
                SegControl {
                  options: ["Follow Omarchy", "Dark", "Light", "Custom"]
                  labels: ["Omarchy", "Dark", "Light", "Custom"]
                  current: String(win.d.mode || "Follow Omarchy")
                  onPicked: function(v) { win.designField("mode", v) }
                }
              }
              FlatRow {
                title: "Bar icon"
                subtitle: "The WatchOut mark on the Omarchy bar. Changes live."
                SegControl {
                  options: win.d.customIcon ? Brand.FAMILIES.concat(["custom"]) : Brand.FAMILIES
                  labels: Brand.FAMILIES.map(function(f) { return Brand.FAMILY_LABELS[f] }).concat(win.d.customIcon ? ["Custom"] : [])
                  current: win.d.barIcon === "custom" ? "custom" : win.barIconFamily
                  onPicked: function(v) { win.designField("barIcon", v) }
                }
              }
              FlatRow {
                objectName: "customIconRow"
                title: "Your own icon"
                alert: !!(win.service && win.service.barIconError)
                subtitle: win.service && win.service.barIconError ? win.service.barIconError
                  : win.d.barIcon === "custom" ? "On the bar now. Upload again to replace it."
                  : win.d.customIcon ? "Pick Custom above to show it on the bar. Upload again to replace it."
                  : "A square PNG (16–1024 px) or SVG, up to 256 KB"
                Row {
                  spacing: Style.space(8)
                  BarIconImage {
                    visible: !!win.d.customIcon
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(20)
                    height: width
                    source: win.d.customIcon ? "file://" + encodeURI(String(win.d.customIcon)) : ""
                  }
                  ActionBtn {
                    objectName: "customIconRemove"
                    visible: !!win.d.customIcon
                    label: "Remove"
                    ghost: true
                    onClicked: if (win.service) win.service.removeCustomBarIcon()
                  }
                  ActionBtn {
                    objectName: "customIconUpload"
                    label: win.service && win.service.barIconImporting ? "Choosing…" : "Upload…"
                    interactive: !(win.service && win.service.barIconImporting)
                    onClicked: if (win.service) win.service.importBarIcon("")
                  }
                }
              }
              // Quiet inline 4-state preview strip (no bordered nested box)
              Item {
                visible: !win.searching
                width: parent.width
                height: Style.space(36)
                Row {
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(20)
                  Repeater {
                    model: [
                      { state: "normal", label: "Normal" },
                      { state: "unread", label: "Unread" },
                      { state: "ask",    label: "Prompt" },
                      { state: "muted",  label: "Muted" }
                    ]
                    delegate: Row {
                      required property var modelData
                      spacing: Style.space(6)
                      BarIconImage {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(16); height: width
                        iconState: modelData.state
                      }
                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: modelData.label
                        color: win.ink3
                        font.family: win.uiFont
                        font.pixelSize: Style.font.caption
                      }
                    }
                  }
                }
              }
              // Custom palette swatches (Custom mode only)
              Item {
                readonly property string searchText: "custom color swatches palette panel card primary muted accent urgent eyedropper"
                visible: win.d.mode === "Custom" && String(win.d.cardStyle || "modern") === "modern" && win.matchesSearch(searchText)
                width: parent.width
                height: customGrid.implicitHeight + Style.space(28)
                Rectangle { width: parent.width; height: 1; color: win.hairline }
                Grid {
                  id: customGrid
                  y: Style.space(14)
                  width: parent.width
                  columns: width < Style.space(520) ? 1 : 2
                  columnSpacing: Style.space(16)
                  rowSpacing: Style.space(10)
                  Repeater {
                    model: [
                      { key: "panel",   label: "Panel surface" },
                      { key: "card",    label: "Card surface" },
                      { key: "primary", label: "Primary text" },
                      { key: "muted",   label: "Muted text" },
                      { key: "accent",  label: "Accent" },
                      { key: "urgent",  label: "Urgent" }
                    ]
                    delegate: Row {
                      required property var modelData
                      width: customGrid.columns === 1 ? customGrid.width : (customGrid.width - customGrid.columnSpacing) / 2
                      spacing: Style.space(8)
                      Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(20); height: width; radius: Style.space(5)
                        color: String(win.d[modelData.key] || "#1a1b26")
                        border.width: 1; border.color: win.edge
                      }
                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(98)
                        textFormat: Text.PlainText; text: modelData.label
                        color: win.ink; font.family: win.uiFont; font.pixelSize: Style.font.caption
                        elide: Text.ElideRight
                      }
                      BoundInput {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(90); height: Style.space(26)
                        boundText: String(win.d[modelData.key] || "")
                        onCommitted: function(v) { if (Policy.hexRgb(v.trim())) win.setColor(modelData.key, v.trim()) }
                      }
                      ActionBtn {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: "\u{f020a}"
                        accessibleLabel: "Pick " + modelData.label + " from screen"
                        visible: win.canPickColor
                        onClicked: win.pickScreenColor(modelData.key)
                      }
                    }
                  }
                }
              }
            }

            Section {
              title: "Drawer & cards"
              keywords: "drawer layout ai summary summarize agent codex claude background opacity color open animation fan slide scale none density compact balanced airy border subtle"
              FlatRow {
                title: "Drawer layout"
                subtitle: win.d.drawerLayout === "Full screen"
                  ? "Fills the screen you open it on, cards in columns"
                  : "Which edge of the screen the drawer opens on"
                SegControl {
                  options: ["Right", "Left", "Full screen"]
                  labels: ["Right", "Left", "Full"]
                  current: String(win.d.drawerLayout || "Right")
                  onPicked: function(v) { win.designField("drawerLayout", v) }
                }
              }
              FlatRow {
                title: "Drawer background"
                subtitle: "Off floats the cards straight over your wallpaper"
                RectSwitch {
                  checked: win.d.showDrawerBackground !== false
                  accessibleLabel: "Drawer background"
                  onToggled: function(v) { win.designField("showDrawerBackground", v) }
                }
              }
              FlatRow {
                title: "Background opacity"
                subtitle: win.d.showDrawerBackground !== false ? "How much of the wallpaper shows through the drawer" : "Needs the drawer background"
                dimmed: win.d.showDrawerBackground === false
                Row {
                  spacing: Style.space(10)
                  QQC.Slider {
                    id: opacitySlider
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(150)
                    height: Style.space(24)
                    from: 0; to: 100; stepSize: 5
                    enabled: win.d.showDrawerBackground !== false
                    Accessible.name: "Background opacity"
                    Binding {
                      target: opacitySlider
                      property: "value"
                      value: Number(win.d.drawerOpacity !== undefined ? win.d.drawerOpacity : 100)
                      when: !opacitySlider.pressed
                    }
                    onPressedChanged: {
                      if (!pressed) {
                        var rounded = Math.round(value)
                        if (rounded !== Number(win.d.drawerOpacity)) win.designField("drawerOpacity", rounded)
                      }
                    }
                    background: Rectangle {
                      x: opacitySlider.leftPadding
                      y: opacitySlider.topPadding + opacitySlider.availableHeight / 2 - height / 2
                      width: opacitySlider.availableWidth
                      height: 5
                      radius: 3
                      color: win.stageBg
                      Rectangle {
                        width: opacitySlider.visualPosition * parent.width
                        height: parent.height
                        radius: 3
                        color: opacitySlider.enabled ? win.accent : win.disabledInk
                      }
                    }
                    handle: Rectangle {
                      x: opacitySlider.leftPadding + opacitySlider.visualPosition * (opacitySlider.availableWidth - width)
                      y: opacitySlider.topPadding + opacitySlider.availableHeight / 2 - height / 2
                      width: 14; height: 14; radius: 7
                      color: opacitySlider.enabled ? win.ink : win.muted
                      border.width: opacitySlider.activeFocus ? 2 : 0; border.color: win.accent
                    }
                  }
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(38); horizontalAlignment: Text.AlignRight
                    textFormat: Text.PlainText
                    text: Math.round(opacitySlider.value) + "%"
                    color: win.d.showDrawerBackground !== false ? win.ink : win.disabledInk
                    font.family: win.monoFont; font.pixelSize: Style.font.caption
                    font.features: ({ "tnum": 1 })
                  }
                }
              }
              FlatRow {
                objectName: "aiSummaryRow"
                title: "AI summary"
                subtitle: win.d.aiSummary === "Off" ? "No summary at the top of the drawer"
                  : win.d.aiSummary === "Automatic" ? "Also summarizes on its own when the drawer opens on " + Policy.AI_SUMMARY_AUTO_MIN + " or more notifications"
                  : "The ✦ button in the drawer header asks your Omarchy default agent for a short summary"
                SegControl {
                  objectName: "aiSummaryControl"
                  options: Policy.AI_SUMMARY_MODES
                  current: String(win.d.aiSummary || "Button")
                  onPicked: function(v) { win.designField("aiSummary", v) }
                }
              }
              FlatRow {
                title: "Open animation"
                subtitle: "Motion when the drawer opens or a group unfolds"
                SegControl {
                  options: ["Fan", "Slide", "Scale", "None"]
                  current: String(win.d.openAnimation || "Fan")
                  onPicked: function(v) { win.designField("openAnimation", v) }
                }
              }
              FlatRow {
                title: "Card density"
                subtitle: "Spacing and padding preset across cards and drawer"
                SegControl {
                  options: ["Compact", "Balanced", "Airy"]
                  current: String(win.d.density || "Balanced")
                  onPicked: function(v) { win.designField("density", v) }
                }
              }
              FlatRow {
                title: "Card border"
                subtitle: "Floating cards and live banners always keep a 10% hairline"
                SegControl {
                  options: ["Subtle", "None"]
                  current: win.d.border === "None" ? "None" : "Subtle"
                  onPicked: function(v) { win.designField("border", v) }
                }
              }
            }

            Section {
              title: "Reset"
              FlatRow {
                title: "Reset appearance"
                subtitle: "Restore theme, drawer, motion and density defaults. Your bar icon and drawer layout stay."
                ActionBtn {
                  label: win.resetDesignArmed ? "Click again to reset" : "Reset defaults"
                  dangerTone: true
                  onClicked: {
                    if (!win.resetDesignArmed) { win.resetDesignArmed = true; resetArmTimer.restart(); return }
                    win.resetDesignArmed = false
                    if (win.service) win.service.resetDesign()
                  }
                }
              }
            }
          }

          // ========================================================== PANE 4: SHORTCUTS
          Column {
            readonly property string paneId: "shortcuts"
            visible: win.activePane === "shortcuts"
            width: parent.width

            Section {
              first: true
              title: "Global shortcuts"
              hint: "Hyprland keybindings, saved to ~/.config/hypr/kudos-notifications-shortcuts.lua"
              FlatRow {
                title: "Mute all notifications"
                subtitle: "Toggles Do Not Disturb everywhere"
                Row {
                  spacing: Style.space(6)
                  BoundInput {
                    width: Style.space(170)
                    boundText: String(win.shortcuts.muteAll || "")
                    placeholder: "Unbound"
                    textColor: win.accent
                    onCommitted: function(v) { if (win.service) win.service.setShortcut("muteAll", v) }
                  }
                  ActionBtn { label: "Default"; onClicked: if (win.service) win.service.setShortcut("muteAll", "SUPER + ALT + M") }
                  ActionBtn { label: "Clear"; interactive: String(win.shortcuts.muteAll || "").length > 0; onClicked: if (win.service) win.service.setShortcut("muteAll", "") }
                }
              }
              FlatRow {
                title: "Mute current workspace"
                subtitle: "Toggles mute on the active page (P1–P6)"
                Row {
                  spacing: Style.space(6)
                  BoundInput {
                    width: Style.space(170)
                    boundText: String(win.shortcuts.muteWorkspace || "")
                    placeholder: "Unbound"
                    textColor: win.accent
                    onCommitted: function(v) { if (win.service) win.service.setShortcut("muteWorkspace", v) }
                  }
                  ActionBtn { label: "Default"; onClicked: if (win.service) win.service.setShortcut("muteWorkspace", "SUPER + ALT + W") }
                  ActionBtn { label: "Clear"; interactive: String(win.shortcuts.muteWorkspace || "").length > 0; onClicked: if (win.service) win.service.setShortcut("muteWorkspace", "") }
                }
              }
            }

            Section {
              title: "Profile shortcuts"
              hint: "Each Focus profile can have its own key. Set it in the profile editor."
              keywords: "profile hotkey"
              EmptyNote {
                visible: win.profiles.length === 0
                text: "No Focus profiles yet. Create one under Focus & Workspaces to give it a shortcut."
              }
              Repeater {
                model: win.profiles
                delegate: FlatRow {
                  required property var modelData
                  title: String(modelData.name || "Profile")
                  subtitle: String(modelData.shortcut || "").length > 0 ? ("Bound to " + modelData.shortcut) : "No shortcut assigned"
                  ActionBtn {
                    label: "Configure →"
                    onClicked: { win.navigateTo("focus"); win.editProfile(modelData) }
                  }
                }
              }
            }
          }
        }
      }

      // Tooltip: one per window, shown after a short hover and placed against
      // whatever asked for it.
      Rectangle {
        id: tip
        property Item anchorItem: null
        property string label: ""
        property string keyHint: ""
        property string side: "below"
        readonly property point anchorPos: anchorItem ? anchorItem.mapToItem(frameRect, 0, 0) : Qt.point(0, 0)
        z: 40
        visible: opacity > 0
        opacity: win.tipShown && anchorItem ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: win.motion(120) } }
        width: tipRow.implicitWidth + Style.space(16)
        height: Style.space(26)
        radius: Style.space(8)
        color: win.tooltipBg
        border.width: 1
        border.color: win.edge
        x: {
          if (!anchorItem) return 0
          var want = side === "below" && anchorItem.width < width ? anchorPos.x + anchorItem.width - width : anchorPos.x + Style.space(side === "below" ? 12 : 0)
          return Math.max(Style.space(8), Math.min(want, frameRect.width - width - Style.space(8)))
        }
        y: !anchorItem ? 0 : side === "above" ? anchorPos.y - height - Style.space(6) : anchorPos.y + anchorItem.height + Style.space(6)
        Row {
          id: tipRow
          anchors.centerIn: parent
          spacing: Style.space(8)
          Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: tip.label
            color: win.ink
            font.family: win.uiFont
            font.pixelSize: Style.font.body
          }
          Rectangle {
            visible: tip.keyHint.length > 0
            anchors.verticalCenter: parent.verticalCenter
            width: tipKeyText.implicitWidth + Style.space(10)
            height: Style.space(18)
            radius: Style.space(5)
            color: Util.alpha(win.ink, 0.08)
            Text {
              id: tipKeyText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: tip.keyHint
              color: win.muted
              font.family: win.monoFont
              font.pixelSize: Style.font.caption
            }
          }
        }
      }

      // Click-outside backdrop for keyboard help popover
      MouseArea {
        visible: win.helpOpen
        anchors.fill: parent
        z: 19
        onClicked: win.helpOpen = false
      }

      // Keyboard shortcuts help popover (anchored near sidebar footer ?)
      Rectangle {
        visible: win.helpOpen
        anchors.bottom: parent.bottom
        anchors.left: sidebar.right
        anchors.leftMargin: Style.space(4)
        anchors.bottomMargin: Style.space(12)
        width: Style.space(264)
        height: helpCol.implicitHeight + Style.space(24)
        radius: Style.space(10)
        color: win.cardBg
        border.width: 1
        border.color: win.edge
        z: 20

        Column {
          id: helpCol
          x: Style.space(14); y: Style.space(12)
          width: parent.width - Style.space(28)
          spacing: Style.space(7)
          Text { textFormat: Text.PlainText; text: "Keyboard shortcuts"; color: win.ink; font.family: win.uiFont; font.pixelSize: Style.font.body; font.weight: Font.Medium }
          Repeater {
            model: [
              { k: "Ctrl+1–8", v: "Switch panes" },
              { k: "/",        v: "Search settings" },
              { k: "↑ ↓ Enter", v: "Pick a search result" },
              { k: "?",        v: "Show these shortcuts" },
              { k: "Ctrl+Z",   v: "Undo last change" },
              { k: "Esc",      v: "Blur / close window" }
            ]
            delegate: Row {
              required property var modelData
              width: parent.width
              Text { width: Style.space(86); textFormat: Text.PlainText; text: modelData.k; color: win.accent; font.family: win.monoFont; font.pixelSize: Style.font.caption; font.weight: Font.DemiBold }
              Text { textFormat: Text.PlainText; text: modelData.v; color: win.ink; font.family: win.uiFont; font.pixelSize: Style.font.caption }
            }
          }
        }
      }
    }
  }
}
