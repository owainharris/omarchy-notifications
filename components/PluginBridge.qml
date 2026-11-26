import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../lib/PluginRules.js" as Rules

Item {
  id: bridge
  required property var service
  property var rows: []
  property var viewModels: ({})
  property var review: null
  property string status: ""
  property string pending: ""
  property string findings: ""
  property bool received: false
  property int serial: 0
  property var revoked: ({})
  property var removing: ({})
  function send(message) {
    if (!broker.running) { status = "Plugin host unavailable"; return }
    broker.write(JSON.stringify(message) + "\n")
  }
  function manage(op, owner, fields) {
    var ticket = ++serial
    var row = rows.find(r => r.manifest.id === owner)
    if (op === "command" && (!row || !active(row))) return
    if (op === "approval" && !fields.enabled) revoked[owner] = ticket
    if (op === "remove" || op === "toggle" || op === "restart") removing[owner] = ticket
    send(Object.assign({op:op,owner:owner,ticket:ticket,session:row ? row.session : ""},fields || {}))
  }
  function stage(path) {
    review = null
    findings = ""
    status = "Checking files"
    send({op:"stage",path:path})
  }
  function active(row) { return row.enabled && !row.error }
  readonly property var compiled: Rules.compile(rows)
  function decide(entry, appKey) { return Rules.decide(compiled,entry,appKey) }
  function event(entry, updated, decision) {
    var sessions = rows.filter(r => active(r) && r.manifest.entrypoint).map(r => r.session)
    if (!sessions.length) return
    send({op:"event",sessions:sessions,name:updated ? "notification.updated" : "notification.created",
      data:{key:entry.key,revision:entry.revision || 1,appKey:service.pluginAppKey(entry),
        source:entry.source,category:entry.category,isMedia:!!entry.isMedia,urgency:entry.urgency,
        summary:entry.summary,body:entry.body,actions:(entry.actions || []).slice(0,32).map(a => ({id:String(a.id).slice(0,80),label:a.label})),decisions:decision}})
  }
  function cleanEntries() {
    if (!received) return
    service.entries.filter(e => e.pluginOwner && !rows.some(r => r.manifest.id === e.pluginOwner && (!e.pluginInstance || r.instance === e.pluginInstance)))
      .forEach(e => service.clearOne(e.key))
  }
  function message(msg) {
    if (msg.rows !== undefined) {
      var nextModels = {}
      for (var installed of msg.rows) nextModels[installed.session] = installed.models
      viewModels = nextModels
      rows = msg.rows
      received = true
      cleanEntries()
    }
    if (msg.status !== undefined) {
      status = msg.status
      for (var guards of [revoked,removing])
        for (var owner of Object.keys(guards)) if (guards[owner] === msg.acknowledged) delete guards[owner]
    }
    if (msg.review !== undefined) review = msg.review
    if (msg.modelUpdate) {
      var update = msg.modelUpdate
      if (viewModels[update.session]) {
        var next = Object.assign({},viewModels)
        next[update.session] = Object.assign({},viewModels[update.session])
        next[update.session][update.id] = update.value
        viewModels = next
      }
    }
    if (msg.pending !== undefined) pending = msg.pending
    if (msg.findings && review && msg.findings.digest === review.digest)
      findings = msg.findings.text + "\nSkipped files: " + (msg.findings.skipped.join(", ") || "none")
    if (!msg.effect) return
    var row = rows.find(r => r.manifest.id === msg.owner && r.session === msg.generation && active(r))
    var reply = {op:"reply",owner:msg.owner,generation:msg.generation,request:msg.request}
    if (!row || removing[msg.owner]) reply.error = "stale"
    else if (msg.effect === "notifications.post") reply.value = service.pluginPost(msg.owner,row.instance,msg.args[0])
    else if (!row.approval || revoked[msg.owner] || row.approvalEpoch !== msg.approvalEpoch) reply.error = "denied"
    else if (service.pluginResolve(msg.args[0],msg.args[1],msg.args[2])) reply.value = true
    else reply.error = "stale"
    send(reply)
  }
  Process {
    id: broker
    command: [decodeURIComponent(Qt.resolvedUrl("../bin/plugin-host").toString().slice(7))]
    stdinEnabled: true
    running: true
    stdout: SplitParser { onRead: line => bridge.message(JSON.parse(line)) }
    onExited: (code,status) => {
      bridge.rows = []
      bridge.received = false
      bridge.status = "Plugin host stopped (" + code + ")"
      retry.start()
    }
  }
  Timer { id: retry; interval: 1500; onTriggered: broker.running = true }
}
