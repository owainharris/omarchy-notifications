import test from "node:test"
import assert from "node:assert/strict"
import fs from "node:fs"
import path from "node:path"
import vm from "node:vm"
import { fileURLToPath } from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const policySrc = fs.readFileSync(path.join(__dirname, "../lib/Policy.js"), "utf8")

function loadPolicy() {
  const sandbox = { Date, Math, Array, Object, String, Number, RegExp, isFinite }
  vm.createContext(sandbox)
  vm.runInContext(policySrc, sandbox)
  return sandbox
}

const Policy = loadPolicy()

test("stripMarkup neutralizes HTML and tracker tags", () => {
  assert.equal(
    Policy.stripMarkup('<img src="https://evil.invalid/t.png"><b>Hello</b> &amp; welcome'),
    "Hello & welcome"
  )
})

test("extractCodes detects 2FA codes only with auth context", () => {
  assert.deepEqual(Array.from(Policy.extractCodes("Login verification", "Your code is 482910")), ["482910"])
  assert.deepEqual(Array.from(Policy.extractCodes("Build #12345", "Finished in 4200ms")), [])
})

test("global mute supports banners-only, sound-only, both, and timed expiry", () => {
  const now = 1_700_000_000_000
  const pol = Policy.defaultPolicy()
  pol.globalMute = { banners: true, sound: false, until: now + 60_000, allowApps: [] }

  const res1 = Policy.evaluateDelivery({ app: "Slack", desktopEntry: "slack" }, pol, now, true)
  assert.equal(res1.showBanner, false)
  assert.equal(res1.playSound, true)

  const resAfter = Policy.evaluateDelivery({ app: "Slack", desktopEntry: "slack" }, pol, now + 61_000, true)
  assert.equal(resAfter.showBanner, true)
  assert.equal(resAfter.playSound, true)
})

test("Focus allowlist lets selected apps break through unless app itself is muted", () => {
  const now = 1_700_000_000_000
  const pol = Policy.defaultPolicy()
  pol.globalMute = { banners: true, sound: true, until: 0, allowApps: ["slack", "cursor"] }
  pol.apps["cursor"] = { label: "Cursor", muteBanners: false, muteSound: true, until: 0, coalesce: "stack" }

  const slack = Policy.evaluateDelivery({ app: "Slack", desktopEntry: "slack" }, pol, now, true)
  assert.equal(slack.showBanner, true)
  assert.equal(slack.playSound, true)

  const discord = Policy.evaluateDelivery({ app: "Discord", desktopEntry: "discord" }, pol, now, true)
  assert.equal(discord.showBanner, false)
  assert.equal(discord.playSound, false)

  // Allowlisted app still respects its own sound mute
  const cursor = Policy.evaluateDelivery({ app: "Cursor", desktopEntry: "cursor" }, pol, now, true)
  assert.equal(cursor.showBanner, true)
  assert.equal(cursor.playSound, false)
})

test("scheduled overnight profile evaluates local time and priority", () => {
  const pol = Policy.defaultPolicy()
  pol.profiles[0].enabled = true // Night 22:00 -> 07:00 all days
  // Wednesday 23:30 local time
  const lateNight = new Date(2026, 10, 25, 23, 30, 0).getTime()
  const morning = new Date(2026, 10, 26, 8, 15, 0).getTime()

  const r1 = Policy.evaluateDelivery({ app: "Mail", desktopEntry: "mail" }, pol, lateNight, true)
  assert.equal(r1.showBanner, false)
  assert.equal(r1.playSound, false)
  assert.equal(r1.profileName, "Night")

  const r2 = Policy.evaluateDelivery({ app: "Mail", desktopEntry: "mail" }, pol, morning, true)
  assert.equal(r2.showBanner, true)
  assert.equal(r2.playSound, true)
})

test("Cursor hook requests remain identifiable after history reload", () => {
  const entry = {
    app: "Cursor", desktopEntry: "cursor", groupHint: "cursor-approvals",
    urgency: 2, live: true, actions: [{ id: "approve" }, { id: "decline" }]
  }
  assert.equal(Policy.isCursorApproval(entry), true)
  const archived = Policy.fromHistoryRecord(Policy.toHistoryRecord(entry))
  assert.equal(Policy.isCursorApproval(archived), true)
  assert.equal(archived.live, false)
  assert.equal(archived.actions, undefined)
  assert.equal(Policy.isCursorApproval({ ...entry, groupHint: "" }), false)
  assert.equal(Policy.isCursorApproval({ ...entry, app: "Editor", desktopEntry: "editor" }), false)
})

test("Cursor input reminders do not show the critical alert treatment", () => {
  const reminder = { app: "Cursor", summary: "Input needed • Approvals inbox", urgency: 2 }
  assert.equal(Policy.isCriticalAlert(reminder), false)
  assert.equal(Policy.isCursorApproval(reminder), false)
  assert.equal(Policy.isCriticalAlert({ ...reminder, summary: "Extension host crashed" }), true)
  assert.equal(Policy.isCriticalAlert({ ...reminder, app: "System" }), true)
})

test("Cursor 9 independent approvals stack by default and coalesce only when opted in", () => {
  const now = 1_700_000_000_000
  const pol = Policy.defaultPolicy()
  const existing = {
    key: "k1", dbusId: 10, app: "Cursor", desktopEntry: "cursor",
    summary: "Approve 2 file edits", body: "a.ts", ts: now - 5000,
    actions: [{ id: "approve", label: "Approve" }]
  }
  const incoming = {
    key: "k2", dbusId: 11, replacesId: 0, app: "Cursor", desktopEntry: "cursor",
    summary: "Approve 3 file edits", body: "b.ts", ts: now,
    actions: [{ id: "approve", label: "Approve" }]
  }

  // Default: do NOT swallow independent requests
  assert.equal(Policy.shouldCoalesce(incoming, existing, pol, now), false)

  // Opted-in coalesce=latest: collapses matching signature
  pol.apps["cursor"] = { label: "Cursor", muteBanners: false, muteSound: false, until: 0, coalesce: "latest" }
  assert.equal(Policy.shouldCoalesce(incoming, existing, pol, now), true)

  // Grouping puts both into one stack with count 2
  const groups = Policy.buildGroups([incoming, existing], 0)
  assert.equal(groups.length, 1)
  assert.equal(groups[0].items.length, 2)
  assert.equal(groups[0].appName, "Cursor")
})

test("add, update and remove a schedule", () => {
  const base = Policy.defaultPolicy()
  const profile = {...base.profiles[0],id:"new",priority:0}
  const added = Policy.changeProfile(base,"new",profile)
  assert.equal(added.profiles.length,base.profiles.length+1)
  assert.equal(added.profiles.at(-1).priority,0)
  const updated = Policy.changeProfile(added,"new",{...profile,name:"Changed"})
  assert.equal(updated.profiles.at(-1).name,"Changed")
  assert.equal(Policy.changeProfile(updated,"new",null).profiles.length,base.profiles.length)
})

test("design normalization bounds geometry and restores invalid colors", () => {
  const d = Policy.normalizeDesign({thickness:8,radius:-1,gap:2.8,mode:"auto",hex:"red"})
  assert.equal(d.thickness,4)
  assert.equal(d.radius,0)
  assert.equal(d.gap,3)
  assert.equal(d.mode,"Follow Omarchy")
  assert.equal(d.hex,"#758399")
  assert.equal(d.density,"Balanced")
  assert.equal(d.border,"Subtle")
})

test("v3 density presets normalize cleanly and migrate legacy cardPadding", () => {
  assert.equal(Policy.normalizeDesign({ density: "compact" }).density, "Compact")
  assert.equal(Policy.normalizeDesign({ density: "Airy" }).density, "Airy")
  assert.equal(Policy.normalizeDesign({ cardPadding: 8 }).density, "Compact")
  assert.equal(Policy.normalizeDesign({ cardPadding: 16 }).density, "Airy")
  assert.equal(Policy.normalizeDesign({ border: "None" }).border, "None")
  assert.deepEqual({ ...Policy.densityMetrics("Balanced") }, { panelPadding: 14, cardPadding: 14, radius: 12, gap: 8, groupGap: 12 })
  assert.ok(Policy.contrastRatio({ r: 192/255, g: 202/255, b: 245/255 }, { r: 33/255, g: 34/255, b: 46/255 }) > 9.5)
})

test("card style defaults to Modern and accepts the four styles", () => {
  assert.equal(Policy.normalizeDesign({}).cardStyle, "modern")
  assert.equal(Policy.normalizeDesign({ cardStyle: "Retro" }).cardStyle, "retro")
  assert.equal(Policy.normalizeDesign({ cardStyle: " synthwave " }).cardStyle, "synthwave")
  assert.equal(Policy.normalizeDesign({ cardStyle: "system" }).cardStyle, "system")
  assert.equal(Policy.normalizeDesign({ cardStyle: "vaporwave" }).cardStyle, "modern")
  assert.equal(Policy.normalizeDesign({}).glowAmount, 60)
  assert.equal(Policy.normalizeDesign({ glowAmount: 140 }).glowAmount, 100)
  assert.equal(Policy.normalizeDesign({ glowAmount: -3 }).glowAmount, 0)
  assert.equal(Policy.normalizeDesign({ glowAmount: "40" }).glowAmount, 60)
  assert.deepEqual([...Policy.CARD_STYLES], ["modern", "system", "retro", "synthwave"])
})

test("validate custom roles and round-trip RGB", () => {
  const d = Policy.normalizeDesign({mode:"Custom",panel:"red",primary:"#AbC012"})
  assert.equal(d.mode,"Custom")
  assert.equal(d.panel,"#181c23")
  assert.equal(d.primary,"#abc012")
  assert.equal(Policy.rgbHex(Policy.hexRgb("#01A0ff")),"#01a0ff")
  assert.equal(Policy.rgbHex([256,0,0]),null)
  assert.equal(Policy.hexRgb("#abc"),null)
})

test("image paths, history migration and Now Playing", () => {
  for (const raw of ["/proc/self/environ","/sys/a","/dev/a","/run/dbus/x","/a/../x","file://host/a","file:///a?x","https://x","data:image/png","/a\n/x"]) assert.equal(Policy.localImagePath(raw),"")
  assert.equal(Policy.localImageUrl("/a b/#?.png"),"file:///a%20b/%23%3F.png")
  assert.equal(Policy.classifyImage("image://icon/spotify").kind,"icon")
  assert.equal(Policy.classifyImage("image://icon//tmp/a.png").value,"/tmp/a.png")
  assert.equal(Policy.classifyImage("image://qsimage/3/1").kind,"live")
  assert.equal(Policy.localImagePath("file:///a%20b.png"),"/a b.png")
  assert.equal(Policy.isOpenableImage("/tmp/a.desktop"),false)
  assert.equal(Policy.isOpenableImage("/tmp/a.JPG"),true)
  assert.equal(Policy.fromHistoryRecord({image:"image://qsimage/9/9"}).mediaKind,"")
  assert.equal(Policy.fromHistoryRecord({image:"/tmp/a.png"}).mediaFile,"/tmp/a.png")
  assert.equal(Policy.classifyMedia({sourceHost:"www.youtube.com"}),false)
  assert.equal(Policy.classifyMedia({mediaHint:true}),true)
})

test("6-page shared desktop workspace mapping, muting, scoping, and switcher unread summary", () => {
  assert.equal(Policy.pageOfWorkspaceId(1), 1)
  assert.equal(Policy.pageOfWorkspaceId(7), 1)
  assert.equal(Policy.pageOfWorkspaceId(13), 1)
  assert.equal(Policy.pageOfWorkspaceId(8), 2)
  assert.equal(Policy.pageOfWorkspaceId(18), 6)
  assert.equal(Policy.pageOfWorkspaceId(-99), 0)
  assert.equal(Policy.pageFromMinimizedTags(["omarchy-minimized-from-14"]), 2)

  const now = 1_700_000_000_000
  const pol = Policy.defaultPolicy()
  pol.workspace.mutedPages = [3]

  const p3 = Policy.evaluateDelivery({ app: "Slack", desktopEntry: "slack", sourcePage: 3 }, pol, now, true, 1)
  assert.equal(p3.showBanner, false)
  assert.equal(p3.playSound, false)

  pol.workspace.mutedPages = []
  pol.workspace.currentPageOnly = true
  const otherPage = Policy.evaluateDelivery({ app: "Slack", desktopEntry: "slack", sourcePage: 4 }, pol, now, true, 1)
  assert.equal(otherPage.showBanner, false)
  const samePage = Policy.evaluateDelivery({ app: "Slack", desktopEntry: "slack", sourcePage: 1 }, pol, now, true, 1)
  assert.equal(samePage.showBanner, true)

  const entries = [
    { key: "a", app: "Slack", sourcePage: 1, ts: now, quiet: false, live: false },
    { key: "b", app: "Cursor", sourcePage: 2, ts: now, quiet: false, live: true, actions: [{ id: "approve" }] },
    { key: "c", app: "System", sourcePage: 0, ts: now, quiet: false, live: false }
  ]
  const filtered = Policy.filterEntriesForWorkspace(entries, pol, 1)
  assert.equal(filtered.length, 2)

  const summary = Policy.summarizeWorkspaceUnread(entries, now - 1000, pol)
  assert.equal(summary.showOnSwitcher, true)
  assert.equal(summary.unreadByPage["1"], 1)
  assert.equal(summary.unreadByPage["2"], 1)
  assert.equal(summary.pendingByPage["2"], 1)
})

test("agent defaults and quoted notification context", () => {
  assert.equal(Policy.diagnosisSkill({summary:"Process crashed: editor"}), "omarchy-diagnose-crash")
  assert.equal(Policy.diagnosisSkill({category:"error"}), "omarchy-diagnose-crash")
  assert.equal(Policy.diagnosisSkill({summary:"Meeting"}), "computer-use")
  const body = '$(touch sentinel)\n--inline'
  const prompt = Policy.agentPrompt({body, sourcePage:3}, "computer-use", " explain ")
  assert.match(prompt, /Use \$computer-use\./)
  assert.match(prompt, /User instruction: explain/)
  assert.deepEqual(JSON.parse(prompt.split("\n").at(-1)), {app:"",summary:"",body,page:3})
})

test("helper copies and launches with the exact prompt as one argument", async () => {
  const {tmpdir} = await import("node:os")
  const {spawnSync} = await import("node:child_process")
  const dir = fs.mkdtempSync(path.join(tmpdir(), "notification-agent-"))
  try {
    for (const [name, script] of [["wl-copy", 'cat > "$CAPTURE/copy"'],
      ["omarchy-agent-prompt", 'test "$#" = 1 && printf %s "$1" > "$CAPTURE/argv"']]) {
      fs.writeFileSync(path.join(dir, name), "#!/bin/sh\n" + script, {mode:0o700})
    }
    const prompt = "--inline\n$(exit 3) ' \" `echo sample`"
    const result = spawnSync(path.join(__dirname,"../bin/send-to-agent"), ["--send",prompt],
      {env:{...process.env, PATH:dir + ":" + process.env.PATH, CAPTURE:dir}})
    assert.equal(result.status, 0)
    for (const file of ["copy","argv"]) assert.equal(fs.readFileSync(path.join(dir,file),"utf8"),prompt)
  } finally {
    fs.rmSync(dir,{recursive:true,force:true})
  }
})

test("helper degrades without omarchy-agent-prompt: copies and explains in a notification", async () => {
  const {tmpdir} = await import("node:os")
  const {spawnSync, execFileSync} = await import("node:child_process")
  const dir = fs.mkdtempSync(path.join(tmpdir(), "notification-agent-missing-"))
  try {
    const bin = path.join(dir, "bin")
    fs.mkdirSync(bin)
    fs.copyFileSync(path.join(__dirname, "../bin/send-to-agent"), path.join(bin, "send-to-agent"))
    fs.chmodSync(path.join(bin, "send-to-agent"), 0o700)
    fs.writeFileSync(path.join(bin, "omarchy-notify"), '#!/bin/sh\nprintf "%s\\n" "$@" > "$CAPTURE/notify"', {mode:0o700})
    fs.writeFileSync(path.join(bin, "wl-copy"), '#!/bin/sh\n/bin/cat > "$CAPTURE/copy"', {mode:0o700})
    fs.symlinkSync(execFileSync("python3", ["-c", "import sys; print(sys.executable)"], {encoding: "utf8"}).trim(), path.join(bin, "python3"))
    const result = spawnSync(path.join(bin, "send-to-agent"), ["--send", "hello"], {env: {HOME: dir, PATH: bin, CAPTURE: dir}})
    assert.equal(result.status, 0, String(result.stderr))
    assert.equal(fs.readFileSync(path.join(dir, "copy"), "utf8"), "hello")
    assert.match(fs.readFileSync(path.join(dir, "notify"), "utf8"), /copied to the clipboard/)
    const skills = spawnSync(path.join(bin, "send-to-agent"), ["--skills"], {env: {HOME: dir, PATH: bin, OMARCHY_PATH: dir}})
    assert.deepEqual(JSON.parse(skills.stdout), [])
  } finally {
    fs.rmSync(dir, {recursive: true, force: true})
  }
})

test("banner timeout honors duration, keep-until-acted, asks and media", () => {
  const t = (o) => Policy.bannerTimeoutMs(o)
  assert.equal(t({ durationMs: 7000 }), 7000)
  assert.equal(t({ durationMs: 45000 }), 45000)
  assert.equal(t({ durationMs: 500 }), 2000)
  assert.equal(t({ durationMs: 120000 }), 60000)
  assert.equal(t({ durationMs: "junk" }), 7000)
  assert.equal(t({ durationMs: 9000, keepUntilActed: true }), 0)
  assert.equal(t({ durationMs: 9000, isAsk: true }), 0)
  assert.equal(t({ durationMs: 9000, isAsk: true, keepUntilActed: false }), 0)
  assert.equal(t({ durationMs: 9000, isMedia: true }), 4000)
  assert.equal(t({ durationMs: 3000, isMedia: true, keepUntilActed: true }), 3000)
})

test("keepBannersUntilActed survives policy normalization in general", () => {
  const pol = Policy.normalizePolicy({ general: { keepBannersUntilActed: true, bannerDurationMs: 15000 } })
  assert.equal(pol.general.keepBannersUntilActed, true)
  assert.equal(pol.general.bannerDurationMs, 15000)
  assert.equal(Policy.defaultPolicy().general.keepBannersUntilActed, undefined)
})

test("snooze hides entries until due, then wakes them to the front", () => {
  const now = 1_700_000_000_000
  const entries = [
    { key: "a", ts: now - 1000 },
    { key: "b", ts: now - 2000 },
    { key: "c", ts: now - 3000 },
  ]
  const snoozed = Policy.applySnooze(entries, ["b"], 15, now)
  assert.equal(snoozed[1].snoozedUntil, now + 15 * 60_000)
  assert.equal(entries[1].snoozedUntil, undefined, "input is not mutated")
  assert.deepEqual(Array.from(Policy.activeEntries(snoozed, now)).map((e) => e.key), ["a", "c"])
  assert.equal(Policy.isSnoozed(snoozed[1], now), true)
  assert.equal(Policy.nextSnoozeWake(snoozed), now + 15 * 60_000)
  assert.equal(Policy.nextSnoozeWake(entries), 0)

  const early = Policy.wakeSnoozed(snoozed, now + 60_000)
  assert.equal(early.woken.length, 0)

  const later = now + 15 * 60_000
  const res = Policy.wakeSnoozed(snoozed, later)
  assert.deepEqual(Array.from(res.woken), ["b"])
  assert.deepEqual(Array.from(res.entries, (e) => e.key), ["b", "a", "c"])
  assert.equal(res.entries[0].ts, later)
  assert.equal(res.entries[0].snoozedUntil, 0)
  assert.equal(Policy.activeEntries(res.entries, later).length, 3)
  assert.equal(Policy.nextSnoozeWake(res.entries), 0)
})

test("snooze minutes clamp, labels and history round-trip", () => {
  assert.equal(Policy.clampSnoozeMinutes(undefined), 15)
  assert.equal(Policy.clampSnoozeMinutes(0), 1)
  assert.equal(Policy.clampSnoozeMinutes(5000), 1440)
  assert.equal(Policy.clampSnoozeMinutes("45"), 45)
  assert.equal(Policy.formatSnoozeLabel(15, true), "15m")
  assert.equal(Policy.formatSnoozeLabel(60, true), "1h")
  assert.equal(Policy.formatSnoozeLabel(90), "1 h 30 min")
  const rec = Policy.toHistoryRecord({ key: "k", app: "Slack", ts: 1, snoozedUntil: 123456 }, "/tmp/x")
  assert.equal(rec.snoozedUntil, 123456)
  assert.equal(Policy.fromHistoryRecord({ key: "k", snoozedUntil: "junk" }, "/tmp/x").snoozedUntil, 0)
})

test("drawer background defaults on and only accepts booleans", () => {
  assert.equal(Policy.normalizeDesign({}).showDrawerBackground, true)
  assert.equal(Policy.normalizeDesign({showDrawerBackground:false}).showDrawerBackground, false)
  assert.equal(Policy.normalizeDesign({showDrawerBackground:true}).showDrawerBackground, true)
  assert.equal(Policy.normalizeDesign({showDrawerBackground:"false"}).showDrawerBackground, true)
  assert.equal(Policy.normalizeDesign({showDrawerBackground:0}).showDrawerBackground, true)
  assert.equal(Policy.normalizePolicy({design:{showDrawerBackground:false}}).design.showDrawerBackground, false)
})

test("drawer opacity clamps to 0..100 and rounds", () => {
  assert.equal(Policy.normalizeDesign({}).drawerOpacity, 100)
  assert.equal(Policy.normalizeDesign({drawerOpacity:72}).drawerOpacity, 72)
  assert.equal(Policy.normalizeDesign({drawerOpacity:0}).drawerOpacity, 0)
  assert.equal(Policy.normalizeDesign({drawerOpacity:-15}).drawerOpacity, 0)
  assert.equal(Policy.normalizeDesign({drawerOpacity:180}).drawerOpacity, 100)
  assert.equal(Policy.normalizeDesign({drawerOpacity:33.6}).drawerOpacity, 34)
  assert.equal(Policy.normalizeDesign({drawerOpacity:NaN}).drawerOpacity, 100)
  assert.equal(Policy.normalizeDesign({drawerOpacity:Infinity}).drawerOpacity, 100)
  assert.equal(Policy.normalizeDesign({drawerOpacity:"50"}).drawerOpacity, 100)
  assert.equal(Policy.normalizeDesign({drawerOpacity:true}).drawerOpacity, 100)
})

test("drawer background color is empty (theme) or #rrggbb", () => {
  assert.equal(Policy.normalizeDesign({}).drawerBgColor, "")
  assert.equal(Policy.normalizeDesign({drawerBgColor:""}).drawerBgColor, "")
  assert.equal(Policy.normalizeDesign({drawerBgColor:"#1A1B26"}).drawerBgColor, "#1a1b26")
  assert.equal(Policy.normalizeDesign({drawerBgColor:"#abc"}).drawerBgColor, "")
  assert.equal(Policy.normalizeDesign({drawerBgColor:"red"}).drawerBgColor, "")
  assert.equal(Policy.normalizeDesign({drawerBgColor:"#1a1b26ff"}).drawerBgColor, "")
  assert.equal(Policy.normalizeDesign({drawerBgColor:"<img src=x>"}).drawerBgColor, "")
  assert.equal(Policy.normalizeDesign({drawerBgColor:42}).drawerBgColor, "")
})

test("open animation normalizes to Fan, Slide, Scale or None", () => {
  assert.equal(Policy.normalizeDesign({}).openAnimation, "Fan")
  for (const v of ["Fan","Slide","Scale","None"]) assert.equal(Policy.normalizeDesign({openAnimation:v}).openAnimation, v)
  assert.equal(Policy.normalizeDesign({openAnimation:"slide"}).openAnimation, "Slide")
  assert.equal(Policy.normalizeDesign({openAnimation:" SCALE "}).openAnimation, "Scale")
  assert.equal(Policy.normalizeDesign({openAnimation:"none"}).openAnimation, "None")
  assert.equal(Policy.normalizeDesign({openAnimation:"bounce"}).openAnimation, "Fan")
  assert.equal(Policy.normalizeDesign({openAnimation:null}).openAnimation, "Fan")
  assert.equal(Policy.normalizeDesign({openAnimation:3}).openAnimation, "Fan")
})

test("fan cascade staggers 40 ms per card and caps at 8", () => {
  assert.equal(Policy.fanDelay(0), 0)
  assert.equal(Policy.fanDelay(1), 40)
  assert.equal(Policy.fanDelay(3), 120)
  assert.equal(Policy.fanDelay(8), 320)
  assert.equal(Policy.fanDelay(20), 320)
  assert.equal(Policy.fanDelay(-2), 0)
})

test("group drill-in cascade uses a 35 ms step, still capped at 8", () => {
  assert.equal(Policy.fanDelay(2, 35), 70)
  assert.equal(Policy.fanDelay(12, 35), 280)
  assert.equal(Policy.fanDelay(3, -5), 120)
})

test("scheduled profile mutedPages targets only selected workspaces when non-empty", () => {
  const pol = Policy.defaultPolicy()
  pol.profiles[0].enabled = true // Night 22:00 - 07:00
  pol.profiles[0].mutedPages = [2, 5]
  const nightTime = new Date(2026, 10, 25, 23, 30, 0).getTime()

  const p2 = Policy.evaluateDelivery({ app: "Slack", desktopEntry: "slack", sourcePage: 2 }, pol, nightTime, true, 1)
  assert.equal(p2.showBanner, false)
  assert.equal(p2.playSound, false)

  const p1 = Policy.evaluateDelivery({ app: "Cursor", desktopEntry: "cursor", sourcePage: 1 }, pol, nightTime, true, 1)
  assert.equal(p1.showBanner, true)
  assert.equal(p1.playSound, true)
})

test("resolveWebAppIdentity discovers installed Teams and Outlook web apps instead of hardcoded ids", () => {
  const installed = [
    { id: "chrome-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-Default", name: "YouTube", icon: "yt", exec: "chrome --app-url=https://youtube.com" },
    { id: "msedge-ompifgpmddkgmclendfeacglnodjjndh-Default.desktop", name: "Microsoft Teams (PWA)", icon: "teams-icon",
      exec: "microsoft-edge --app-id=ompifgpmddkgmclendfeacglnodjjndh --app-url=https://teams.cloud.microsoft/?clientType=pwa" },
    { id: "chrome-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-Profile_1", name: "Outlook", icon: "outlook-icon", exec: "chrome --app-id=x" },
    { id: "teams-for-linux", name: "Teams for Linux", icon: "teams-for-linux", exec: "teams-for-linux" }
  ]
  const teams = Policy.resolveWebAppIdentity({
    app: "Microsoft Edge", desktopEntry: "microsoft-edge", icon: "microsoft-edge",
    sourceHost: "teams.cloud.microsoft", body: "teams.cloud.microsoft\n\nAlex: Are we still on for 3pm?"
  }, installed)
  assert.equal(teams.app, "Microsoft Teams")
  assert.equal(teams.desktopEntry, "msedge-ompifgpmddkgmclendfeacglnodjjndh-Default")
  assert.equal(teams.icon, "teams-icon")
  assert.equal(teams.body, "Alex: Are we still on for 3pm?")

  // Matched by name when the launcher's command does not name the site; any browser profile works.
  const outlook = Policy.resolveWebAppIdentity({
    app: "Google Chrome", desktopEntry: "google-chrome", icon: "google-chrome",
    sourceHost: "outlook.office.com", body: "outlook.office.com\n\nQ4 Roadmap Review"
  }, installed)
  assert.equal(outlook.app, "Outlook")
  assert.equal(outlook.desktopEntry, "chrome-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-Profile_1")
  assert.equal(outlook.body, "Q4 Roadmap Review")
})

test("resolveWebAppIdentity degrades cleanly when no web app launcher is installed", () => {
  const entry = { app: "Microsoft Edge", desktopEntry: "microsoft-edge", icon: "microsoft-edge",
    sourceHost: "teams.microsoft.com", body: "teams.microsoft.com\n\nHi" }
  for (const apps of [[], undefined, "/home/someone"]) {
    const out = Policy.resolveWebAppIdentity(entry, apps)
    assert.equal(out.app, "Microsoft Teams")
    assert.equal(out.desktopEntry, "")
    assert.equal(out.icon, "microsoft-edge")
    assert.equal(Policy.normalizeAppKey(out.desktopEntry, out.app), Policy.normalizeAppKey("", "Microsoft Teams"))
  }
  assert.equal(Policy.resolveWebAppIdentity({ app: "Edge", sourceHost: "example.com" }, []).app, "Edge")
  assert.equal(Policy.isWebAppDesktopId("brave-cdeocklmbgeggkimdkjdmimdefecaobj-Work.desktop"), true)
  assert.equal(Policy.isWebAppDesktopId("microsoft-edge"), false)
})

test("policy sources contain no machine-specific home paths", () => {
  const files = ["lib/Policy.js", "Service.qml", "Panel.qml", "components/SettingsWindow.qml",
    "components/NotificationCard.qml", "bin/webhook-ctl", "bin/send-to-agent", "bin/sync-shortcuts", "bin/omarchy-notify",
    "bin/cursor-approve-hook", "bin/kudos-notify-webhook", "manifest.json", "README.md"]
  for (const file of files) {
    const text = fs.readFileSync(path.join(__dirname, "..", file), "utf8")
    assert.doesNotMatch(text, /\/home\/[a-z]/, file)
    assert.doesNotMatch(text, /(?:msedge|chrome)-[a-p]{32}/, file)
    assert.doesNotMatch(text, /"\/usr\/bin\/hyprpicker"/, file)
  }
})

test("shortcuts normalize safely, default to non-conflicting combos, and persist per profile", () => {
  const def = Policy.defaultPolicy()
  assert.equal(def.shortcuts.muteAll, "SUPER + ALT + M")
  assert.equal(def.shortcuts.muteWorkspace, "SUPER + ALT + W")
  assert.equal(Policy.normalizeShortcut("super+alt+m"), "SUPER + ALT + M")
  assert.equal(Policy.normalizeShortcut("super + ctrl + 1"), "SUPER + CTRL + 1")
  assert.equal(Policy.normalizeShortcut("SUPER + M; rm -rf /"), "")

  const pol = Policy.normalizePolicy({
    shortcuts: { muteAll: "super + alt + q", muteWorkspace: "" },
    profiles: [{ id: "focus", name: "Focus", enabled: false, days: [1], start: "09:00", end: "11:00", muteBanners: true, muteSound: true, shortcut: "super+alt+1" }]
  })
  assert.equal(pol.shortcuts.muteAll, "SUPER + ALT + Q")
  assert.equal(pol.shortcuts.muteWorkspace, "")
  assert.equal(pol.profiles[0].shortcut, "SUPER + ALT + 1")
})

test("popupsEnabled hides banners while keeping sound and history", () => {
  const pol = Policy.defaultPolicy()
  pol.general.popupsEnabled = false
  const now = new Date(2026, 10, 25, 14, 0, 0).getTime()
  const res = Policy.evaluateDelivery({ app: "Slack", desktopEntry: "slack", sourcePage: 1 }, pol, now, true, 1)
  assert.equal(res.showBanner, false)
  assert.equal(res.playSound, true)
  assert.equal(res.reason, "popups-disabled")
})

test("workspace badgeStyle normalizes to Dot, Count, Glow, or Ring and propagates to summary", () => {
  assert.equal(Policy.defaultPolicy().workspace.badgeStyle, "Dot")
  for (const style of ["Dot", "Count", "Glow", "Ring"]) {
    assert.equal(Policy.normalizePolicy({ workspace: { badgeStyle: style } }).workspace.badgeStyle, style)
  }
  assert.equal(Policy.normalizePolicy({ workspace: { badgeStyle: "count" } }).workspace.badgeStyle, "Count")
  assert.equal(Policy.normalizePolicy({ workspace: { badgeStyle: "glow" } }).workspace.badgeStyle, "Glow")
  assert.equal(Policy.normalizePolicy({ workspace: { badgeStyle: "ring" } }).workspace.badgeStyle, "Ring")
  assert.equal(Policy.normalizePolicy({ workspace: { badgeStyle: "invalid" } }).workspace.badgeStyle, "Dot")

  const pol = Policy.normalizePolicy({ workspace: { showOnSwitcher: true, badgeStyle: "Count" } })
  const summary = Policy.summarizeWorkspaceUnread([{ key: "k1", sourcePage: 2, ts: 200, live: true }], 100, pol)
  assert.equal(summary.showOnSwitcher, true)
  assert.equal(summary.badgeStyle, "Count")
  assert.equal(summary.unreadByPage["2"], 1)
})

test("timeline lanes keep overlapping profiles on separate rows", () => {
  const lanesOf = list => Policy.timelineLanes(list)
  // The live bug: two 22:00-07:00 profiles drew their names on top of each other.
  const same = lanesOf([{start:"22:00",end:"07:00"},{start:"22:00",end:"07:00"}])
  assert.equal(same.lanes, 2)
  assert.equal(same.items.map(i => i.lane).join(), "0,1")
  assert.deepEqual(JSON.parse(JSON.stringify(same.items[0].segments)), [{start:1320,end:1440},{start:0,end:420}])
  // Spans that only touch, or don't overlap, share a lane.
  const apart = lanesOf([{start:"09:00",end:"12:00"},{start:"12:00",end:"17:00"},{start:"18:00",end:"20:00"}])
  assert.equal(apart.lanes, 1)
  // A third profile reuses the first free lane.
  const mixed = lanesOf([{start:"09:00",end:"17:00"},{start:"10:00",end:"11:00"},{start:"13:00",end:"14:00"},{start:"10:30",end:"13:30"}])
  assert.equal(mixed.items.map(i => i.lane).join(), "0,1,1,2")
  assert.equal(mixed.lanes, 3)
  // An overnight span clashes with a morning span through its wrapped segment.
  const wrap = lanesOf([{start:"23:00",end:"02:00"},{start:"01:00",end:"03:00"}])
  assert.equal(wrap.items.map(i => i.lane).join(), "0,1")
  // Ending at midnight has no morning segment; invalid spans get no lane.
  assert.equal(lanesOf([{start:"20:00",end:"00:00"}]).items[0].segments.length, 1)
  const bad = lanesOf([{start:"09:00",end:"09:00"},{start:"x",end:"10:00"}])
  assert.equal(bad.items.map(i => i.lane).join(), "-1,-1")
  assert.equal(bad.lanes, 1)
  assert.equal(lanesOf(null).lanes, 1)
})

test("normalizeDrawerLayout keeps Right as the default and accepts loose spellings", () => {
  assert.equal(Policy.normalizeDrawerLayout(undefined), "Right")
  assert.equal(Policy.normalizeDrawerLayout("nonsense"), "Right")
  assert.equal(Policy.normalizeDrawerLayout("LEFT"), "Left")
  assert.equal(Policy.normalizeDrawerLayout("full"), "Full screen")
  assert.equal(Policy.normalizeDrawerLayout("Full screen"), "Full screen")
  assert.equal(Policy.normalizeDrawerLayout("full-screen"), "Full screen")
  assert.equal(Policy.normalizeDesign({}).drawerLayout, "Right")
  assert.equal(Policy.normalizeDesign({ drawerLayout: "Left" }).drawerLayout, "Left")
  assert.equal(Policy.normalizePolicy({ design: { drawerLayout: "Full screen" } }).design.drawerLayout, "Full screen")
})

test("drawerColumns fits equal columns of at least the minimum width", () => {
  const plain = o => ({ count: o.count, width: o.width })
  // 1880 wide, 420 minimum, 12 gap: four columns, each wider than the minimum.
  assert.deepEqual(plain(Policy.drawerColumns(1880, 420, 12)), { count: 4, width: 461 })
  // The row never overflows: count * width + gaps <= available width.
  for (const w of [700, 1000, 1240, 1600, 2520, 3800]) {
    const c = Policy.drawerColumns(w, 420, 12)
    assert.ok(c.width >= 420 || c.count === 1, `width ${w}`)
    assert.ok(c.count * c.width + (c.count - 1) * 12 <= w, `overflow at ${w}`)
  }
  // Narrower than one column still yields one full-width column.
  assert.deepEqual(plain(Policy.drawerColumns(300, 420, 12)), { count: 1, width: 300 })
  assert.deepEqual(plain(Policy.drawerColumns(0, 420, 12)), { count: 1, width: 0 })
})

test("evictEntries evicts closed and non-actionable history first, keeping pending live prompts reachable until hard limit", () => {
  const closedOld = { key: "c1", live: false, actions: [] }
  const closedNew = { key: "c2", live: false, actions: [{ id: "approve" }] }
  const livePlain = { key: "p1", live: true, actions: [], hasInlineReply: false }
  const liveMedia = { key: "m1", live: true, isMedia: true, actions: [{ id: "play" }] }
  const livePromptOld = { key: "a1", live: true, actions: [{ id: "approve" }, { id: "decline" }] }
  const liveReply = { key: "r1", live: true, actions: [], hasInlineReply: true }
  const livePromptNew = { key: "a2", live: true, actions: [{ id: "approve" }] }

  const list = [livePromptNew, livePlain, liveMedia, liveReply, closedNew, livePromptOld, closedOld]
  // Limit 4: should drop closedOld, closedNew, then liveMedia (oldest non-actionable live), keeping prompts + newest livePlain.
  const r1 = Policy.evictEntries(list, 4)
  assert.deepEqual(Array.from(r1.kept, e => e.key), ["a2", "p1", "r1", "a1"])
  assert.deepEqual(Array.from(r1.evicted, e => e.key), ["c1", "c2", "m1"])

  // Limit 3: also drops livePlain; all three pending live prompts remain reachable in newest-first order.
  const r2 = Policy.evictEntries(list, 3)
  assert.deepEqual(Array.from(r2.kept, e => e.key), ["a2", "r1", "a1"])
  assert.deepEqual(Array.from(r2.evicted, e => e.key), ["c1", "c2", "m1", "p1"])

  // Hard limit 2 with only pending live prompts: evicts oldest pending prompt (a1) so caller can dismiss it.
  const r3 = Policy.evictEntries([livePromptNew, liveReply, livePromptOld], 2)
  assert.deepEqual(Array.from(r3.kept, e => e.key), ["a2", "r1"])
  assert.deepEqual(Array.from(r3.evicted, e => e.key), ["a1"])
})

test("Service.qml publishEntry cleans evicted liveRefs, banners and thumbnails without evicting pending prompts early", () => {
  const src = fs.readFileSync(path.join(__dirname, "../Service.qml"), "utf8")
  const dismissedRefs = []
  const dismissedBanners = []
  const removedThumbs = []
  const liveRefs = {
    prompt1: { dismiss() { dismissedRefs.push("prompt1") } },
    plain1: { dismiss() { dismissedRefs.push("plain1") } },
    prompt2: { dismiss() { dismissedRefs.push("prompt2") } },
    prompt3: { dismiss() { dismissedRefs.push("prompt3") } }
  }
  const s = vm.createContext({
    Policy,
    entries: [],
    liveRefs,
    maxItems: 2,
    policy: Policy.defaultPolicy(),
    soundEnabled: false,
    service: { currentPage: 1 },
    bannerDurationMs: 7000,
    keepBannersUntilActed: false,
    pluginBridge: { decide() { return {} }, event() {} },
    pluginAppKey() { return "" },
    saveHistory() {},
    automaticActions() {},
    showBanner() {},
    playSound() {},
    dismissBanner(k) { dismissedBanners.push(k) },
    removeThumb(e) { removedThumbs.push(e.key) }
  })
  const start = src.indexOf("  function publishEntry(")
  assert.ok(start >= 0)
  vm.runInContext(src.slice(start, src.indexOf("\n  }", start) + 4), s)

  const prompt1 = { key: "prompt1", live: true, actions: [{ id: "approve" }], ts: 1 }
  const plain1 = { key: "plain1", live: true, actions: [], ts: 2 }
  const plain2 = { key: "plain2", live: false, actions: [], ts: 3 }
  s.publishEntry(prompt1, s.entries.slice(), false, 1)
  s.publishEntry(plain1, s.entries.slice(), false, 2)
  // Publishing plain2 (closed) when maxItems=2 evicts closed/non-actionable first, keeping prompt1 alive!
  const effects = []
  s.automaticActions = () => effects.push("action")
  s.pluginBridge.event = () => effects.push("event")
  s.showBanner = () => effects.push("banner")
  s.publishEntry(plain2, s.entries.slice(), false, 3)
  assert.deepEqual(effects, ["action", "event"])
  assert.deepEqual(Array.from(s.entries, e => e.key), ["plain1", "prompt1"])
  assert.equal(liveRefs.prompt1 !== undefined, true)

  // Now push two more pending prompts so hard limit (2) is exceeded: oldest pending prompt1 must be explicitly dismissed.
  const prompt2 = { key: "prompt2", live: true, actions: [{ id: "approve" }], ts: 4 }
  const prompt3 = { key: "prompt3", live: true, actions: [{ id: "approve" }], ts: 5 }
  s.publishEntry(prompt2, s.entries.slice(), false, 4)
  assert.deepEqual(Array.from(s.entries, e => e.key), ["prompt2", "prompt1"])
  assert.ok(dismissedRefs.includes("plain1"))
  assert.ok(dismissedBanners.includes("plain1"))
  assert.equal(liveRefs.plain1, undefined)

  s.publishEntry(prompt3, s.entries.slice(), false, 5)
  assert.deepEqual(Array.from(s.entries, e => e.key), ["prompt3", "prompt2"])
  assert.ok(dismissedRefs.includes("prompt1"))
  assert.ok(dismissedBanners.includes("prompt1"))
  assert.ok(removedThumbs.includes("prompt1"))
  assert.equal(liveRefs.prompt1, undefined)
})

test("createPolicyPersistQueue serializes persistence before shortcut sync, records signature only on success, retries failures and prevents older writes winning", () => {
  const trace = []
  let retryScheduled = null
  let pendingWritePolicy = null
  let pendingWriteQuiet = null
  let pendingSync = null

  const queue = Policy.createPolicyPersistQueue({
    retryBaseMs: 50,
    retryMaxMs: 500,
    writePolicy(payload, done) {
      trace.push(["writePolicy", payload])
      pendingWritePolicy = done
    },
    writeQuiet(payload, done) {
      trace.push(["writeQuiet", payload])
      pendingWriteQuiet = done
    },
    syncShortcuts(done) {
      trace.push(["syncShortcuts"])
      pendingSync = done
    },
    scheduleRetry(delay, count) {
      retryScheduled = { delay, count }
    },
    cancelRetry() {
      retryScheduled = null
    }
  })

  // Enqueue v1; while v1 writePolicy is in flight, enqueue v2 then v3 (v2 must be coalesced away).
  queue.enqueue({ policyJson: "P1", quietJson: "Q1", shortcutsSig: "S1" })
  queue.enqueue({ policyJson: "P2", quietJson: "Q2", shortcutsSig: "S2" })
  queue.enqueue({ policyJson: "P3", quietJson: "Q3", shortcutsSig: "S3" })
  assert.equal(trace.length, 1)
  assert.deepEqual(trace[0], ["writePolicy", "P1"])

  // Finish P1 writePolicy: because P3 is pending, stale Q1 and syncShortcuts must be skipped and P3 starts next!
  const doneP1 = pendingWritePolicy
  pendingWritePolicy = null
  doneP1(true)
  assert.deepEqual(trace, [
    ["writePolicy", "P1"],
    ["writePolicy", "P3"]
  ])
  assert.equal(queue.lastSyncedShortcuts(), "")

  // Finish P3 writePolicy -> writeQuiet -> syncShortcuts (fail once).
  pendingWritePolicy(true)
  assert.deepEqual(trace.at(-1), ["writeQuiet", "Q3"])
  pendingWriteQuiet(true)
  assert.deepEqual(trace.at(-1), ["syncShortcuts"])
  pendingSync(false, "hyprctl busy")

  // Signature MUST NOT be recorded on failure, and retry must be scheduled.
  assert.equal(queue.lastSyncedShortcuts(), "")
  assert.equal(queue.lastError(), "hyprctl busy")
  assert.deepEqual(retryScheduled, { delay: 50, count: 1 })

  // Retry succeeds -> signature is recorded only now.
  queue.enqueue({ policyJson: "P3", quietJson: "Q3", shortcutsSig: "S3" })
  assert.equal(retryScheduled, null)
  pendingWritePolicy(true)
  pendingWriteQuiet(true)
  pendingSync(true)
  assert.equal(queue.lastSyncedShortcuts(), "S3")
  assert.equal(queue.lastError(), "")
  assert.equal(queue.retryCount(), 0)

  // Subsequent non-shortcut policy write (same shortcutsSig S3) skips syncShortcuts.
  const beforeLen = trace.length
  queue.enqueue({ policyJson: "P4", quietJson: "Q4", shortcutsSig: "S3" })
  pendingWritePolicy(true)
  pendingWriteQuiet(true)
  assert.deepEqual(trace.slice(beforeLen), [
    ["writePolicy", "P4"],
    ["writeQuiet", "Q4"]
  ])

  // Policy write failure must NOT run writeQuiet or syncShortcuts.
  const beforeFailLen = trace.length
  queue.enqueue({ policyJson: "P5", quietJson: "Q5", shortcutsSig: "S5" })
  pendingWritePolicy(false, "ENOSPC")
  assert.deepEqual(trace.slice(beforeFailLen), [["writePolicy", "P5"]])
  assert.equal(queue.lastSyncedShortcuts(), "S3")
  assert.equal(queue.lastError(), "ENOSPC")
  assert.equal(retryScheduled.count, 1)
})

test("Service.qml streams history and policy persistence via stdin rather than argv", () => {
  const svc = fs.readFileSync(path.join(__dirname, "../Service.qml"), "utf8")
  const writer = fs.readFileSync(path.join(__dirname, "../components/AtomicFileWriter.qml"), "utf8")
  assert.doesNotMatch(svc, /os\.write\(fd,\s*sys\.argv\[2\]/)
  assert.doesNotMatch(svc, /Quickshell\.execDetached\(\[\s*shortcutsHelper/)
  assert.match(writer, /sys\.stdin\.buffer\.read\(\)/)
  assert.match(writer, /os\.replace\(tmp,\s*p\)/)
  assert.match(svc, /Policy\.createPolicyPersistQueue\(/)
})

test("primaryDisplayName keeps banners on the built-in panel, not the focused monitor", () => {
  // The laptop sits between two external displays; Hyprland focus moves with the pointer.
  const screens = [{ name: "DP-1", id: 1 }, { name: "eDP-1", id: 0 }, { name: "DP-3", id: 2 }]
  assert.equal(Policy.primaryDisplayName(screens), "eDP-1")
  assert.equal(Policy.primaryDisplayName([{ name: "DP-3", id: 2 }, { name: "DP-1", id: 1 }]), "DP-1")
  assert.equal(Policy.primaryDisplayName([{ name: "HDMI-A-1" }, { name: "DP-2" }]), "HDMI-A-1")
  assert.equal(Policy.primaryDisplayName([]), "")
})

test("listInstalledApps reads the launcher's apps by desktop id, sorted by name", () => {
  const apps = Policy.listInstalledApps([
    { id: "org.gnome.Nautilus", name: "Files" },
    { id: "com.t3tools.T3Code", name: "T3 Code" },
    { id: "hidden-helper", name: "Helper", noDisplay: true },
    { id: "com.t3tools.T3Code.desktop", name: "T3 Code duplicate" },
    { id: "no-name", name: "" },
    { id: "alacritty", name: "Alacritty" },
  ])
  assert.deepEqual(Array.from(apps, a => a.appKey), ["alacritty", "org.gnome.nautilus", "com.t3tools.t3code"])
  assert.deepEqual(Array.from(apps, a => a.appName), ["Alacritty", "Files", "T3 Code"])
  // A notification's desktop-entry hint lands on the same key as its launcher entry.
  assert.equal(Policy.normalizeAppKey("com.t3tools.T3Code", "T3 Code Nightly"), apps[2].appKey)
})

test("listInstalledApps leaves out what Omarchy's launcher hides", () => {
  const hides = Policy.parseHiddenDesktopIds("avahi-discover\nbssh.desktop\n\n", false)
  const scan = Policy.parseHiddenDesktopIds("hidden\tbvnc\ndock-click\tnew\talacritty\n", true)
  assert.deepEqual(Object.keys(scan), ["bvnc"])
  const apps = Policy.listInstalledApps([
    { id: "avahi-discover", name: "Avahi Zeroconf Browser" },
    { id: "bssh", name: "Avahi SSH Server Browser" },
    { id: "bvnc", name: "Avahi VNC Server Browser" },
    { id: "alacritty", name: "Alacritty" },
  ], [hides, scan])
  assert.deepEqual(Array.from(apps, a => a.appName), ["Alacritty"])
})

test("an app added by name keeps its custom flag through normalization", () => {
  const p = Policy.normalizePolicy({ apps: {
    "my backup script": { label: "My backup script", custom: true },
    "slack": { label: "Slack", custom: "yes" },
  } })
  assert.equal(p.apps["my backup script"].custom, true)
  assert.equal(p.apps["slack"].custom, undefined)
  // Launcher ids that collide with Object.prototype names are ordinary apps.
  const apps = Policy.listInstalledApps([{ id: "constructor", name: "Constructor" }], [Policy.parseHiddenDesktopIds("", false)])
  assert.deepEqual(Array.from(apps, a => a.appKey), ["constructor"])
})

test("installed apps classify into desktop categories, web apps, and terminal utilities", () => {
  const entries = [
    { id: "Linear", name: "Linear", categories: [], execString: "omarchy-launch-webapp https://linear.app" },
    { id: "msedge-ompifgpmddkgmclendfeacglnodjjndh-Default", name: "Microsoft Teams (PWA)", categories: [], execString: "/opt/microsoft/msedge/microsoft-edge --profile-directory=Default --app-id=ompifgpmddkgmclendfeacglnodjjndh" },
    { id: "chrome-agimnkijcaahngcdmfeangaknmldooml-Default", name: "YouTube", categories: [], execString: "/opt/helium-browser-bin/helium-wrapper --profile-directory=Default --app-id=agimnkijcaahngcdmfeangaknmldooml" },
    { id: "cursor", name: "Cursor", categories: ["TextEditor", "Development", "IDE"], execString: "cursor %U" },
    { id: "teams-for-linux", name: "Teams for Linux", categories: ["Chat", "Network", "Office"], execString: "teams-for-linux" },
    { id: "wordcraft", name: "WordCraft", categories: ["Office", "WordProcessor"], execString: "wordcraft %F" },
    { id: "cliamp", name: "cliamp", categories: ["Audio", "Music", "AudioVideo"], execString: "cliamp" },
    { id: "gimp", name: "GIMP", categories: ["Graphics", "2DGraphics"], execString: "gimp" },
    { id: "Docker", name: "Docker", categories: [], execString: "xdg-terminal-exec --app-id=TUI.tile -e omarchy-launch-docker-tui" },
    { id: "omacalc", name: "Calculator", categories: ["Utility", "Calculator"], execString: "omacalc" },
    { id: "cups", name: "Manage Printing", categories: ["System", "Settings"], execString: "xdg-open http://localhost:631/" },
    { id: "steam", name: "Steam", categories: ["Network", "Game"], execString: "steam" },
    { id: "balatro", name: "Balatro", categories: ["Game"], execString: "balatro" },
    { id: "mystery", name: "Mystery Tool", categories: [], execString: "/usr/bin/mystery" },
  ]
  const apps = Policy.listInstalledApps(entries)
  const byName = Object.fromEntries(apps.map(a => [a.appName, a.group]))
  assert.equal(byName["Linear"], "web")
  assert.equal(byName["Microsoft Teams (PWA)"], "web")
  assert.equal(byName["YouTube"], "web")
  assert.equal(byName["Cursor"], "development")
  // First standard XDG main category wins when an app lists several.
  assert.equal(byName["Teams for Linux"], "internet")
  assert.equal(byName["Steam"], "internet")
  assert.equal(byName["WordCraft"], "office")
  assert.equal(byName["cliamp"], "media")
  assert.equal(byName["GIMP"], "media")
  // Omarchy TUI terminal app lands in utilities, not web apps.
  assert.equal(byName["Docker"], "utilities")
  assert.equal(byName["Calculator"], "utilities")
  assert.equal(byName["Manage Printing"], "system")
  assert.equal(byName["Balatro"], "games")
  assert.equal(byName["Mystery Tool"], "other")

  const grouped = Policy.groupInstalledApps(apps)
  assert.deepEqual(Array.from(grouped, g => g.id), ["web", "development", "office", "internet", "media", "utilities", "system", "games", "other"])
  assert.deepEqual(Array.from(grouped, g => g.label), ["Web apps", "Development", "Office", "Internet", "Media", "Utilities", "System & settings", "Games", "Other"])
  // Empty groups are omitted.
  const webOnly = Policy.groupInstalledApps(apps.filter(a => a.group === "web"))
  assert.deepEqual(Array.from(webOnly, g => g.id), ["web"])
  assert.equal(webOnly[0].apps.length, 3)
})

test("summary items flag approvals, skip media and track the notification set", () => {
  const now = Date.UTC(2026, 11, 1, 9, 0)
  const entries = [
    { key: "a", revision: 1, app: "Cursor", summary: "Approve terminal command", body: "ls", ts: now - 9 * 3600000, live: true, actions: [{ id: "allow" }] },
    { key: "b", revision: 2, app: "Spotify", summary: "Song", isMedia: true, ts: now },
    { key: "c", revision: 1, app: "Mail", summary: "Server down", urgency: 2, ts: now - 30 * 60000 },
  ]
  const items = Policy.summaryItems(entries, now)
  assert.equal(items.length, 2)
  assert.equal(items[0].flag, "needs action")
  assert.equal(items[0].ago, "9h ago")
  assert.equal(items[1].flag, "urgent")
  assert.equal(items[1].ago, "30m ago")
  const before = Policy.summaryFingerprint(entries)
  assert.equal(before, "a:1|c:1")
  assert.notEqual(Policy.summaryFingerprint([{ key: "d", revision: 1 }, ...entries]), before)
  assert.equal(Policy.summaryFingerprint(entries.slice().map(e => ({ ...e }))), before)
})
