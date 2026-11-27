import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import path from "node:path"
import vm from "node:vm"

const root = path.join(import.meta.dirname, "..")
const rulesSrc = fs.readFileSync(path.join(root, "lib/PluginRules.js"), "utf8")

function loadRules() {
  const sandbox = { Array, Object, String, Number, Boolean, Math }
  vm.createContext(sandbox)
  vm.runInContext(rulesSrc, sandbox)
  return sandbox
}

const Rules = loadRules()
const plain = value => JSON.parse(JSON.stringify(value))

test("buildEvent bounds oversized notification payloads well under the broker frame limit", () => {
  const hugeSummary = "S".repeat(50_000)
  const hugeBody = "B".repeat(2 * 1024 * 1024)
  const hugeActions = Array.from({ length: 100 }, (_, i) => ({
    id: `act-${i}-` + "x".repeat(500),
    label: `Label ${i} ` + "L".repeat(5000)
  }))
  const event = Rules.buildEvent(
    Array.from({ length: 80 }, (_, i) => `sess-${i}`),
    {
      key: "k-" + "0".repeat(1000),
      revision: 3,
      source: "desktop-" + "z".repeat(500),
      category: "build-" + "c".repeat(500),
      isMedia: true,
      urgency: 2,
      summary: hugeSummary,
      body: hugeBody,
      actions: hugeActions
    },
    true,
    "app-" + "a".repeat(1000),
    {
      showBanner: true,
      playSound: false,
      reason: "r".repeat(1000),
      activeSource: "plugin-" + "p".repeat(500),
      profileName: "Focus-" + "f".repeat(1000),
      coalesce: "latest-" + "l".repeat(500),
      owners: { banner: "Plugin " + "n".repeat(1000), ignored: "x".repeat(5000) }
    }
  )

  const wire = JSON.stringify(event) + "\n"
  assert.equal(event.op, "event")
  assert.equal(event.name, "notification.updated")
  assert.equal(event.sessions.length, 64)
  assert.equal(event.data.summary.length, 1024)
  assert.equal(event.data.body.length, 8192)
  assert.equal(event.data.actions.length, 32)
  assert.equal(event.data.actions[0].id.length, 80)
  assert.equal(event.data.actions[0].label.length, 160)
  assert.equal(event.data.decisions.owners.banner.length, 160)
  assert.equal(event.data.decisions.owners.ignored, undefined)
  assert.ok(Buffer.byteLength(wire, "utf8") < 128 * 1024)
})

test("reconcileGuards clears stale non-revocation and applied tickets after broker replacement", () => {
  const revoked = {}
  const removing = {}
  const rowA = { manifest: { id: "a" }, instance: "inst-a", enabled: true, approval: true }
  const rowB = { manifest: { id: "b" }, instance: "inst-b", enabled: true, approval: true }
  const rowC = { manifest: { id: "c" }, instance: "inst-c", enabled: true, approval: true }

  Rules.recordGuard(revoked, removing, "restart", "a", rowA, {}, 1, 0)
  Rules.recordGuard(revoked, removing, "toggle", "b", rowB, {}, 2, 0)
  Rules.recordGuard(revoked, removing, "remove", "c", rowC, {}, 3, 0)
  Rules.recordGuard(revoked, removing, "approval", "a", rowA, { enabled: false }, 4, 0)

  // Same broker snapshot must NOT clear in-flight guards.
  const sameBrokerReplay = plain(Rules.reconcileGuards(revoked, removing, [rowA, rowB, rowC], 0))
  assert.deepEqual(sameBrokerReplay, [])
  assert.ok(removing.a && removing.b && removing.c && revoked.a)

  // Replacement broker (epoch 1) reports: a still enabled (approval now false), b disabled, c removed.
  const replacementRows = [
    { manifest: { id: "a" }, instance: "inst-a", session: "s2-a", enabled: true, approval: false },
    { manifest: { id: "b" }, instance: "inst-b", session: "s2-b", enabled: false, approval: true }
  ]
  const replay = plain(Rules.reconcileGuards(revoked, removing, replacementRows, 1))
  assert.deepEqual(replay, [])
  assert.deepEqual(Object.keys(removing), [])
  assert.deepEqual(Object.keys(revoked), [])
})

test("reconcileGuards replays unpersisted revocations against replacement broker while ignoring replaced instances", () => {
  const revoked = {}
  const removing = {}
  const rowRemove = { manifest: { id: "rem" }, instance: "inst-rem", enabled: true, approval: true }
  const rowDisable = { manifest: { id: "dis" }, instance: "inst-dis", enabled: true, approval: true }
  const rowApprove = { manifest: { id: "app" }, instance: "inst-app", enabled: true, approval: true }
  const rowReinstalled = { manifest: { id: "reinst" }, instance: "inst-old", enabled: true, approval: true }

  Rules.recordGuard(revoked, removing, "remove", "rem", rowRemove, {}, 1, 0)
  Rules.recordGuard(revoked, removing, "approval", "rem", rowRemove, { enabled: false }, 2, 0)
  Rules.recordGuard(revoked, removing, "toggle", "dis", rowDisable, {}, 3, 0)
  Rules.recordGuard(revoked, removing, "approval", "app", rowApprove, { enabled: false }, 4, 0)
  Rules.recordGuard(revoked, removing, "remove", "reinst", rowReinstalled, {}, 5, 0)

  Rules.recordGuard(revoked, removing, "approval", "dis", rowDisable, { enabled:false }, 9, 0)
  const replacementRows = [
    { manifest: { id: "rem" }, instance: "inst-rem", session: "s2-rem", enabled: true, approval: true },
    { manifest: { id: "dis" }, instance: "inst-dis", session: "s2-dis", enabled: true, approval: true },
    { manifest: { id: "app" }, instance: "inst-app", session: "s2-app", enabled: true, approval: true },
    { manifest: { id: "reinst" }, instance: "inst-new", session: "s2-reinst", enabled: true, approval: true }
  ]
  const replay = plain(Rules.reconcileGuards(revoked, removing, replacementRows, 1))

  assert.deepEqual(replay, [
    { op: "remove", owner: "rem" },
    { op: "approval", owner: "dis", fields: { enabled:false } },
    { op: "toggle", owner: "dis" },
    { op: "approval", owner: "app", fields: { enabled: false } }
  ])
  // If broker is not running yet (canSend=false), keep unapplied revocation guards armed.
  const keepRevoked = {}
  const keepRemoving = {}
  Rules.recordGuard(keepRevoked, keepRemoving, "remove", "rem", rowRemove, {}, 6, 0)
  Rules.recordGuard(keepRevoked, keepRemoving, "approval", "app", rowApprove, { enabled: false }, 7, 0)
  Rules.recordGuard(keepRevoked, keepRemoving, "restart", "dis", rowDisable, {}, 8, 0)
  const deferred = plain(Rules.reconcileGuards(keepRevoked, keepRemoving, replacementRows, 1, false))
  assert.deepEqual(deferred, [])
  assert.ok(keepRemoving.rem)
  assert.ok(keepRevoked.app)
  assert.equal(keepRemoving.dis, undefined)
})

test("acknowledgeGuards only clears guards whose ticket matches", () => {
  const revoked = {}
  const removing = {}
  const row = { manifest: { id: "p" }, instance: "i1", enabled: true, approval: true }

  Rules.recordGuard(revoked, removing, "toggle", "p", row, {}, 10, 0)
  Rules.recordGuard(revoked, removing, "remove", "p", row, {}, 11, 0)
  Rules.recordGuard(revoked, removing, "approval", "p", row, { enabled: false }, 12, 0)

  Rules.acknowledgeGuards(revoked, removing, 10)
  assert.equal(removing.p.ticket, 11)
  assert.equal(removing.p.op, "remove")
  assert.equal(revoked.p.ticket, 12)

  Rules.acknowledgeGuards(revoked, removing, 11)
  assert.equal(removing.p, undefined)
  assert.equal(revoked.p.ticket, 12)

  Rules.acknowledgeGuards(revoked, removing, 12)
  assert.equal(revoked.p, undefined)
})

test("PluginBridge wires bounded events and broker-epoch guard reconciliation", () => {
  const bridge = fs.readFileSync(path.join(root, "components/PluginBridge.qml"), "utf8")
  assert.match(bridge, /Rules\.buildEvent\(/)
  assert.match(bridge, /Rules\.recordGuard\(/)
  assert.match(bridge, /Rules\.acknowledgeGuards\(/)
  assert.match(bridge, /Rules\.reconcileGuards\(/)
  assert.match(bridge, /bridge\.brokerEpoch\s*=\s*bridge\.brokerEpoch\s*\+\s*1/)
})
