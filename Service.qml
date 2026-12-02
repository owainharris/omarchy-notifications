import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "lib/ActionsEngine.js" as Actions
import "lib/Policy.js" as Policy
import "lib/Brand.js" as Brand
import "file:///usr/share/omarchy/shell/plugins/notifications/Security.js" as Security
import "lib/Store.js" as Store
import "components"

// Unified Notification Daemon & State Service for Omarchy.
// Owns org.freedesktop.Notifications inside the existing omarchy-shell process
// (zero extra resident processes), drives live interactive toast banners,
// evaluates mute/Focus/schedule policies, and feeds the Notification Center.
Item {
  id: service
  width: 0
  height: 0
  visible: false

  property var shell: null
  readonly property var rootService: service
  property var manifest: null
  property var pluginRegistry: null
  property var barWidgetRegistry: null
  property string omarchyPath: ""

  // Settings mirrored from Panel.qml
  property int keepDays: 14
  property int maxItems: 400
  property bool soundEnabled: true
  property int bannerDurationMs: 7000
  property bool keepBannersUntilActed: false
  property bool showBody: true
  property bool clickToCopy: false
  property bool showMediaThumbnails: true
  readonly property string thumbDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/kudos-notifications/thumbs"
  property var thumbPending: ({})
  function cacheThumb(key, img) {
    if (thumbPending[key] || !showMediaThumbnails) return
    thumbPending[key] = true
    if (!img.grabToImage(function(result) {
      delete thumbPending[key]
      var i = entries.findIndex(e => e.key === key)
      if (i < 0 || !showMediaThumbnails || entries[i].mediaThumb) return
      var path = thumbDir + "/" + key + ".png"
      if (result.saveToFile(path)) {
        var next = entries.slice()
        next[i] = Object.assign({}, next[i], {mediaThumb:path})
        entries = next
        saveHistory()
      }
    })) delete thumbPending[key]
  }
  function removeThumb(e) {
    if (e.mediaThumb && Policy.fromHistoryRecord(e, thumbDir).mediaThumb)
      Quickshell.execDetached(["rm", "-f", "--", e.mediaThumb])
  }
  onShowMediaThumbnailsChanged: if (!showMediaThumbnails) {
    entries = entries.map(e => { removeThumb(e); return Object.assign({}, e, {mediaThumb:""}) })
    saveHistory()
  }

  // Core state
  property var entries: []          // newest-first lightweight display records
  property var banners: []          // currently visible toast banner keys (max 3)
  property var policy: Policy.defaultPolicy()
  property var policyUndoStack: []
  readonly property bool canUndoPolicy: policyUndoStack.length > 0
  property bool settingsWindowOpen: false
  property string settingsPane: "general"
  // Settings sidebar groups and Installed apps categories the user folded, kept while WatchOut runs.
  property var settingsCollapsedGroups: []
  property var settingsCollapsedAppGroups: []

  function normalizeSettingsPane(tab) {
    var s = String(tab || "general").trim().toLowerCase()
    if (s === "focus" || s === "workspaces" || s === "profiles") return "focus"
    if (s === "apps" || s === "rules") return "apps"
    if (s === "webhooks" || s === "webhook" || s === "hooks") return "webhooks"
    if (s === "plugins") return "plugins"
    if (s === "actions") return "actions"
    if (s === "appearance" || s === "design" || s === "layout") return "appearance"
    if (s === "shortcuts" || s === "keys") return "shortcuts"
    return "general"
  }

  readonly property alias plugins: pluginBridge
  PluginBridge { id: pluginBridge; service: service.rootService }

  function pluginAppKey(entry) { return Policy.normalizeAppKey(entry.desktopEntry,entry.app) }
  function pluginPost(owner,instance,model) {
    var now = Date.now()
    var entry = {key:"n-" + (++keySeed) + "-" + now, pluginOwner:owner, pluginInstance:instance, origin:"plugin",
      source:"desktop", app:owner, summary:String(model.summary).slice(0,180), body:String(model.body || "").slice(0,800),
      urgency:1, ts:now, actions:[], codes:[], live:false, revision:1}
    publishEntry(entry,entries.slice(),false,now)
    return entry.key
  }
  function pluginResolve(key,revision,choice) {
    var entry = entries.find(e => e.key === key && e.live && e.revision === revision)
    if (!entry || !Policy.isCursorApproval(entry) || entry.pluginAnswered || ["approve","decline"].indexOf(choice) < 0 ||
        !entry.actions.some(a => a.id === choice)) return false
    return invokeAction(key,choice)
  }

  function openSettings(tab) {
    settingsPane = normalizeSettingsPane(tab)
    settingsWindowOpen = true
  }

  function closeSettings() {
    settingsWindowOpen = false
  }

  function pushPolicyUndo() {
    var snap = JSON.parse(JSON.stringify(policy))
    delete snap.webhooks
    var stack = policyUndoStack.slice(-19)
    stack.push(snap)
    policyUndoStack = stack
  }

  function undoPolicy() {
    if (!policyUndoStack || policyUndoStack.length === 0) return false
    var stack = policyUndoStack.slice()
    var prev = stack.pop()
    policyUndoStack = stack
    prev.webhooks = policy.webhooks
    policy = Policy.normalizePolicy(prev)
    nowTick = Date.now()
    savePolicy()
    syncWorkspaceState()
    return true
  }

  readonly property string actionRunner: decodeURIComponent(Qt.resolvedUrl("bin/action-runner").toString().replace(/^file:\/\//, ""))
  Component { id: actionProcess; ActionProcess {} }
  readonly property var actionTypes: Actions.actionTypes
  property var actionScripts: []
  property string actionError: ""
  property var actionTestResult: null
  property int actionTestSequence: 0
  property int actionSkippedCount: 0
  property var actionApprovals: []
  property var actionQueue: []
  property var actionActive: []
  property var actionStarts: ({})
  property var actionRegexCache: ({})
  property var disabledRegex: ({})
  property var regexJobs: []
  property bool regexBusy: false
  property int actionSequence: 0
  readonly property var actionRunsByKey: {
    var byKey = {}
    for (var e of entries) if (e.actionRuns && e.actionRuns.length) byKey[e.key] = e.actionRuns
    return byKey
  }

  function actionCommand(args, input, done) {
    var worker = actionProcess.createObject(service, {command:[actionRunner].concat(args),
      input:JSON.stringify(input || {}), done:done})
    worker.running = true
  }
  function actionFeedback(r) { actionError = r.status === "failed" ? r.message : "" }
  function listActionScripts() {
    actionCommand(["list-scripts"], {}, function(r) { actionFeedback(r); actionScripts = r.scripts || [] })
  }
  function changeActionScript(cmd,name) {
    actionCommand([cmd,name], {}, function(r) { actionFeedback(r); if (r.status === "completed") listActionScripts() })
  }
  function installExampleActionScript(name) { changeActionScript("install-example",name) }
  function createCustomActionScript(name) { changeActionScript("create-script",name) }
  function saveActionSecret(ruleId,secret) { actionCommand(["set-secret",ruleId],{secret:secret},actionFeedback) }
  function deleteActionSecret(ruleId) { actionCommand(["delete-secret",ruleId],{},actionFeedback) }
  function upsertActionRule(rule) {
    var r = Policy.normalizeActionRule(rule)
    if (!r) return "Invalid action rule."
    var next = Policy.normalizePolicy(policy)
    var index = next.actions.rules.findIndex(x => x.id === r.id)
    if (index < 0) next.actions.rules.push(r)
    else next.actions.rules[index] = r
    pushPolicyUndo()
    policy = next
    savePolicy()
    return ""
  }
  // Swaps a rule for one with a new ID in a single undo step. Used when a save
  // replaces a forward secret: the old ID keeps its secret, so Undo can't pair
  // the old endpoint with the new credential.
  function replaceActionRule(oldId, rule) {
    var r = Policy.normalizeActionRule(rule)
    if (!r) return "Invalid action rule."
    var next = Policy.normalizePolicy(policy)
    var index = next.actions.rules.findIndex(x => x.id === oldId)
    if (index < 0) next.actions.rules.push(r)
    else next.actions.rules[index] = r
    pushPolicyUndo()
    policy = next
    savePolicy()
    return ""
  }
  function deleteActionRule(id) {
    var next = Policy.normalizePolicy(policy)
    next.actions.rules = next.actions.rules.filter(r => r.id !== id)
    pushPolicyUndo()
    policy = next
    savePolicy()
  }

  function regexKey(r,pattern,text) { return JSON.stringify([r.id,pattern,text]) }
  function pumpRegex() {
    if (regexBusy || !regexJobs.length) return
    var j = regexJobs.shift()
    activeRegexKey = j.key
    regexBusy = true
    actionCommand(["validate-regex"], {pattern:j.pattern,text:j.text}, function(result) {
      if (result.timedOut) {
        // A Test run only reports the timeout; it never disables the saved rule.
        if (!j.test) {
          var disabled = Object.assign({},disabledRegex)
          disabled["r:" + j.id] = true
          disabledRegex = disabled
        }
        actionError = "Regex timed out for " + j.id
      }
      // A timed-out Test must not touch the cache live notifications use.
      if (!(j.test && result.timedOut)) {
        var cache = Object.assign({},actionRegexCache)
        if (Object.keys(cache).length >= 2048) delete cache[Object.keys(cache)[0]]
        cache[j.key] = result.matched === true
        actionRegexCache = cache
      }
      activeRegexKey = ""
      regexBusy = false
      if (j.done) j.done()
      Qt.callLater(service.pumpRegex)
    })
  }
  property string activeRegexKey: ""
  function matchEntry(rule,e,request) {
    if (disabledRegex["r:" + rule.id]) return false
    var n = Actions.notification(e, e.appKey || Policy.normalizeAppKey(e.desktopEntry,e.app))
    return Actions.matches(rule,n,e.actionEvidence,e.origin,function(r,p,t) {
      var k = regexKey(r,p,t)
      if (actionRegexCache[k] !== undefined) return actionRegexCache[k]
      if (request) request({key:k,id:r.id,pattern:p,text:t})
      return false
    })
  }
  function requestRegex(j) {
    if (regexJobs.length >= 32 || activeRegexKey === j.key || regexJobs.some(x => x.key === j.key)) return
    regexJobs.push(j)
    Qt.callLater(service.pumpRegex)
  }
  function matchingActionsFor(entryKey) {
    var e = entryByKey(entryKey)
    return e ? policy.actions.rules.filter(r => matchEntry(r,e,requestRegex)) : []
  }
  function testActionRule(rule,sample,done) {
    var sequence = ++actionTestSequence
    function finish(matched) {
      if (sequence === actionTestSequence) actionTestResult = matched
      if (done) done(matched)
      return matched
    }
    var r = Policy.normalizeActionRule(rule)
    if (!r || !sample) return finish(false)
    var job = null
    var result = matchEntry(r,sample,j => { job = j })
    if (job) {
      if (regexJobs.length >= 32) return finish(false)
      actionTestResult = null
      job.test = true
      job.done = function() { finish(matchEntry(r,sample)) }
      regexJobs.push(job)
      pumpRegex()
      return null
    }
    return finish(result)
  }
  function automaticActions(e) {
    if (e.origin === "action") return
    var rules = policy.actions.rules.filter(r => r.autoRun)
    function next(i) {
      for (; i < rules.length; i++) {
        var job = null
        var r = rules[i]
        if (matchEntry(r,e,j => { job = j })) submitAction(e,r,"automatic")
        else if (job) {
          if (regexJobs.length >= 32) { actionSkippedCount++; continue }
          job.done = function() { next(i) }
          regexJobs.push(job)
          pumpRegex()
          return
        }
      }
    }
    next(0)
  }
  function rejected(mode,reason) {
    if (mode === "automatic") actionSkippedCount++
    return reason
  }
  function runAction(entryKey,ruleId) {
    var e = entryByKey(entryKey)
    var r = matchingActionsFor(entryKey).find(r => r.id === ruleId)
    return r ? submitAction(e,r,"manual") : "Action no longer matches."
  }
  function submitAction(e,r,mode) {
    var pending = actionQueue.concat(actionActive,actionApprovals)
    if (pending.some(j => j.key === e.key && j.rule.id === r.id)) return rejected(mode,"Action already pending.")
    var now = Date.now()
    var reason = Actions.rateError(r,actionStarts["r:" + r.id] || [],now)
    if (reason) return rejected(mode,reason)
    if (actionQueue.length + actionApprovals.length >= 32) return rejected(mode,"Action queue full.")
    var n = Actions.notification(e,Policy.normalizeAppKey(e.desktopEntry,e.app))
    var j = {key:e.key,rule:JSON.parse(JSON.stringify(r)),notification:n,mode:mode,runId:"a-" + now + "-" + (++actionSequence)}
    if (mode === "manual" && Actions.descriptor(r.action.type).requiresApproval) {
      j.approvalId = j.runId
      j.prompt = Actions.aiPrompt(r.action,n)
      j.expiresAt = now + 60000
      actionApprovals = actionApprovals.concat([j])
    } else {
      actionQueue = actionQueue.concat([j])
      pumpActions()
    }
    return ""
  }
  function denyAction(id) { actionApprovals = actionApprovals.filter(j => j.approvalId !== id) }
  function approveAction(id) {
    var j = actionApprovals.find(j => j.approvalId === id)
    denyAction(id)
    if (!j || j.expiresAt <= Date.now()) return "Approval expired."
    actionQueue = actionQueue.concat([j])
    pumpActions()
    return ""
  }
  Timer {
    interval: 500
    running: service.actionApprovals.length > 0
    repeat: true
    onTriggered: service.actionApprovals = service.actionApprovals.filter(j => j.expiresAt > Date.now())
  }
  function recordAction(j,status,message,ts) {
    var e = entryByKey(j.key)
    if (!e) return
    var runs = (e.actionRuns || []).filter(r => r.runId !== j.runId)
    runs.push({runId:j.runId,ruleId:j.rule.id,ruleName:j.rule.name,mode:j.mode,status:status,message:message,ts:ts})
    entries = entries.map(x => x.key === j.key ? Object.assign({},e,{actionRuns:runs.slice(-8)}) : x)
    saveHistory()
  }
  function pumpActions() {
    while (actionActive.length < 2 && actionQueue.length) {
      var j = actionQueue[0]
      actionQueue = actionQueue.slice(1)
      launchAction(j)
    }
  }
  function launchAction(j) {
    var r = policy.actions.rules.find(r => r.id === j.rule.id)
    var e = entryByKey(j.key)
    var now = Date.now()
    var times = actionStarts["r:" + j.rule.id] || []
    var reason = !r || !e || !matchEntry(r,e) || JSON.stringify(r) !== JSON.stringify(j.rule)
      ? "Action no longer matches." : Actions.rateError(r,times,now)
    if (reason) { rejected(j.mode,reason); if (j.mode === "manual") actionError = reason; return }
    actionStarts["r:" + r.id] = times.filter(t => t > now - 60000).concat([now])
    actionActive = actionActive.concat([j])
    recordAction(j,"running","",now)
    actionCommand(["run"],{version:1,rule:r,notification:j.notification,
      trigger:{mode:j.mode,runId:j.runId,ts:now}},function(result) {
      actionActive = actionActive.filter(x => x.runId !== j.runId)
      recordAction(j,result.status,result.message || "",Date.now())
      if (result.notify && result.message) showActionResult(r.name,result.message)
      pumpActions()
    })
  }

  function sendTestAlert() {
    // The bundled CLI, so the test works without libnotify's notify-send.
    Quickshell.execDetached([
      decodeURIComponent(Qt.resolvedUrl("bin/omarchy-notify").toString().replace(/^file:\/\//, "")),
      "send", "--app=WatchOut", "--urgency=normal", "--",
      "Test alert",
      "Popups, sound, workspace badges, and theme preview are active."
    ])
  }
  property double lastSeen: 0
  property double nowTick: Date.now()
  property int keySeed: 0
  property var liveRefs: ({})       // key -> Quickshell Notification QObject (never inside ListModel!)
  property var lastSoundByApp: ({}) // appKey -> timestamp ms
  property bool bannerInputFocused: false
  property bool centerOpen: false

  readonly property string stateDir:
    (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state"))
    + "/kudos-notifications"
  readonly property string policyPath: stateDir + "/policy.json"
  readonly property bool webhooksEnabled: policy.webhooks.enabled
  property var webhookStatus: ({ enabled: false, socketActive: false, serviceActive: false, port: 8787,
                                tailscaleHost: "", funnelActive: false, suggestedBaseUrl: "http://127.0.0.1:8787" })
  property var webhookStats: ({})
  function applyWebhookStats(next) {
    for (var hook of next.webhooks.items) {
      var stats = webhookStats[hook.id]
      if (stats && Number.isFinite(stats.deliveryCount)) {
        hook.deliveryCount = stats.deliveryCount
        hook.lastReceivedAt = stats.lastReceivedAt
      }
    }
    return next
  }
  property string webhookError: ""
  readonly property string webhookCtl: decodeURIComponent(Qt.resolvedUrl("bin/webhook-ctl").toString().replace(/^file:\/\//, ""))
  property var webhookJobs: []
  property var webhookJob: null
  property bool webhookExited: false
  property bool webhookStdoutDone: false
  property int webhookExitCode: 0

  function finishWebhookJobIfReady() {
    if (!webhookJob || !webhookExited || !webhookStdoutDone) return
    var job = webhookJob
    var code = webhookExitCode
    var result = null
    try { result = JSON.parse(webhookOutput.text) } catch (e) {}
    if (code !== 0) service.webhookError = "Webhook " + job.args[0] + " failed"
    webhookJob = null
    webhookExited = false
    webhookStdoutDone = false
    if (job.done) job.done(code === 0, result)
    Qt.callLater(service.nextWebhookJob)
  }

  Process {
    id: webhookControl
    stdout: StdioCollector {
      id: webhookOutput
      waitForEnd: true
      onStreamFinished: {
        service.webhookStdoutDone = true
        service.finishWebhookJobIfReady()
      }
    }
    onStarted: {
      service.webhookExited = false
      service.webhookStdoutDone = false
      if (stdinEnabled && service.webhookJob) {
        write(service.webhookJob.input)
        service.webhookJob.input = ""
        stdinEnabled = false
      }
    }
    onExited: function(code) {
      service.webhookExitCode = code
      service.webhookExited = true
      service.finishWebhookJobIfReady()
    }
  }
  function webhookCommand(args, input, done) {
    webhookJobs.push({ args: args, input: input, done: done })
    nextWebhookJob()
  }
  function nextWebhookJob() {
    if (webhookJob || !webhookJobs.length) return
    webhookJob = webhookJobs.shift()
    webhookExited = false
    webhookStdoutDone = false
    webhookControl.command = [webhookCtl].concat(webhookJob.args)
    webhookControl.stdinEnabled = webhookJob.input !== undefined
    webhookControl.running = true
  }
  function refreshWebhookStatus() {
    webhookCommand(["status"], undefined, function(ok, result) { if (ok && result) webhookStatus = result })
  }
  function setWebhookBaseUrl(rawUrl) {
    var trimmed = String(rawUrl || "").trim().replace(/\/+$/, "")
    if (trimmed && (!/^https?:\/\/[^\s'"\\]+$/i.test(trimmed))) {
      webhookError = "Base URL must start with http:// or https:// with no spaces or quotes"
      return false
    }
    webhookError = ""
    var next = Policy.normalizePolicy(policy)
    next.webhooks.baseUrl = trimmed
    policy = next
    savePolicy()
    return true
  }
  // Tailscale Funnel: publish the loopback listener on a free Funnel port, or take it down.
  property bool funnelBusy: false
  property string funnelError: ""
  property string funnelActionUrl: ""
  function applyFunnelResult(result, fallback) {
    funnelBusy = false
    if (result && result.port !== undefined) webhookStatus = result
    if (result && result.ok) {
      funnelError = ""
      funnelActionUrl = ""
      return true
    }
    funnelError = result && result.error ? String(result.error).slice(0, 400) : fallback
    var action = result ? String(result.actionUrl || "") : ""
    funnelActionUrl = /^https:\/\/login\.tailscale\.com\/[\w\/?=&%.-]*$/.test(action) ? action : ""
    return false
  }
  function startFunnel() {
    if (funnelBusy) return
    funnelBusy = true
    funnelError = ""
    funnelActionUrl = ""
    webhookCommand(["funnel-start"], undefined, function(ok, result) {
      if (service.applyFunnelResult(ok ? result : null, "Couldn't start Tailscale Funnel. Check that Tailscale is running, then try again.")
          && result.funnelUrl)
        service.setWebhookBaseUrl(String(result.funnelUrl))
    })
  }
  function stopFunnel() {
    if (funnelBusy) return
    var previous = String(webhookStatus.funnelUrl || "")
    funnelBusy = true
    funnelError = ""
    funnelActionUrl = ""
    webhookCommand(["funnel-stop"], undefined, function(ok, result) {
      if (service.applyFunnelResult(ok ? result : null, "Couldn't stop Tailscale Funnel. Try again, or run  tailscale funnel status  in a terminal.")
          && previous && String(policy.webhooks.baseUrl || "") === previous)
        service.setWebhookBaseUrl("")
    })
  }
  function openExternal(url) {
    var text = String(url || "")
    if (/^https:\/\/[^\s'"\\]+$/.test(text)) Quickshell.execDetached(["xdg-open", text])
  }
  function readWebhookSampleAsync(id, cb) {
    if (!/^[A-Za-z0-9_-]{1,80}$/.test(String(id || ""))) { if (cb) cb(null); return }
    webhookCommand(["sample", id], undefined, function(ok, result) { if (cb) cb(ok ? result : null) })
  }
  function hasWebhookSecret(id, cb) {
    if (!/^[A-Za-z0-9_-]{1,80}$/.test(String(id || ""))) { if (cb) cb(false); return }
    webhookCommand(["secret-has", id], undefined, function(ok, result) { if (cb) cb(ok && result === true) })
  }
  function setWebhooksEnabled(on) {
    webhookError = ""
    webhookCommand(on ? ["enable", "--port", String(policy.webhooks.port)] : ["disable"], undefined, function(ok) {
      if (ok) {
        var next = Policy.normalizePolicy(policy)
        next.webhooks.enabled = !!on
        policy = next
        savePolicy()
      }
      refreshWebhookStatus()
    })
  }
  FileView { id: webhookSampleFile; blockLoading: true; blockAllReads: true; printErrors: false }
  FileView {
    id: webhookStatsFile
    path: service.stateDir + "/webhook-stats.json"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        service.webhookStats = JSON.parse(text())
        service.policy = service.applyWebhookStats(Policy.normalizePolicy(service.policy))
      } catch (e) {}
    }
  }
  function readWebhookSample(id) {
    if (!/^[A-Za-z0-9_-]{1,80}$/.test(id)) return null
    webhookSampleFile.path = stateDir + "/webhook-samples/" + id + ".json"
    webhookSampleFile.reload()
    try { return JSON.parse(webhookSampleFile.text()) } catch (e) { return null }
  }
  function upsertWebhook(item) {
    var next = Policy.normalizePolicy(policy)
    var items = next.webhooks.items
    var idx = items.findIndex(function(h) { return h.id === item.id })
    var merged = Object.assign({}, idx >= 0 ? items[idx] : {}, item)
    if (!merged.id) merged.id = "hook-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10)
    var hook = Policy.normalizeWebhook(merged)
    if (!hook) return
    if (idx >= 0) items[idx] = hook
    else items.push(hook)
    policy = next
    savePolicy()
    if (!hook.token) rotateWebhookToken(hook.id)
    return hook.id
  }
  function rotateWebhookToken(id) {
    webhookCommand(["token"], undefined, function(ok, token) {
      if (ok && token && policy.webhooks.items.some(function(h) { return h.id === id }))
        upsertWebhook({id: id, token: token})
    })
  }
  function deleteWebhook(id) {
    var next = Policy.normalizePolicy(policy)
    next.webhooks.items = next.webhooks.items.filter(function(h) { return h.id !== id })
    policy = next
    savePolicy()
    webhookCommand(["secret-delete", id])
  }
  function startWebhookCapture(id) { webhookCommand(["capture", id]) }
  function setWebhookSecret(id, secret) {
    if (secret) webhookCommand(["secret-set", id], secret)
    else webhookCommand(["secret-delete", id])
  }
  readonly property string historyPath: stateDir + "/history.jsonl"
  readonly property string workspaceStatePath: stateDir + "/workspace-unread.json"
  property string shortcutsHelper:
    decodeURIComponent(Qt.resolvedUrl("bin/sync-shortcuts").toString().replace(/^file:\/\//, ""))
  property string lastSyncedShortcuts: ""
  property string policyPersistenceError: ""
  property string historyPersistenceError: ""
  property string workspacePersistenceError: ""
  property int policyRetryBaseMs: 250
  property int policyRetryMaxMs: 5000
  readonly property string omarchyQuietPath:
    (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state"))
    + "/omarchy/notifications/quiet.json"

  // Six-page shared desktop workspace tracking (matches ~/.config/hypr/workspaces.lua)
  readonly property int currentPage: {
    var mon = Hyprland.focusedMonitor
    var ws = mon ? mon.activeWorkspace : null
    return ws ? Policy.pageOfWorkspaceId(ws.id) : 0
  }

  function resolveAppPage(desktopEntry, appName) {
    var de = Policy.normalizeAppKey(desktopEntry, "")
    var an = Policy.normalizeAppKey("", appName)
    var toplevels = Hyprland.toplevels ? Hyprland.toplevels.values : []
    for (var i = 0; i < toplevels.length; i++) {
      var tl = toplevels[i]
      var ipc = tl && tl.lastIpcObject ? tl.lastIpcObject : ({})
      var cls = String(ipc.class || ipc.initialClass || "").toLowerCase()
      var title = String(ipc.title || "").toLowerCase()
      var matched = (de && de !== "system" && (cls === de || cls.indexOf(de) >= 0 || de.indexOf(cls) >= 0 && cls.length > 2))
                 || (an && an !== "system" && (cls === an || cls.indexOf(an) >= 0 || title.indexOf(an) >= 0))
      if (!matched) continue
      var wsId = ipc.workspace ? Number(ipc.workspace.id || 0) : 0
      if (wsId > 0) return Policy.pageOfWorkspaceId(wsId)
      var minPage = Policy.pageFromMinimizedTags(ipc.tags)
      if (minPage > 0) return minPage
    }
    return 0
  }

  Timer {
    id: saveWorkspaceDebounce
    interval: 150
    onTriggered: service.writeWorkspaceStateNow()
  }

  function buildWorkspaceStatePayload() {
    var summary = Policy.summarizeWorkspaceUnread(activeEntries, lastSeen, policy)
    return JSON.stringify(summary) + "\n"
  }

  function writeWorkspaceStateNow() {
    workspaceStateWriter.submit(workspaceStatePath, buildWorkspaceStatePayload())
  }

  function syncWorkspaceState() { saveWorkspaceDebounce.restart() }

  onEntriesChanged: syncWorkspaceState()
  onLastSeenChanged: syncWorkspaceState()
  onPolicyChanged: syncWorkspaceState()
  onCurrentPageChanged: syncWorkspaceState()

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "workspacev2" || name === "focusedmon" || name === "openwindow" || name === "closewindow" || name === "movewindowv2") {
        Hyprland.refreshToplevels()
      }
    }
  }

  function setCurrentPageOnly(enabled) {
    pushPolicyUndo()
    var next = Policy.normalizePolicy(policy)
    next.workspace.currentPageOnly = !!enabled
    policy = next
    savePolicy()
    syncWorkspaceState()
  }

  function toggleMutedPage(page) {
    var p = Number(page)
    if (!Number.isInteger(p) || p < 1 || p > 6) return
    pushPolicyUndo()
    var next = Policy.normalizePolicy(policy)
    var idx = next.workspace.mutedPages.indexOf(p)
    if (idx >= 0) next.workspace.mutedPages.splice(idx, 1)
    else next.workspace.mutedPages.push(p)
    next.workspace.mutedPages.sort(function(a, b) { return a - b })
    policy = next
    savePolicy()
    syncWorkspaceState()
  }

  function setShowOnSwitcher(enabled) {
    pushPolicyUndo()
    var next = Policy.normalizePolicy(policy)
    next.workspace.showOnSwitcher = !!enabled
    policy = next
    savePolicy()
    syncWorkspaceState()
  }

  function setWorkspaceBadgeStyle(styleName) {
    pushPolicyUndo()
    var next = Policy.normalizePolicy(policy)
    next.workspace.badgeStyle = ["Dot", "Count", "Glow", "Ring"].indexOf(styleName) >= 0 ? styleName : "Dot"
    policy = next
    savePolicy()
    syncWorkspaceState()
  }

  readonly property var statusSummary: Policy.summarizeStatus(policy, nowTick)
  readonly property bool doNotDisturb: !!(statusSummary && statusSummary.muted)

  // Entries that are not snoozed; everything the user sees reads from this.
  readonly property var activeEntries: Policy.activeEntries(entries, Date.now())
  readonly property double nextSnoozeWake: Policy.nextSnoozeWake(entries)

  readonly property int unreadCount: {
    var count = 0
    for (var i = 0; i < activeEntries.length; i++) {
      if (Number(activeEntries[i].ts || 0) > lastSeen) { if (!activeEntries[i].quiet) count++ }
      else break
    }
    return count
  }

  readonly property int pendingAskCount: {
    var count = 0
    for (var i = 0; i < activeEntries.length; i++) {
      if (Policy.isPendingLivePrompt(activeEntries[i])) count++
    }
    return count
  }

  readonly property var knownApps: {
    var map = Object.create(null)
    var list = []
    for (var i = 0; i < entries.length; i++) {
      var ak = Policy.normalizeAppKey(entries[i].desktopEntry, entries[i].app)
      if (!map[ak]) {
        map[ak] = true
        list.push({ appKey: ak, appName: Policy.displayAppName(entries[i].app, entries[i].desktopEntry), seen: true })
      }
    }
    if (policy && policy.apps) {
      var pKeys = Object.keys(policy.apps)
      for (var j = 0; j < pKeys.length; j++) {
        if (!map[pKeys[j]]) {
          map[pKeys[j]] = true
          list.push({ appKey: pKeys[j], appName: policy.apps[pKeys[j]].label || pKeys[j] })
        }
      }
    }
    return list
  }

  // Omarchy's Apps list (the launcher's desktop entries), so rules can be set
  // for an app before it ever notifies. Keyed by desktop id, which is the
  // desktop-entry hint apps send with their notifications. Entries Omarchy
  // keeps out of its launcher stay out here too: its launcher.hides list, and
  // what its desktop-entries.sh scan marks hidden.
  readonly property string omarchyRoot: omarchyPath || Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  readonly property var launcherEntries: DesktopEntries.applications ? DesktopEntries.applications.values : []
  property var launcherHiddenIds: ({})
  property var launcherScanHiddenIds: ({})
  readonly property var installedApps: Policy.listInstalledApps(launcherEntries, [launcherHiddenIds, launcherScanHiddenIds])
  property bool launcherScanQueued: false
  onLauncherEntriesChanged: {
    if (launcherScan.running) launcherScanQueued = true
    else launcherScan.running = true
  }

  FileView {
    path: service.omarchyRoot + "/default/omarchy/launcher.hides"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: service.launcherHiddenIds = Policy.parseHiddenDesktopIds(text(), false)
    onLoadFailed: service.launcherHiddenIds = ({})
  }

  Process {
    id: launcherScan
    running: true
    command: ["bash", service.omarchyRoot + "/shell/services/desktop-entries.sh",
      [Quickshell.env("XDG_CURRENT_DESKTOP"), Quickshell.env("XDG_SESSION_DESKTOP"), Quickshell.env("DESKTOP_SESSION")]
        .filter(function(v) { return String(v || "").length > 0 }).join(":")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: service.launcherScanHiddenIds = Policy.parseHiddenDesktopIds(text, true)
    }
    onExited: {
      if (!service.launcherScanQueued) return
      service.launcherScanQueued = false
      running = true
    }
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // Live toast banners stay on the primary display instead of following the
  // pointer onto other monitors.
  readonly property string bannerDisplayName: {
    var mons = Hyprland.monitors ? Hyprland.monitors.values : []
    return Policy.primaryDisplayName(Quickshell.screens.map(function(s) {
      for (var i = 0; i < mons.length; i++) if (mons[i].name === s.name) return { name: s.name, id: mons[i].id }
      return { name: s.name }
    }))
  }

  // Only tick when banners are visible OR a timed mute/schedule is active!
  Timer {
    id: policyClock
    interval: 30000
    repeat: true
    running: Policy.hasActiveTimers(service.policy, service.nowTick)
    onTriggered: {
      service.nowTick = Date.now()
      service.cleanupExpiredMutes()
    }
  }

  Timer {
    id: bannerTick
    interval: 1000
    repeat: true
    running: service.banners.length > 0 && !service.bannerInputFocused
    onTriggered: {
      var now = Date.now()
      service.nowTick = now
      var next = []
      var changed = false
      for (var i = 0; i < service.banners.length; i++) {
        var b = service.banners[i]
        if (b.expiresAt > 0 && now >= b.expiresAt) {
          changed = true
        } else {
          next.push(b)
        }
      }
      if (changed) service.banners = next
    }
  }

  // Runs only while something is snoozed, firing when the next snooze is due.
  Timer {
    id: snoozeWake
    running: service.nextSnoozeWake > 0
    repeat: true
    interval: Math.max(500, Math.min(60000, service.nextSnoozeWake - Date.now()))
    onTriggered: service.wakeDueSnoozes()
  }

  // ------------------------------------------------------------- Persistence
  FileView {
    id: policyFile
    path: service.policyPath
    printErrors: false
    watchChanges: false
    onLoaded: {
      try {
        service.policy = service.applyWebhookStats(Policy.normalizePolicy(JSON.parse(text())))
      } catch (e) {
        service.policy = Policy.defaultPolicy()
      }
    }
  }

  FileView {
    id: historyFile
    path: service.historyPath
    printErrors: false
    watchChanges: false
    onLoaded: {
      var raw = String(text() || "")
      if (!raw) return
      var lines = raw.split("\n")
      var loaded = []
      var cutoff = Date.now() - Math.max(1, service.keepDays) * 86400000
      for (var i = 0; i < lines.length; i++) {
        var ln = lines[i].trim()
        if (!ln) continue
        try {
          var item = JSON.parse(ln)
          if (!item || !item.key) continue
          if (Number(item.ts || 0) < cutoff) continue
          item = Policy.fromHistoryRecord(item, thumbDir)
          item.mediaLive = ""
          item.actions = []
          item.hasInlineReply = false
          loaded.push(item)
        } catch (e) {}
      }
      if (loaded.length > service.maxItems) {
        loaded = loaded.slice(0, service.maxItems)
      }
      service.entries = loaded
      pluginBridge.cleanEntries()
      service.pruneThumbs()
    }
  }

  Timer {
    id: saveHistoryDebounce
    interval: 800
    onTriggered: service.writeHistoryNow()
  }

  Timer {
    id: savePolicyDebounce
    interval: 250
    onTriggered: service.writePolicyNow()
  }

  AtomicFileWriter {
    id: historyWriter
    retryProvider: function() { return { path: service.historyPath, payload: service.buildHistoryPayload() } }
    onWriteSucceeded: service.historyPersistenceError = ""
    onWriteFailed: function(path, code, err) { service.historyPersistenceError = err }
  }

  AtomicFileWriter {
    id: workspaceStateWriter
    retryProvider: function() { return { path: service.workspaceStatePath, payload: service.buildWorkspaceStatePayload() } }
    onWriteSucceeded: service.workspacePersistenceError = ""
    onWriteFailed: function(path, code, err) { service.workspacePersistenceError = err }
  }

  // Serialized policy persistence -> quiet state -> shortcut sync pipeline.
  property var policyPersistQueue: null
  property var policyStepJob: null
  property bool policyWriteExited: false
  property bool policyWriteStderrDone: false
  property int policyWriteCode: 0
  property int policyWriteStatus: 0
  property bool policyWriteStarted: false

  property var shortcutsStepDone: null
  property bool shortcutsExited: false
  property bool shortcutsStderrDone: false
  property int shortcutsCode: 0
  property int shortcutsStatus: 0
  property bool shortcutsStarted: false

  function finishPolicyWriteIfReady() {
    if (!policyStepJob || !policyWriteExited || !policyWriteStderrDone) return
    var done = policyStepJob.done
    var ok = policyWriteCode === 0 && policyWriteStatus === 0
    var err = String(policyWriteStderr.text || "").trim()
    policyStepJob = null
    policyWriteExited = false
    policyWriteStderrDone = false
    if (!ok && !err) err = "Atomic write failed (" + policyWriteCode + ")"
    if (done) done(ok, err)
  }

  function startPolicyAtomicWrite(targetPath, payload, done) {
    policyStepJob = { path: targetPath, payload: payload, done: done }
    Qt.callLater(service.launchPolicyWrite)
  }

  function launchPolicyWrite() {
    if (!policyStepJob || policyWriteProcess.running) return
    policyWriteExited = false
    policyWriteStderrDone = false
    policyWriteCode = 0
    policyWriteStatus = 0
    policyWriteStarted = false
    policyWriteProcess.command = ["python3", "-c", historyWriter.atomicWriteScript, policyStepJob.path]
    policyWriteProcess.stdinEnabled = true
    policyWriteProcess.running = true
  }

  Process {
    id: policyWriteProcess
    stderr: StdioCollector {
      id: policyWriteStderr
      waitForEnd: true
      onStreamFinished: {
        service.policyWriteStderrDone = true
        service.finishPolicyWriteIfReady()
      }
    }
    onStarted: {
      service.policyWriteStarted = true
      service.policyWriteExited = false
      service.policyWriteStderrDone = false
      if (stdinEnabled && service.policyStepJob) {
        write(service.policyStepJob.payload)
        service.policyStepJob.payload = ""
        stdinEnabled = false
      }
    }
    onExited: function(code, status) {
      service.policyWriteCode = code
      service.policyWriteStatus = status
      service.policyWriteExited = true
      service.finishPolicyWriteIfReady()
    }
    onRunningChanged: {
      if (!running && service.policyStepJob && !service.policyWriteStarted && !service.policyWriteExited) {
        service.policyWriteCode = -1
        service.policyWriteStatus = 1
        service.policyWriteExited = true
        service.policyWriteStderrDone = true
        service.finishPolicyWriteIfReady()
      }
    }
  }

  function finishShortcutsSyncIfReady() {
    if (!shortcutsStepDone || !shortcutsExited || !shortcutsStderrDone) return
    var done = shortcutsStepDone
    var ok = shortcutsCode === 0 && shortcutsStatus === 0
    var err = String(shortcutsStderr.text || "").trim()
    shortcutsStepDone = null
    shortcutsExited = false
    shortcutsStderrDone = false
    if (!ok && !err) err = "Shortcut sync failed (" + shortcutsCode + ")"
    done(ok, err)
  }

  function startShortcutsSync(done) {
    shortcutsStepDone = done
    Qt.callLater(service.launchShortcutsSync)
  }

  function launchShortcutsSync() {
    if (!shortcutsStepDone || shortcutsSyncProcess.running) return
    shortcutsExited = false
    shortcutsStderrDone = false
    shortcutsCode = 0
    shortcutsStatus = 0
    shortcutsStarted = false
    shortcutsSyncProcess.command = [shortcutsHelper]
    shortcutsSyncProcess.running = true
  }

  Process {
    id: shortcutsSyncProcess
    stderr: StdioCollector {
      id: shortcutsStderr
      waitForEnd: true
      onStreamFinished: {
        service.shortcutsStderrDone = true
        service.finishShortcutsSyncIfReady()
      }
    }
    onStarted: {
      service.shortcutsStarted = true
      service.shortcutsExited = false
      service.shortcutsStderrDone = false
    }
    onExited: function(code, status) {
      service.shortcutsCode = code
      service.shortcutsStatus = status
      service.shortcutsExited = true
      service.finishShortcutsSyncIfReady()
    }
    onRunningChanged: {
      if (!running && service.shortcutsStepDone && !service.shortcutsStarted && !service.shortcutsExited) {
        service.shortcutsCode = -1
        service.shortcutsStatus = 1
        service.shortcutsExited = true
        service.shortcutsStderrDone = true
        service.finishShortcutsSyncIfReady()
      }
    }
  }

  Timer {
    id: policyRetryTimer
    repeat: false
    onTriggered: service.writePolicyNow()
  }

  function ensurePolicyPersistQueue() {
    if (policyPersistQueue) return policyPersistQueue
    policyPersistQueue = Policy.createPolicyPersistQueue({
      retryBaseMs: policyRetryBaseMs,
      retryMaxMs: policyRetryMaxMs,
      writePolicy: function(payload, done) {
        service.startPolicyAtomicWrite(service.policyPath, payload, done)
      },
      writeQuiet: function(payload, done) {
        service.startPolicyAtomicWrite(service.omarchyQuietPath, payload, done)
      },
      syncShortcuts: function(done) {
        service.startShortcutsSync(done)
      },
      scheduleRetry: function(delay) {
        policyRetryTimer.interval = Math.max(10, Math.min(service.policyRetryMaxMs, delay))
        policyRetryTimer.restart()
      },
      cancelRetry: function() {
        policyRetryTimer.stop()
      },
      onSyncedShortcuts: function(sig) {
        service.lastSyncedShortcuts = sig
      },
      onError: function(err) {
        service.policyPersistenceError = err
        if (err) console.warn("WatchOut policy persistence:", err)
      }
    })
    return policyPersistQueue
  }

  function shortcutsSignature(pol) {
    return Policy.shortcutsSignature(pol)
  }

  function syncShortcutsIfChanged() {
    if (shortcutsSignature(policy) === lastSyncedShortcuts) return
    writePolicyNow()
  }

  function setShortcut(kind, combo) {
    pushPolicyUndo()
    var next = Policy.normalizePolicy(policy)
    if (kind === "muteAll" || kind === "muteWorkspace") {
      next.shortcuts[kind] = Policy.normalizeShortcut(combo)
      policy = next
      savePolicy()
    }
  }

  function toggleMuteCurrentPage() {
    if (currentPage < 1 || currentPage > 6) return "none"
    toggleMutedPage(currentPage)
    var muted = policy.workspace.mutedPages.indexOf(currentPage) >= 0
    return muted ? ("muted:" + currentPage) : ("unmuted:" + currentPage)
  }

  function writePolicyNow() {
    ensurePolicyPersistQueue().enqueue({
      policyJson: JSON.stringify(policy, null, 2) + "\n",
      quietJson: JSON.stringify({ dnd: doNotDisturb }) + "\n",
      shortcutsSig: shortcutsSignature(policy)
    })
  }

  function pruneThumbs() {
    var count = 0
    var changed = false
    var next = entries.map(function(e) {
      if (!e.mediaThumb || ++count <= 100) return e
      removeThumb(e)
      changed = true
      return Object.assign({}, e, {mediaThumb:""})
    })
    if (changed) entries = next
    var keep = showMediaThumbnails ? entries.map(e => e.key + ".png") : []
    // A later grab may finish while the helper is starting.
    Quickshell.execDetached(["python3", "-c",
      "import pathlib,sys; d=pathlib.Path(sys.argv[1]); cutoff=int(sys.argv[2])*1000000; keep=set(sys.argv[3:]); [p.unlink(missing_ok=True) for p in d.glob('n-*-*.png') if p.name not in keep and p.stat().st_mtime_ns < cutoff]",
      thumbDir, String(Date.now())].concat(keep))
  }

  function buildHistoryPayload() {
    var lines = []
    var limit = Math.min(entries.length, Math.max(1, maxItems))
    for (var i = 0; i < limit; i++) {
      var e = entries[i]
      if (e.transient) continue
      lines.push(JSON.stringify(Policy.toHistoryRecord(e, thumbDir)))
    }
    return lines.join("\n") + (lines.length ? "\n" : "")
  }

  function writeHistoryNow() {
    pruneThumbs()
    historyWriter.submit(historyPath, buildHistoryPayload())
  }

  function savePolicy() { savePolicyDebounce.restart() }
  function saveHistory() { saveHistoryDebounce.restart() }

  // ------------------------------------------------------------- Policy API
  function cleanupExpiredMutes() {
    var now = Date.now()
    var changed = false
    var next = Policy.normalizePolicy(policy)
    if (next.globalMute.until > 0 && now >= next.globalMute.until) {
      next.globalMute.banners = false
      next.globalMute.sound = false
      next.globalMute.until = 0
      changed = true
    }
    var appKeys = Object.keys(next.apps)
    for (var i = 0; i < appKeys.length; i++) {
      var r = next.apps[appKeys[i]]
      if (r.until > 0 && now >= r.until) {
        r.muteBanners = false
        r.muteSound = false
        r.until = 0
        changed = true
      }
    }
    if (changed) {
      policy = next
      savePolicy()
    }
  }

  function setDoNotDisturb(value) {
    var on = !!value
    setGlobalMute(on, on, on ? "forever" : "none")
  }

  function setGlobalMute(muteBanners, muteSound, durationPreset) {
    var now = Date.now()
    var next = Policy.normalizePolicy(policy)
    next.globalMute.banners = !!muteBanners
    next.globalMute.sound = !!muteSound
    next.globalMute.until = (muteBanners || muteSound) ? Policy.durationToUntil(durationPreset || "forever", now) : 0
    policy = next
    nowTick = now
    if (next.globalMute.banners) banners = []
    savePolicy()
  }

  // An app named by the user, for senders that aren't in the Apps list (a
  // script using notify-send -a, say). Keyed by name, as those notifications are.
  // Returns "" or why it wasn't added.
  function addCustomApp(name) {
    var label = String(name || "").trim()
    if (!label) return "Enter the app's name"
    var ak = Policy.normalizeAppKey("", label)
    if (ak === "__proto__") return "That name can't be used"
    var lower = label.toLowerCase()
    for (var i = 0; i < knownApps.length; i++)
      if (knownApps[i].appKey === ak || String(knownApps[i].appName).toLowerCase() === lower)
        return knownApps[i].appName + " is already in your apps"
    for (var j = 0; j < installedApps.length; j++)
      if (installedApps[j].appKey === ak || String(installedApps[j].appName).toLowerCase() === lower)
        return installedApps[j].appName + " is already in Installed apps below"
    pushPolicyUndo()
    var next = Policy.normalizePolicy(policy)
    next.apps[ak] = { label: label, muteBanners: false, muteSound: false, until: 0, coalesce: "stack", custom: true }
    policy = next
    savePolicy()
    return ""
  }

  // Forget an app's rules and its Focus allowance.
  function removeAppRules(appKey) {
    var ak = Policy.normalizeAppKey(appKey, appKey)
    var next = Policy.normalizePolicy(policy)
    var idx = next.globalMute.allowApps.indexOf(ak)
    var hasRule = Object.prototype.hasOwnProperty.call(next.apps, ak)
    if (!hasRule && idx < 0) return
    pushPolicyUndo()
    delete next.apps[ak]
    if (idx >= 0) next.globalMute.allowApps.splice(idx, 1)
    policy = next
    savePolicy()
  }

  function toggleGlobalAllowApp(appKey) {
    pushPolicyUndo()
    var ak = Policy.normalizeAppKey(appKey, appKey)
    var next = Policy.normalizePolicy(policy)
    var idx = next.globalMute.allowApps.indexOf(ak)
    if (idx >= 0) next.globalMute.allowApps.splice(idx, 1)
    else next.globalMute.allowApps.push(ak)
    policy = next
    savePolicy()
  }

  function setAppMute(appKey, appName, muteBanners, muteSound, durationPreset) {
    pushPolicyUndo()
    var now = Date.now()
    var ak = Policy.normalizeAppKey(appKey, appName)
    var next = Policy.normalizePolicy(policy)
    var cur = Object.prototype.hasOwnProperty.call(next.apps, ak) ? next.apps[ak] : { label: appName || ak, muteBanners: false, muteSound: false, until: 0, coalesce: "stack" }
    cur.label = appName || cur.label || ak
    cur.muteBanners = !!muteBanners
    cur.muteSound = !!muteSound
    cur.until = (muteBanners || muteSound) ? Policy.durationToUntil(durationPreset || "1h", now) : 0
    next.apps[ak] = cur
    policy = next
    nowTick = now
    savePolicy()
  }

  function setAppCoalesce(appKey, appName, mode) {
    pushPolicyUndo()
    var ak = Policy.normalizeAppKey(appKey, appName)
    var next = Policy.normalizePolicy(policy)
    var cur = Object.prototype.hasOwnProperty.call(next.apps, ak) ? next.apps[ak] : { label: appName || ak, muteBanners: false, muteSound: false, until: 0, coalesce: "stack" }
    cur.label = appName || cur.label || ak
    cur.coalesce = mode === "latest" ? "latest" : "stack"
    next.apps[ak] = cur
    policy = next
    savePolicy()
  }

  function toggleProfile(profileId) {
    pushPolicyUndo()
    var next = Policy.normalizePolicy(policy)
    for (var i = 0; i < next.profiles.length; i++) {
      if (next.profiles[i].id === profileId) {
        next.profiles[i].enabled = !next.profiles[i].enabled
        break
      }
    }
    policy = next
    nowTick = Date.now()
    savePolicy()
  }

  function commitProfile(id, replacement) {
    pushPolicyUndo()
    policy = Policy.changeProfile(policy, id, replacement)
    nowTick = Date.now()
    savePolicy()
  }
  function upsertProfile(p) { commitProfile(p.id, p) }
  function put(section, patch) {
    pushPolicyUndo()
    var next = Policy.normalizePolicy(policy)
    next[section] = Object.assign({}, next[section], patch)
    policy = Policy.normalizePolicy(next)
    savePolicy()
  }
  // Reset keeps the bar icon and drawer layout: they are placement choices, not part of the drawer theme.
  // ------------------------------------------------------------- Custom bar icon
  // bin/bar-icon-import checks the file (PNG or SVG, size, shape, safe SVG)
  // and copies it into the state folder; nothing changes unless it passes.
  property bool barIconImporting: false
  property string barIconError: ""

  // Choose an icon with the desktop's file picker, or use `path` when given.
  function importBarIcon(path) {
    if (barIconImport.running) return
    barIconError = ""
    barIconImporting = true
    barIconImport.command = [
      decodeURIComponent(Qt.resolvedUrl("bin/bar-icon-import").toString().replace(/^file:\/\//, "")),
      "--dest", stateDir, path ? String(path) : "--pick"
    ]
    barIconImport.running = true
  }

  function finishBarIconImport(output) {
    barIconImporting = false
    var lines = String(output || "").trim().split("\n")
    var res = null
    try { res = JSON.parse(lines[lines.length - 1]) } catch (e) { res = null }
    if (!res) { barIconError = "The icon couldn't be imported"; return }
    if (res.cancelled) return
    if (res.error) { barIconError = String(res.error); return }
    if (res.path) put("design", { barIcon: "custom", customIcon: String(res.path) })
  }

  // Back to the drawn Bell, and the uploaded file is deleted.
  function removeCustomBarIcon() {
    var path = design.customIcon
    barIconError = ""
    put("design", { barIcon: "bell", customIcon: "" })
    if (Brand.isCustomIconPath(path)) Quickshell.execDetached(["rm", "-f", "--", path])
  }

  Process {
    id: barIconImport
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: service.finishBarIconImport(text)
    }
  }

  function resetDesign() { put("design", Policy.normalizeDesign({ barIcon: design.barIcon, customIcon: design.customIcon, drawerLayout: design.drawerLayout })) }
  readonly property var design: policy.design
  readonly property var densityMetrics: Policy.densityMetrics(design.density)

  // Card style (Settings › Appearance › Card style). Modern is WatchOut's own
  // design and the only style that uses Color mode. System follows the Omarchy
  // theme's own notification colors, corners and font, and updates when the
  // theme changes. Retro and Synthwave bring fixed palettes and a glow.
  readonly property string cardStyle: Policy.normalizeCardStyle(design.cardStyle)
  readonly property bool retroStyle: cardStyle === "retro"
  readonly property bool synthwaveStyle: cardStyle === "synthwave"
  readonly property bool systemStyle: cardStyle === "system"
  // Glow drawn around cards and their text. Transparent means no glow.
  readonly property color glowColor: retroStyle ? "#33ff66" : synthwaveStyle ? "#ff7edb" : "transparent"
  readonly property bool glow: retroStyle || synthwaveStyle
  // Glow strength, 0..1. Synthwave uses the Glow slider; Retro is fixed.
  readonly property real glowSpread: synthwaveStyle ? Number(design.glowAmount) / 100 : 0.4

  // Typography: Adwaita Sans for prose in Modern and Synthwave, the shell font in
  // System, and the terminal font everywhere in Retro. Commands always use mono.
  readonly property string uiFont: (retroStyle || systemStyle) ? Style.font.family : "Adwaita Sans"
  readonly property string monoFont: Style.font.family
  readonly property string iconFont: Style.font.family
  // The Settings window keeps the Modern font whatever the card style.
  readonly property string chromeFont: "Adwaita Sans"
  // Card corner radius in unscaled points (cards pass it through Style.space).
  readonly property real cardRadiusPt: retroStyle ? 0 : systemStyle ? Style.cornerRadius : densityMetrics.radius

  // Modern base colors from Color mode.
  readonly property color modernSurface: design.mode === "Custom" ? design.panel : design.mode === "Light" ? "#f4f5f9" : design.mode === "Dark" ? "#1a1b26" : Commons.Color.popups.background
  readonly property color modernInk: {
    if (design.mode === "Custom") return design.primary
    if (design.mode === "Light") return "#242942"
    if (design.mode === "Dark") return "#c0caf5"
    var themeInk = Commons.Color.popups.text
    return Policy.contrastRatio(themeInk, modernSurface) >= 7.0 ? themeInk : (Policy.luminance(modernSurface) > 0.179 ? "#242942" : "#c0caf5")
  }

  // Settings window colors: always Modern, so a card style never restyles Settings.
  readonly property ColorLadder chrome: ColorLadder {
    surface: service.modernSurface
    ink: service.modernInk
    card: service.design.mode === "Custom" ? service.design.card : null
    muted: service.design.mode === "Custom" ? service.design.muted : null
    accent: service.design.mode === "Custom" ? service.design.accent : service.design.mode === "Light" ? "#2e5cc9" : service.design.mode === "Dark" ? "#7aa2f7" : Commons.Color.accent
    danger: service.design.mode === "Custom" ? service.design.urgent : service.design.mode === "Light" ? "#bf2f4a" : service.design.mode === "Dark" ? "#f7768e" : Commons.Color.urgent
    adjustContrast: service.design.mode !== "Custom" && service.design.mode !== "Light" && service.design.mode !== "Dark"
  }
  // System: the colors the Omarchy shell uses for its own notifications.
  readonly property ColorLadder systemPalette: ColorLadder {
    readonly property color text: Commons.Color.notifications.text
    surface: Commons.Color.popups.background
    card: Commons.Color.notifications.background
    ink: Policy.contrastRatio(text, Commons.Color.notifications.background) >= 4.5 ? text
      : (Policy.luminance(Commons.Color.notifications.background) > 0.179 ? "#242942" : "#c0caf5")
    muted: Qt.darker(ink, 1.15)
    accent: Commons.Color.accent
    danger: Commons.Color.urgent
    warn: Commons.Color.warning
    adjustContrast: true
  }
  // Retro: green phosphor on black, amber for urgent.
  readonly property ColorLadder retroPalette: ColorLadder {
    surface: "#000000"
    card: "#030a04"
    ink: "#33ff66"
    muted: "#22c24c"
    accent: "#8dffa8"
    danger: "#ffb000"
    warn: "#e5ff4d"
    ok: "#33ff66"
    alt: "#5cffd6"
  }
  // Synthwave: neon pink, cyan and sunset yellow on deep purple.
  readonly property ColorLadder synthwavePalette: ColorLadder {
    surface: "#1b1426"
    card: "#2a2139"
    ink: "#f9f3ff"
    muted: "#c8b6e2"
    accent: "#ff7edb"
    danger: "#fe4450"
    warn: "#fede5d"
    ok: "#72f1b8"
    alt: "#36f9f6"
  }
  readonly property ColorLadder ladder: retroStyle ? retroPalette : synthwaveStyle ? synthwavePalette : systemStyle ? systemPalette : chrome

  // Card and drawer tokens, from the chosen card style.
  readonly property color surface: ladder.surface
  readonly property bool lightSurface: ladder.lightSurface
  readonly property color canvasSurface: ladder.canvasSurface
  readonly property color ink: ladder.ink
  readonly property color cardSurface: ladder.cardSurface
  readonly property color hoverSurface: ladder.hoverSurface
  readonly property color selectedSurface: ladder.selectedSurface
  readonly property color wellSurface: ladder.wellSurface
  readonly property color peekSurface1: ladder.peekSurface1
  readonly property color peekSurface2: ladder.peekSurface2
  readonly property color mutedInk: ladder.ink2
  readonly property color ink2: ladder.ink2
  readonly property color ink3: ladder.ink3
  readonly property color ink4: ladder.ink4
  readonly property color hairline: ladder.hairline
  readonly property color borderLine: ladder.borderLine
  readonly property color strongLine: ladder.strongLine
  readonly property color accentInk: ladder.accentInk
  readonly property color dangerInk: ladder.dangerInk
  readonly property color warnInk: ladder.warnInk
  readonly property color okInk: ladder.okInk
  readonly property color altInk: ladder.altInk
  readonly property color onAccent: ladder.onAccent
  readonly property color onDanger: ladder.onDanger
  readonly property color accentHover: ladder.accentHover
  readonly property color accentSoft: ladder.accentSoft
  readonly property color accentWash: ladder.accentWash
  readonly property color accentLine: ladder.accentLine
  readonly property color dangerSoft: ladder.dangerSoft
  readonly property color dangerWash: ladder.dangerWash
  readonly property color dangerLine: ladder.dangerLine
  readonly property color warnSoft: ladder.warnSoft
  readonly property color warnLine: ladder.warnLine
  readonly property color okSoft: ladder.okSoft
  readonly property color okLine: ladder.okLine
  readonly property color altSoft: ladder.altSoft

  // Drawer chrome. Off = floating mode: no drawer box, cards sit on the wallpaper.
  readonly property bool showDrawerBackground: design.showDrawerBackground !== false
  readonly property string openAnimation: String(design.openAnimation || "Fan")
  // Right | Left | Full screen (Settings › Appearance › Drawer layout).
  readonly property string drawerLayout: Policy.normalizeDrawerLayout(design.drawerLayout)
  // Drawer motion follows the Open animation setting, not Style.duration: this
  // desktop can run Hyprland with animations off (Style.duration -> 0) while the
  // user still wants the drawer to fan. "None" makes every drawer motion instant.
  function motion(ms) { return openAnimation === "None" ? 0 : ms }
  readonly property color drawerBase: design.drawerBgColor ? design.drawerBgColor : surface
  readonly property color drawerFill: showDrawerBackground
    ? Qt.rgba(drawerBase.r, drawerBase.g, drawerBase.b, drawerBase.a * Math.max(0, Math.min(100, Number(design.drawerOpacity))) / 100)
    : "transparent"
  readonly property color outline: {
    if (systemStyle) return Commons.Color.notifications.border
    if (retroStyle) return Util.alpha(ink, 0.55)
    if (synthwaveStyle) return Util.alpha(accentInk, 0.70)
    if (design.border === "None") return "transparent"
    if (design.border === "Custom") return Util.alpha(design.hex, 0.38)
    if (design.border === "Accent") return accentLine
    return lightSurface ? borderLine : hairline
  }

  function markSeen() {
    lastSeen = Date.now()
  }

  // Optional desktop tools. Features that need one degrade or hide when it is missing.
  property var tools: ({})
  property bool toolsProbed: false
  function hasTool(name) { return !!tools[name] }
  Process {
    id: toolProbe
    running: true
    command: ["sh", "-c", "for t in wl-copy hyprpicker tailscale omarchy-agent-prompt; do command -v \"$t\" >/dev/null 2>&1 && echo \"$t\"; done"]
    stdout: StdioCollector {
      onStreamFinished: {
        var found = {}
        String(text || "").split("\n").forEach(function(name) { if (name) found[name] = true })
        service.tools = found
        service.toolsProbed = true
      }
    }
  }

  // AI summary at the top of the drawer. bin/summarize-notifications asks
  // Omarchy's default agent for a few short lines in one headless, tool-less turn.
  readonly property string summarizer: decodeURIComponent(Qt.resolvedUrl("bin/summarize-notifications").toString().replace(/^file:\/\//, ""))
  readonly property string aiSummaryMode: Policy.normalizeAiSummary(design.aiSummary)
  readonly property string aiSummaryFingerprint: Policy.summaryFingerprint(activeEntries)
  readonly property int aiSummaryCount: Policy.summaryItems(activeEntries, 0).length
  property string aiSummaryText: ""
  property string aiSummaryError: ""
  property string aiSummaryAgent: ""
  property string aiSummaryFor: ""        // the notification set the text or error describes
  property string aiSummaryRequestFor: ""
  property bool aiSummaryBusy: false
  readonly property bool aiSummaryStale: aiSummaryFor !== "" && aiSummaryFor !== aiSummaryFingerprint
  onAiSummaryCountChanged: if (aiSummaryCount === 0) { aiSummaryText = ""; aiSummaryError = ""; aiSummaryFor = "" }

  function summarizeAll() {
    if (aiSummaryBusy || aiSummaryMode === "Off" || aiSummaryCount === 0) return
    aiSummaryRequestFor = aiSummaryFingerprint
    aiSummaryBusy = true
    summaryProcess.command = [summarizer, JSON.stringify(Policy.summaryItems(activeEntries, Date.now()))]
    summaryProcess.running = true
  }
  // Called when the drawer opens: summarize on its own once per notification set.
  function maybeAutoSummarize() {
    if (aiSummaryMode !== "Automatic" || aiSummaryCount < Policy.AI_SUMMARY_AUTO_MIN) return
    if (aiSummaryFor === aiSummaryFingerprint) return
    summarizeAll()
  }
  function dismissAiSummary() { aiSummaryText = ""; aiSummaryError = ""; aiSummaryFor = aiSummaryFingerprint }
  Process {
    id: summaryProcess
    stdout: StdioCollector {
      onStreamFinished: {
        var res = null
        try { res = JSON.parse(String(text || "")) } catch (e) { res = null }
        service.aiSummaryFor = service.aiSummaryRequestFor
        if (res && res.ok) {
          service.aiSummaryText = String(res.summary || "")
          service.aiSummaryAgent = String(res.agentName || res.agent || "")
          service.aiSummaryError = ""
        } else {
          service.aiSummaryError = res && res.error ? String(res.error) : "The summary failed."
        }
        service.aiSummaryBusy = false
      }
    }
    onExited: function(code) { if (code !== 0 && service.aiSummaryBusy) { service.aiSummaryError = "The summary failed."; service.aiSummaryFor = service.aiSummaryRequestFor; service.aiSummaryBusy = false } }
  }

  // Installed browser web app launchers ({id, name, icon, exec}), read only for
  // notifications from a site that has one (Teams, Outlook).
  function installedWebApps(host) {
    if (!Policy.webAppFamily(host)) return []
    var out = []
    var list = DesktopEntries.applications ? DesktopEntries.applications.values : []
    for (var i = 0; i < list.length; i++) {
      var de = list[i]
      if (!de || !Policy.isWebAppDesktopId(de.id)) continue
      var exec = de.execString !== undefined ? String(de.execString || "")
        : (de.command && de.command.length !== undefined ? Array.from(de.command).join(" ") : "")
      out.push({ id: String(de.id), name: String(de.name || ""), icon: String(de.icon || ""), exec: exec })
    }
    return out
  }

  function copyText(value) {
    if (!value) return
    if (!toolsProbed || hasTool("wl-copy")) Quickshell.execDetached(["wl-copy", "--", String(value)])
    else Quickshell.clipboardText = String(value)
  }

  function playSound(urgency, appKey) {
    var now = Date.now()
    var prev = Number(lastSoundByApp[appKey] || 0)
    if (now - prev < 8000) return
    lastSoundByApp[appKey] = now
    var file = urgency === 2
      ? "/usr/share/sounds/freedesktop/stereo/dialog-warning.oga"
      : "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga"
    Quickshell.execDetached(["pw-play", file])
  }

  // ------------------------------------------------------------- Notification Server
  NotificationServer {
    id: server
    keepOnReload: false
    imageSupported: true
    actionsSupported: true
    inlineReplySupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    persistenceSupported: true

    onNotification: function(notification) {
      service.handleIncoming(notification)
    }
  }

  function extractActions(notification) {
    var out = []
    var raw = notification.actions || []
    for (var i = 0; i < raw.length; i++) {
      var a = raw[i]
      if (!a) continue
      var id = String(a.identifier || "")
      if (!id || id === "default" || id === "inline-reply") continue
      out.push({ id: id, label: Policy.clampString(Policy.stripMarkup(a.text || id), 48) })
    }
    return out
  }

  function handleIncoming(notification) {
    if (!notification) return
    notification.tracked = true

    var now = Date.now()
    service.nowTick = now

    var hints = notification.hints || ({})
    var appName = Policy.displayAppName(notification.appName, notification.desktopEntry)
    var desktopEntry = String(notification.desktopEntry || "")
    var appKey = Policy.normalizeAppKey(desktopEntry, appName)
    var summary = Policy.clampString(Policy.stripMarkup(notification.summary || ""), 180)
    var body = Policy.clampString(Policy.stripMarkup(notification.body || ""), 800)
    var groupHint = hints["omarchy-group"] ? String(hints["omarchy-group"]) : ""
    var coalesceHint = hints["omarchy-coalesce"] ? String(hints["omarchy-coalesce"]) : ""
    var suppressSound = !!hints["suppress-sound"]
    var urgency = notification.urgency === NotificationUrgency.Critical ? 2
                : (notification.urgency === NotificationUrgency.Low ? 0 : 1)
    var actions = extractActions(notification)
    var commands = Security.parseExecActions(hints["omarchy-actions"]) || []
    commands.forEach((command, index) => actions.push({id:"omarchy-command-" + index, label:command.label}))
    var hasReply = !!notification.hasInlineReply
    var replyPlaceholder = String(notification.inlineReplyPlaceholder || "")
    var codes = Policy.extractCodes(summary, body)
    var isTransient = !!notification.transient && !hasReply && actions.length === 0

    var explicitPage = hints["omarchy-page"] !== undefined ? Number(hints["omarchy-page"]) : 0
    var sourcePage = (explicitPage >= 1 && explicitPage <= 6) ? explicitPage : resolveAppPage(desktopEntry, appName)

    var key = "n-" + (++keySeed) + "-" + now
    var entry = {
      key: key,
      dbusId: Number(notification.id || 0),
      replacesId: Number(notification.id || 0),
      app: appName,
      desktopEntry: desktopEntry,
      groupHint: groupHint,
      coalesceHint: coalesceHint,
      sourcePage: sourcePage,
      summary: summary,
      body: body,
      icon: String(notification.appIcon || ""),
      mediaThumb: "",
      urgency: urgency,
      ts: now,
      execArgv: Security.parseExecArgv(hints["omarchy-exec-argv"]),
      actions: actions,
      hasInlineReply: hasReply,
      inlineReplyPlaceholder: replyPlaceholder,
      codes: codes,
      transient: isTransient,
      resident: !!notification.resident,
      live: true,
      revision: 1,
      updateCount: 0,
      suppressSound: suppressSound
    }

    var img = Policy.classifyImage(String(notification.image || ""))
    entry.sourceHost = Policy.sourceHost(String(notification.body || ""))
    entry = Policy.resolveWebAppIdentity(entry, installedWebApps(entry.sourceHost))
    appKey = Policy.normalizeAppKey(entry.desktopEntry, entry.app)
    if (!entry.sourcePage) entry.sourcePage = resolveAppPage(entry.desktopEntry, entry.app)
    entry.category = String(hints.category || "")
    entry.source = Policy.entrySource(entry) || "desktop"
    entry.origin = hints["watchout-origin"] === "action" ? "action" : ""
    entry.webhookId = entry.source === "webhook" ? String(hints["watchout-webhook-id"] || "") : ""
    try { entry.actionEvidence = Policy.actionEvidence(JSON.parse(hints["watchout-action-evidence"] || "[]")) }
    catch (_) { entry.actionEvidence = [] }
    entry.mediaHint = !!hints["omarchy-media"]
    entry.isMedia = Policy.classifyMedia(entry)
    entry.quiet = entry.isMedia
    entry.playerKey = entry.isMedia ? (entry.sourceHost || appKey) + "::now-playing" : ""
    if (entry.isMedia) {
      entry.groupHint = "now-playing"
      if (entry.sourceHost && entry.body.startsWith(entry.sourceHost)) entry.body = entry.body.slice(entry.sourceHost.length).trim()
    }
    if (!entry.icon && img.kind === "icon") entry.icon = img.value
    entry.mediaLive = !codes.length && img.kind === "live" ? img.value : ""
    entry.mediaFile = codes.length ? "" : Policy.localImagePath(hints["image-path"] || hints.image_path) || (img.kind === "file" ? img.value : "")
    entry.mediaKind = entry.mediaLive || entry.mediaFile ? (entry.isMedia ? "art" : "image") : ""
    // Track sender closure so actions immediately disable when sender withdraws
    notification.closed.connect(function() {
      service.markClosed(key)
    })

    // Check in-place coalescing or replacement
    entry.pluginDecision = pluginBridge.decide(entry,appKey)
    var replacedIndex = -1
    var nextEntries = entries.slice()
    for (var i = 0; i < nextEntries.length; i++) {
      if (Policy.shouldCoalesce(entry, nextEntries[i], policy, now)) {
        replacedIndex = i
        break
      }
    }

    var isCoalescedUpdate = replacedIndex >= 0
    if (isCoalescedUpdate) {
      var prev = nextEntries[replacedIndex]
      removeThumb(prev)
      var oldKey = prev.key
      if (liveRefs[oldKey] && liveRefs[oldKey] !== notification) {
        try { liveRefs[oldKey].dismiss() } catch (e) {}
        delete liveRefs[oldKey]
      }
      entry.revision = Number(prev.revision || 1) + 1
      entry.updateCount = Number(prev.updateCount || 0) + 1
      nextEntries.splice(replacedIndex, 1)
      dismissBanner(oldKey)
    }

    liveRefs[key] = notification
    publishEntry(entry,nextEntries,isCoalescedUpdate,now)
  }

  function showActionResult(summary,body) {
    var now = Date.now()
    var result = {key:"n-" + (++keySeed) + "-" + now, source:"desktop", origin:"action",
      app:"WatchOut", summary:summary, body:body, urgency:1, ts:now, sourcePage:0,
      actions:[], codes:[], live:false, isMedia:false, hasInlineReply:false, updateCount:0}
    publishEntry(result,entries.slice(),false,now)
  }

  function publishEntry(entry,nextEntries,isCoalescedUpdate,now) {
    nextEntries.unshift(entry)
    var ev = Policy.evictEntries(nextEntries, maxItems)
    for (var ei = 0; ei < ev.evicted.length; ei++) {
      var dropped = ev.evicted[ei]
      if (!dropped) continue
      if (typeof liveRefs === "object" && liveRefs && liveRefs[dropped.key]) {
        var droppedRef = liveRefs[dropped.key]
        delete liveRefs[dropped.key]
        try { droppedRef.dismiss() } catch (err) {}
      }
      if (typeof dismissBanner === "function") dismissBanner(dropped.key)
      removeThumb(dropped)
    }
    entries = ev.kept
    var keptEntry = false
    for (var ki = 0; ki < entries.length; ki++) {
      if (entries[ki].key === entry.key) { keptEntry = true; break }
    }
    if (!entry.transient) saveHistory()

    if (!isCoalescedUpdate && !entry.pluginOwner) automaticActions(entry)

    // Evaluate delivery policy
    var decision = Policy.evaluateDelivery(entry, policy, now, soundEnabled, service.currentPage)
    var overrides = entry.pluginDecision || pluginBridge.decide(entry,pluginAppKey(entry))
    if (overrides.banner !== undefined) decision.showBanner = overrides.banner
    if (overrides.sound !== undefined) decision.playSound = overrides.sound
    decision.showBanner = keptEntry && decision.showBanner
    if (decision.showBanner) {
      var isAsk = entry.hasInlineReply || entry.actions.length > 0 || entry.urgency === 2
      var timeoutMs = Policy.bannerTimeoutMs({ isMedia: entry.isMedia, isAsk: isAsk, durationMs: bannerDurationMs, keepUntilActed: keepBannersUntilActed })
      showBanner(entry.key, timeoutMs > 0 ? (now + timeoutMs) : 0)
    }
    if ((!entry.quiet || overrides.sound === true) && decision.playSound && !isCoalescedUpdate) {
      playSound(entry.urgency, Policy.normalizeAppKey(entry.desktopEntry,entry.app))
    }
    if (!entry.pluginOwner) pluginBridge.event(entry,isCoalescedUpdate,Object.assign({},decision,{
      coalesce:overrides.coalesce || "", owners:overrides.owners || {}, playSound:decision.playSound && !isCoalescedUpdate && (!entry.quiet || overrides.sound === true)
    }))
  }

  function defaultSnoozeMinutes() {
    return Policy.clampSnoozeMinutes((policy.general || {}).defaultSnoozeMin)
  }

  // Hides entries from the banner and the center until the snooze is due.
  function snoozeEntries(keys, minutes) {
    var list = (keys || []).filter(function(k) { return !!k })
    if (!list.length) return
    var m = minutes === undefined || minutes === null ? defaultSnoozeMinutes() : Policy.clampSnoozeMinutes(minutes)
    entries = Policy.applySnooze(entries, list, m, Date.now())
    list.forEach(dismissBanner)
    saveHistory()
  }

  function wakeDueSnoozes() {
    var now = Date.now()
    var res = Policy.wakeSnoozed(entries, now)
    if (!res.woken.length) return
    entries = res.entries
    nowTick = now
    saveHistory()
    for (var i = 0; i < res.woken.length; i++) {
      var e = entryByKey(res.woken[i])
      if (!e) continue
      var decision = Policy.evaluateDelivery(e, policy, now, soundEnabled, service.currentPage)
      if (decision.showBanner) {
        var isAsk = !!e.live && (!!e.hasInlineReply || (Array.isArray(e.actions) && e.actions.length > 0) || Number(e.urgency) === 2)
        var timeoutMs = Policy.bannerTimeoutMs({ isMedia: e.isMedia, isAsk: isAsk, durationMs: bannerDurationMs, keepUntilActed: keepBannersUntilActed })
        showBanner(e.key, timeoutMs > 0 ? now + timeoutMs : 0)
      }
      if (!e.quiet && decision.playSound && i === 0) playSound(Number(e.urgency || 1), Policy.normalizeAppKey(e.desktopEntry, e.app))
    }
  }

  function holdBanner(key) { banners = banners.map(b => b.key === key ? {key:key, expiresAt:0} : b) }

  function showBanner(key, expiresAt) {
    var entry = entryByKey(key)
    if (!entry || Policy.isSnoozed(entry, Date.now())) return
    var next = banners.filter(function(b) { return b.key !== key })
    next.unshift({ key: key, expiresAt: expiresAt })
    if (next.length > 3) next = next.slice(0, 3)
    banners = next
  }

  function dismissBanner(key) {
    var next = banners.filter(function(b) { return b.key !== key })
    if (next.length !== banners.length) banners = next
  }

  function entryByKey(key) {
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].key === key) return entries[i]
    }
    return null
  }

  function markClosed(key) {
    delete liveRefs[key]
    dismissBanner(key)
    var changed = false
    var next = entries.slice()
    for (var i = 0; i < next.length; i++) {
      if (next[i].key === key && next[i].live) {
        var copy = Object.assign({}, next[i])
        copy.live = false
        copy.mediaLive = ""
        copy.actions = []
        copy.hasInlineReply = false
        next[i] = copy
        changed = true
        break
      }
    }
    if (changed) {
      entries = next
      saveHistory()
    }
  }

  // ------------------------------------------------------------- Interactive Actions
  function invokeAction(key, actionId) {
    var ref = liveRefs[key]
    if (!ref) return false
    var commands = Security.parseExecActions((ref.hints || {})["omarchy-actions"]) || []
    for (var j = 0; j < commands.length; j++) {
      if (actionId === "omarchy-command-" + j) {
        Quickshell.execDetached(commands[j].argv)
        dismissBanner(key)
        return true
      }
    }
    var raw = ref.actions || []
    for (var i = 0; i < raw.length; i++) {
      if (String(raw[i].identifier || "") === String(actionId)) {
        try {
          var approval = actionId === "approve" || actionId === "decline"
          var entry = approval ? entryByKey(key) : null
          if (entry && !Policy.isCursorApproval(entry)) entry = null
          if (entry && entry.pluginAnswered) return false
          if (entry) entry.pluginAnswered = true
          raw[i].invoke()
        } catch (e) { if (entry) entry.pluginAnswered = false; return false }
        if (!ref.resident) {
          dismissBanner(key)
          markClosed(key)
        }
        return true
      }
    }
    return false
  }

  function sendReply(key, text) {
    var payload = String(text || "").trim().slice(0, 500)
    if (!payload) return false
    var ref = liveRefs[key]
    if (!ref || !ref.hasInlineReply) return false
    try {
      ref.sendInlineReply(payload)
    } catch (e) {
      return false
    }
    if (!ref.resident) {
      dismissBanner(key)
      markClosed(key)
    }
    return true
  }

  function focusEntryApp(entry) {
    if (!entry) return
    var argv = Security.parseExecArgv(entry.execArgv)
    if (argv) {
      Quickshell.execDetached(argv)
      dismissBanner(entry.key)
      return
    }
    var ref = liveRefs[entry.key]
    if (ref) {
      var raw = ref.actions || []
      for (var i = 0; i < raw.length; i++) {
        if (String(raw[i].identifier || "") === "default") {
          try { raw[i].invoke() } catch (e) {}
          dismissBanner(entry.key)
          return
        }
      }
    }
    if (Policy.isCursorApproval(entry)) {
      Quickshell.execDetached(["omarchy-launch-or-focus", "^cursor$", "--", "cursor"])
      dismissBanner(entry.key)
      return
    }
    var de = String(entry.desktopEntry || "").trim()
    var pwaMatch = Policy.isWebAppDesktopId(de) ? /^[a-z]+-([a-p]{32})-/i.exec(de) : null
    if (pwaMatch) {
      Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "class:(?i)crx__" + pwaMatch[1]])
      return
    }
    var target = String(entry.desktopEntry || entry.app || "").trim().toLowerCase()
    if (target) {
      Quickshell.execDetached(["hyprctl", "dispatch", "focuswindow", "class:(?i)" + target])
    }
    // A click counts as acting on it, so a banner kept until acted on goes away.
    dismissBanner(entry.key)
  }

  function clearOne(key) {
    var ref = liveRefs[key]
    if (ref) {
      delete liveRefs[key]
      try { ref.dismiss() } catch (e) {}
    }
    dismissBanner(key)
    entries.filter(e => e.key === key).forEach(removeThumb)
    entries = entries.filter(function(e) { return e.key !== key })
    saveHistory()
  }

  function clearGroup(groupKey) {
    var keep = []
    for (var i = 0; i < entries.length; i++) {
      var e = entries[i]
      if (Policy.groupKeyFor(e) === groupKey) {
        var ref = liveRefs[e.key]
        if (ref) {
          delete liveRefs[e.key]
          try { ref.dismiss() } catch (err) {}
        }
        dismissBanner(e.key)
      } else {
        keep.push(e)
      }
    }
    entries.filter(e => keep.indexOf(e) < 0).forEach(removeThumb)
    entries = keep
    saveHistory()
  }

  function clearAll() {
    var keys = Object.keys(liveRefs)
    for (var i = 0; i < keys.length; i++) {
      try { liveRefs[keys[i]].dismiss() } catch (e) {}
    }
    liveRefs = ({})
    banners = []
    entries.forEach(removeThumb)
    entries = []
    saveHistory()
  }

  // ------------------------------------------------------------- Live Toast Banner Overlay
  Variants {
    model: Quickshell.screens
    delegate: PanelWindow {
      id: toastWin
      required property var modelData
      screen: modelData

      readonly property bool isTargetScreen: String(modelData.name) === service.bannerDisplayName
      readonly property bool hasBanners: isTargetScreen && service.banners.length > 0 && !service.centerOpen

      visible: hasBanners
      color: "transparent"
      WlrLayershell.namespace: "kudos-notifications-toast"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: service.bannerInputFocused ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore

      anchors {
        top: true
        right: true
      }
      margins {
        top: Style.bar.sizeHorizontal + Style.gapsOut + Style.space(6)
        right: Style.gapsOut + Style.space(6)
      }

      implicitWidth: Style.space(380)
      implicitHeight: toastCol.implicitHeight

      Column {
        id: toastCol
        width: parent.width
        spacing: Style.space(service.design.gap)

        Repeater {
          model: toastWin.hasBanners ? service.banners : []
          delegate: Item {
            id: bannerSlot
            required property var modelData
            readonly property var entryObj: service.entryByKey(modelData.key)
            width: toastCol.width
            implicitHeight: bannerCard.implicitHeight
            visible: entryObj !== null

            NotificationCard {
              id: bannerCard
              anchors.left: parent.left
              anchors.right: parent.right
              entry: bannerSlot.entryObj || ({})
              service: rootService
              strings: strings
              now: rootService.nowTick
              compact: true
              showBody: rootService.showBody
              isBanner: true

              onCardClicked: rootService.focusEntryApp(bannerSlot.entryObj)
              onClearRequested: rootService.clearOne(modelData.key)
              onHidePopupRequested: rootService.dismissBanner(modelData.key)
              onSnoozeRequested: function(minutes) { rootService.snoozeEntries([modelData.key], minutes) }
              onMuteAppRequested: {
                if (bannerSlot.entryObj) {
                  rootService.setAppMute(
                    Policy.normalizeAppKey(bannerSlot.entryObj.desktopEntry, bannerSlot.entryObj.app),
                    bannerSlot.entryObj.app,
                    true, true, "1h"
                  )
                  rootService.dismissBanner(modelData.key)
                }
              }
              onActionTriggered: function(actionId) { rootService.invokeAction(modelData.key, actionId) }
              onReplySubmitted: function(text) { rootService.sendReply(modelData.key, text) }
              onReplyFocusChanged: function(focused) { rootService.bannerInputFocused = focused }
            }
          }
        }
      }
    }
  }

  // ------------------------------------------------------------- IPC Compatibility
  ShellIpc {
    target: "notifications"

    function flushHistory(): string { service.writeHistoryNow(); return "ok" }
    function setMediaThumbnails(on: string): string { service.showMediaThumbnails = on === "true"; return "ok" }
    function ping(): string { return "ok" }
    function isDnd(): string { return service.doNotDisturb ? "on" : "off" }
    function toggleDnd(): string {
      service.setDoNotDisturb(!service.doNotDisturb)
      return isDnd()
    }
    function setDnd(value: string): string {
      var v = String(value || "").toLowerCase()
      service.setDoNotDisturb(v === "true" || v === "1" || v === "on" || v === "yes")
      return isDnd()
    }
    function dismissOne(): string {
      if (service.banners.length > 0) {
        service.dismissBanner(service.banners[0].key)
        return "ok"
      }
      return "none"
    }
    function dismissAll(): string {
      service.banners = []
      return "ok"
    }
    function clearAll(): string {
      service.clearAll()
      return "ok"
    }
    function muteApp(appKey: string, mode: string, duration: string): string {
      var m = String(mode || "both").toLowerCase()
      service.setAppMute(appKey, appKey, m === "banners" || m === "both", m === "sound" || m === "both", duration || "1h")
      return "ok"
    }
    function muteGlobal(mode: string, duration: string): string {
      var m = String(mode || "both").toLowerCase()
      service.setGlobalMute(m === "banners" || m === "both", m === "sound" || m === "both", duration || "forever")
      return "ok"
    }
    function pluginCommand(owner: string, command: string): string {
      pluginBridge.manage("command",owner,{command:command})
      return "ok"
    }
    function toggleProfile(profileId: string): string {
      service.toggleProfile(profileId)
      return "ok"
    }
    function invokeLatestAction(actionId: string): string {
      for (var i = 0; i < service.entries.length; i++) {
        if (service.entries[i].live && service.invokeAction(service.entries[i].key, actionId)) {
          return "ok"
        }
      }
      return "none"
    }
    function replyLatest(text: string): string {
      for (var i = 0; i < service.entries.length; i++) {
        if (service.entries[i].live && service.entries[i].hasInlineReply && service.sendReply(service.entries[i].key, text)) {
          return "ok"
        }
      }
      return "none"
    }
    function setWorkspaceScope(scope: string): string {
      var s = String(scope || "").toLowerCase()
      service.setCurrentPageOnly(s === "current" || s === "page" || s === "true" || s === "1")
      return service.policy.workspace.currentPageOnly ? "current" : "all"
    }
    function toggleMutePage(page: string): string {
      service.toggleMutedPage(Number(page))
      return JSON.stringify(service.policy.workspace.mutedPages)
    }
    function toggleMuteCurrentPage(): string {
      return service.toggleMuteCurrentPage()
    }
    function setSwitcherBadges(on: string): string {
      var v = String(on || "").toLowerCase()
      service.setShowOnSwitcher(v === "true" || v === "1" || v === "on" || v === "yes")
      return service.policy.workspace.showOnSwitcher ? "on" : "off"
    }
    function workspaceState(): string {
      return JSON.stringify(Policy.summarizeWorkspaceUnread(service.activeEntries, service.lastSeen, service.policy))
    }
    function state(): string {
      return JSON.stringify({
        entries: service.entries.length,
        banners: service.banners.length,
        unread: service.unreadCount,
        pendingAsks: service.pendingAskCount,
        dnd: service.doNotDisturb,
        status: service.statusSummary
      })
    }
  }

  // Standalone Settings Window (one shared FloatingWindow across all monitors)
  LazyLoader {
    id: settingsWindowLoader
    active: service.settingsWindowOpen
    component: SettingsWindow {
      service: rootService
    }
  }

  ShellIpc {
    target: "kudos.notifications.settings"
    function open(tab: string): string {
      service.openSettings(tab)
      return "ok"
    }
    // Scriptable Funnel control: omarchy-shell kudos.notifications.settings startFunnel
    function startFunnel(): string { service.startFunnel(); return "started" }
    function stopFunnel(): string { service.stopFunnel(); return "stopping" }
    // Bar icon family, the same setting as Settings › Appearance › Bar icon:
    // omarchy-shell kudos.notifications.settings barIcon eye   (bell | eye | radar)
    function barIcon(name: string): string {
      service.put("design", { barIcon: Policy.normalizeBarIcon(name) })
      return service.design.barIcon
    }
    // Drawer layout, the same setting as Settings › Appearance › Drawer layout:
    // omarchy-shell kudos.notifications.settings drawerLayout left   (right | left | full)
    function drawerLayout(name: string): string {
      service.put("design", { drawerLayout: Policy.normalizeDrawerLayout(name) })
      return service.design.drawerLayout
    }
    // Card style, the same setting as Settings › Appearance › Card style:
    // omarchy-shell kudos.notifications.settings cardStyle retro   (modern | system | retro | synthwave)
    function cardStyle(name: string): string {
      service.put("design", { cardStyle: Policy.normalizeCardStyle(name) })
      return service.cardStyle
    }
    function webhookState(): string {
      return JSON.stringify({ status: service.webhookStatus, baseUrl: service.policy.webhooks.baseUrl,
                              funnelBusy: service.funnelBusy, funnelError: service.funnelError })
    }
    function close(): string {
      service.closeSettings()
      return "ok"
    }
  }

  Component.onCompleted: {
    Quickshell.execDetached(["mkdir","-p","-m","700","--",thumbDir])
    Store.set(service)
  }

  Component.onDestruction: {
    Store.clear(service)
  }
}
