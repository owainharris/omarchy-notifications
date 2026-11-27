// Index exact app matches once. Broad rules and the app's own list retain
// their original order, even when plugins interleave the two kinds of rule.
function compile(rows) {
  var index = {all:[], apps:Object.create(null)}
  var order = 0
  for (var row of rows) {
    if (!row.enabled || row.error) continue
    for (var rule of row.manifest.rules) {
      var key = rule.match.appKey
      var list = index.all
      if (key !== undefined) {
        if (!index.apps[key]) index.apps[key] = []
        list = index.apps[key]
      }
      list.push({order:order++,owner:row.manifest.name,id:row.manifest.id,
        match:rule.match,decisions:Object.entries(rule.decide)})
    }
  }
  return index
}

function decide(index, entry, appKey) {
  var result = {owners:{},ownerIds:{}}
  var general = index.all
  var specific = index.apps[appKey] || []
  var g = 0, s = 0, missing = 3
  while (g < general.length || s < specific.length) {
    var rule = s >= specific.length || (g < general.length && general[g].order < specific[s].order)
      ? general[g++] : specific[s++]
    var m = rule.match
    if ((m.category !== undefined && m.category !== entry.category) ||
        (m.source !== undefined && m.source !== entry.source) ||
        (m.urgency !== undefined && m.urgency !== entry.urgency) ||
        (m.isMedia !== undefined && m.isMedia !== entry.isMedia)) continue
    for (var decision of rule.decisions) {
      var field = decision[0]
      if (result[field] !== undefined) continue
      result[field] = decision[1]
      result.owners[field] = rule.owner
      result.ownerIds[field] = rule.id
      if (--missing === 0) return result
    }
  }
  return result
}

function clipText(value, limit) {
  if (value === undefined || value === null) return ""
  var text = String(value)
  return text.length > limit ? text.slice(0, limit) : text
}

function boundDecision(decision) {
  var d = decision && typeof decision === "object" ? decision : {}
  var owners = {}
  if (d.owners && typeof d.owners === "object") {
    for (var key of ["banner", "sound", "coalesce"]) {
      if (d.owners[key] !== undefined) owners[key] = clipText(d.owners[key], 160)
    }
  }
  return {
    showBanner: !!d.showBanner,
    playSound: !!d.playSound,
    reason: clipText(d.reason, 160),
    activeSource: clipText(d.activeSource, 64),
    profileName: clipText(d.profileName, 160),
    coalesce: clipText(d.coalesce, 32),
    owners: owners
  }
}

function buildEvent(sessions, entry, updated, appKey, decision) {
  var e = entry || {}
  var rawActions = Array.isArray(e.actions) ? e.actions : []
  var actions = rawActions.slice(0, 32).map(function(a) {
    var item = a || {}
    return { id: clipText(item.id, 80), label: clipText(item.label, 160) }
  })
  return {
    op: "event",
    sessions: Array.isArray(sessions) ? sessions.slice(0, 64).map(function(s) { return clipText(s, 128) }) : [],
    name: updated ? "notification.updated" : "notification.created",
    data: {
      key: clipText(e.key, 256),
      revision: Number(e.revision || 1),
      appKey: clipText(appKey, 256),
      source: clipText(e.source, 64),
      category: clipText(e.category, 128),
      isMedia: !!e.isMedia,
      urgency: Number(e.urgency || 0),
      summary: clipText(e.summary, 1024),
      body: clipText(e.body, 8192),
      actions: actions,
      decisions: boundDecision(decision)
    }
  }
}

function recordGuard(revoked, removing, op, owner, row, fields, ticket, brokerEpoch) {
  var instance = row && row.instance ? String(row.instance) : ""
  if (op === "approval" && fields && !fields.enabled) {
    revoked[owner] = { ticket: ticket, epoch: brokerEpoch, instance: instance }
  }
  if (op === "remove" || op === "toggle" || op === "restart") {
    var revoking = op === "remove" || (op === "toggle" && !!(row && row.enabled))
    var prev = removing[owner]
    var keepOp = op
    var keepRevoking = revoking
    if (prev && prev.revoking) {
      keepRevoking = true
      if (prev.op === "remove" || !revoking) keepOp = prev.op
    }
    removing[owner] = {
      ticket: ticket,
      epoch: brokerEpoch,
      op: keepOp,
      instance: instance || (prev ? prev.instance : ""),
      revoking: keepRevoking
    }
  }
}

function acknowledgeGuards(revoked, removing, acknowledged) {
  if (acknowledged === undefined || acknowledged === null) return
  for (var guards of [revoked, removing]) {
    for (var owner of Object.keys(guards)) {
      if (guards[owner] && guards[owner].ticket === acknowledged) delete guards[owner]
    }
  }
}

function reconcileGuards(revoked, removing, rows, brokerEpoch, canSend) {
  var allowReplay = canSend !== false
  var byOwner = Object.create(null)
  for (var row of rows || []) {
    if (row && row.manifest && row.manifest.id) byOwner[row.manifest.id] = row
  }
  var replay = []
  var replayingRemove = Object.create(null)
  for (var owner of Object.keys(removing)) {
    var guard = removing[owner]
    if (!guard || guard.epoch >= brokerEpoch) continue
    var installed = byOwner[owner]
    var sameInstance = !!(installed && (!guard.instance || installed.instance === guard.instance))
    var needsRemove = sameInstance && guard.revoking && guard.op === "remove"
    var needsDisable = sameInstance && guard.revoking && guard.op === "toggle" && installed.enabled
    if (needsRemove || needsDisable) {
      if (!allowReplay) continue
      delete removing[owner]
      if (needsRemove) {
        replayingRemove[owner] = true
        replay.push({ op: "remove", owner: owner })
      } else {
        replay.push({ op: "toggle", owner: owner })
      }
    } else {
      delete removing[owner]
    }
  }
  for (var revokedOwner of Object.keys(revoked)) {
    var revGuard = revoked[revokedOwner]
    if (!revGuard || revGuard.epoch >= brokerEpoch) continue
    if (replayingRemove[revokedOwner]) {
      delete revoked[revokedOwner]
      continue
    }
    var current = byOwner[revokedOwner]
    var same = !!(current && (!revGuard.instance || current.instance === revGuard.instance))
    if (same && current.approval) {
      if (!allowReplay) continue
      delete revoked[revokedOwner]
      var approval = { op: "approval", owner: revokedOwner, fields: { enabled: false } }
      var disable = replay.findIndex(item => item.owner === revokedOwner && item.op === "toggle")
      if (disable >= 0) replay.splice(disable, 0, approval)
      else replay.push(approval)
    } else {
      delete revoked[revokedOwner]
    }
  }
  return replay
}
