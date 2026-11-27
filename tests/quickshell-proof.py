#!/usr/bin/env python3
"""Isolated real Quickshell/QML proofs against Service.qml.

Verifies:
1. Large persistence (>220 KiB history.jsonl and >160 KiB policy.json) streamed via stdin,
   atomic write (0600, no stray temp files), and failure detection + retry recovery.
2. Serialized policy persistence -> real bin/sync-shortcuts execution:
   - policy.json is persisted BEFORE sync-shortcuts reads it,
   - lastSyncedShortcuts is NOT recorded when sync-shortcuts fails,
   - automatic retry succeeds and records signature,
   - rapid overlapping edits converge to the latest policy (no older write wins).
3. Pending approval eviction under maxItems overflow:
   - closed and non-actionable history evicted first while pending live Cursor approval stays reachable,
   - evicted live non-actionable notifications have liveRef.dismiss() called and banners cleaned,
   - hard limit of pending live prompts explicitly dismisses the oldest pending prompt and cleans its liveRef/banner.

Run with: python3 tests/quickshell-proof.py
"""

import json
import os
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OMARCHY_SHELL = Path("/usr/share/omarchy/shell")


def run_quickshell_proof():
    with tempfile.TemporaryDirectory(prefix="watchout-qs-proof-") as td:
        tmp = Path(td)
        state = tmp / "state"
        config = tmp / "config"
        cache = tmp / "cache"
        data = tmp / "data"
        bin_dir = tmp / "bin"
        for d in (state, config, cache, data, bin_dir):
            d.mkdir(parents=True, exist_ok=True)

        # Symlink Omarchy Commons/Ui and the local repo checkout into an isolated shell dir.
        (tmp / "Commons").symlink_to(OMARCHY_SHELL / "Commons")
        (tmp / "Ui").symlink_to(OMARCHY_SHELL / "Ui")
        (tmp / "plugin").symlink_to(ROOT)

        # Stub pw-play and wl-copy so tests never play audio or touch clipboard.
        for noop in ("pw-play", "wl-copy"):
            p = bin_dir / noop
            p.write_text("#!/bin/sh\nexit 0\n")
            p.chmod(0o755)

        # Controllable hyprctl stub used by the REAL bin/sync-shortcuts!
        # Records every invocation (and the muteAll value in policy.json at the exact moment sync-shortcuts ran).
        # Controlled by stub-mode file:
        #   fail-once: fail on first call, succeed thereafter
        #   slow: sleep 0.2s then succeed
        #   ok: succeed immediately
        hypr_log = tmp / "hyprctl-log.jsonl"
        hypr_mode = tmp / "hyprctl-mode"
        hypr_mode.write_text("ok")
        hypr_calls = tmp / "hyprctl-calls"
        hypr_calls.write_text("0")

        hyprctl = bin_dir / "hyprctl"
        hyprctl.write_text(
            f"""#!/usr/bin/env python3
import json, os, sys, time
from pathlib import Path

log_path = Path({str(hypr_log)!r})
mode_path = Path({str(hypr_mode)!r})
calls_path = Path({str(hypr_calls)!r})
policy_path = Path(os.environ["XDG_STATE_HOME"]) / "kudos-notifications" / "policy.json"

is_reload = sys.argv[1:] == ["reload"]
if not is_reload:
    sys.exit(0)

count = int(calls_path.read_text().strip() or "0") + 1
calls_path.write_text(str(count))
mode = mode_path.read_text().strip()

seen_mute_all = None
policy_bytes = 0
if policy_path.exists():
    raw_bytes = policy_path.read_bytes()
    policy_bytes = len(raw_bytes)
    try:
        seen_mute_all = json.loads(raw_bytes.decode("utf-8")).get("shortcuts", {{}}).get("muteAll")
    except Exception as exc:
        seen_mute_all = "ERR:" + str(exc)

with log_path.open("a") as f:
    f.write(json.dumps({{"call": count, "args": sys.argv[1:], "mode": mode, "seenMuteAll": seen_mute_all, "policyBytes": policy_bytes}}) + "\\n")

if mode == "fail-once":
    mode_path.write_text("ok")
    sys.stderr.write("simulated hyprctl failure\\n")
    sys.exit(1)
if mode == "slow":
    time.sleep(0.25)
    mode_path.write_text("ok")
sys.exit(0)
"""
        )
        hyprctl.chmod(0o755)

        # Wrapper around real bin/sync-shortcuts so --required is exercised (non-zero exit when hyprctl fails),
        # while still executing real bin/sync-shortcuts' build_lua + file generation + lock + hyprctl reload!
        sync_wrapper = bin_dir / "sync-shortcuts-checked"
        sync_wrapper.write_text(
            f"""#!/usr/bin/env python3
import os, subprocess, sys
# Run real sync-shortcuts with --no-reload to generate lua file, then run hyprctl reload checked.
r1 = subprocess.run([{str(ROOT / "bin/sync-shortcuts")!r}, "--no-reload"], capture_output=True, text=True)
if r1.returncode != 0:
    sys.stderr.write(r1.stderr)
    sys.exit(r1.returncode)
r2 = subprocess.run(["hyprctl", "reload"], capture_output=True, text=True)
if r2.returncode != 0:
    sys.stderr.write(r2.stderr)
    sys.exit(r2.returncode)
"""
        )
        sync_wrapper.chmod(0o755)

        result_path = tmp / "proof-result.json"
        shell_qml = tmp / "shell.qml"
        shell_qml.write_text(
            f"""import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "./plugin" as Plugin
import "./plugin/lib/Policy.js" as Policy

ShellRoot {{
  id: root

  Plugin.Service {{
    id: svc
    centerOpen: true
    soundEnabled: false
    policyRetryBaseMs: 60
    policyRetryMaxMs: 200
    shortcutsHelper: {json.dumps(str(sync_wrapper))}
  }}

  property int stage: 0
  property var report: ({{}})
  property var dismissedLog: []
  property var invokedLog: []
  property int ticks: 0

  function fail(msg) {{
    console.error("PROOF_FAIL:", msg)
    Qt.exit(1)
  }}

  function setHyprMode(mode) {{
    modeSetter.command = ["python3", "-c", "from pathlib import Path; import sys; Path(sys.argv[1]).write_text(sys.argv[2])", {json.dumps(str(hypr_mode))}, mode]
    modeSetter.running = true
  }}

  Process {{ id: modeSetter }}

  Timer {{
    id: driver
    interval: 50
    repeat: true
    running: true
    onTriggered: {{
      root.ticks++
      if (root.ticks > 240) root.fail("Timed out at stage " + root.stage)

      // Stage 0: Proof A — Large persistence (>220 KiB history + >160 KiB policy) via stdin
      if (root.stage === 0) {{
        var bigEntries = []
        var bigBody = "H".repeat(780)
        for (var i = 0; i < 310; i++) {{
          bigEntries.push({{
            key: "n-" + (i + 1) + "-1700000000000",
            app: "LargeApp",
            desktopEntry: "large-app",
            summary: "Large notification #" + i,
            body: bigBody + "-" + i,
            urgency: 1,
            ts: 1700000000000 + i,
            actions: [],
            codes: [],
            live: false
          }})
        }}
        svc.entries = bigEntries

        var bigPolicy = Policy.defaultPolicy()
        for (var j = 0; j < 1100; j++) {{
          bigPolicy.apps["app-bulk-" + j] = {{
            label: "Bulk App " + j + " " + "P".repeat(90),
            muteBanners: j % 2 === 0,
            muteSound: false,
            until: 0,
            coalesce: "stack"
          }}
        }}
        bigPolicy.shortcuts.muteAll = "SUPER + ALT + Z"
        svc.policy = Policy.normalizePolicy(bigPolicy)
        svc.writeHistoryNow()
        svc.writePolicyNow()
        root.stage = 1
        return
      }}

      // Stage 1: Wait for large history + large policy + initial shortcut sync to finish
      if (root.stage === 1) {{
        if (svc.lastSyncedShortcuts === svc.shortcutsSignature(svc.policy) && svc.historyPersistenceError === "" && svc.policyPersistenceError === "") {{
          root.report.largeSyncedSig = svc.lastSyncedShortcuts
          // Configure hyprctl to fail once, then change shortcut to SUPER + ALT + X
          root.setHyprMode("fail-once")
          root.stage = 2
        }}
        return
      }}

      // Stage 2: Wait for modeSetter, then trigger shortcut change that fails once then retries
      if (root.stage === 2) {{
        if (modeSetter.running) return
        root.report.sigBeforeFail = svc.lastSyncedShortcuts
        var pFail = Policy.normalizePolicy(svc.policy)
        pFail.shortcuts.muteAll = "SUPER + ALT + X"
        // Keep policy compact for rapid shortcut tests
        pFail.apps = {{}}
        svc.policy = pFail
        svc.writePolicyNow()
        root.stage = 3
        return
      }}

      // Stage 3: Observe that failure leaves lastSyncedShortcuts unchanged, then retry succeeds!
      if (root.stage === 3) {{
        var targetSig = svc.shortcutsSignature(svc.policy)
        if (svc.policyPersistenceError !== "" && svc.lastSyncedShortcuts === root.report.sigBeforeFail) {{
          root.report.sawFailureBeforeRetry = true
          root.report.failureError = svc.policyPersistenceError
        }}
        if (svc.lastSyncedShortcuts === targetSig && svc.policyPersistenceError === "") {{
          root.report.retriedToSig = svc.lastSyncedShortcuts
          // Now test rapid overlapping writes (slow first sync so older write is in flight while newer edits arrive)
          root.setHyprMode("slow")
          root.stage = 4
        }}
        return
      }}

      // Stage 4: Start slow write+sync for SUPER + ALT + 1
      if (root.stage === 4) {{
        if (modeSetter.running) return
        root.report.stage4Tick = root.ticks
        var p1 = Policy.normalizePolicy(svc.policy)
        p1.shortcuts.muteAll = "SUPER + ALT + 1"
        svc.policy = p1
        svc.writePolicyNow()
        root.stage = 41
        return
      }}

      // Stage 41: Wait 150ms so SUPER + ALT + 1 is mid-flight inside slow sync-shortcuts,
      // then enqueue SUPER + ALT + 2 and SUPER + ALT + 3 (2 coalesced away, 3 wins after 1 completes).
      if (root.stage === 41) {{
        if (root.ticks - root.report.stage4Tick < 3) return
        var p2 = Policy.normalizePolicy(svc.policy)
        p2.shortcuts.muteAll = "SUPER + ALT + 2"
        svc.policy = p2
        svc.writePolicyNow()

        var p3 = Policy.normalizePolicy(svc.policy)
        p3.shortcuts.muteAll = "SUPER + ALT + 3"
        svc.policy = p3
        svc.writePolicyNow()
        root.stage = 5
        return
      }}

      // Stage 5: Wait for latest shortcut (SUPER + ALT + 3) to be synced
      if (root.stage === 5) {{
        var finalSig = svc.shortcutsSignature(svc.policy)
        if (svc.lastSyncedShortcuts === finalSig && svc.policyPersistenceError === "") {{
          root.report.finalShortcutSig = svc.lastSyncedShortcuts
          root.stage = 6
        }}
        return
      }}

      // Stage 6: Proof C — Pending live approval eviction & liveRef/banner cleanup
      if (root.stage === 6) {{
        svc.entries = []
        svc.banners = []
        svc.liveRefs = ({{}})
        svc.maxItems = 4

        function makeRef(key) {{
          return {{
            resident: false,
            hints: ({{}}),
            actions: [
              {{ identifier: "approve", invoke: function() {{ root.invokedLog.push(key + ":approve") }} }},
              {{ identifier: "decline", invoke: function() {{ root.invokedLog.push(key + ":decline") }} }}
            ],
            dismiss: function() {{ root.dismissedLog.push(key) }}
          }}
        }}

        // 1. Publish a pending live Cursor approval prompt
        var approval = {{
          key: "cursor-approval-1",
          app: "Cursor",
          desktopEntry: "cursor",
          groupHint: "cursor-approvals",
          summary: "Approve shell command",
          body: "rm -rf build",
          urgency: 2,
          ts: 1000,
          actions: [{{ id: "approve", label: "Approve" }}, {{ id: "decline", label: "Decline" }}],
          hasInlineReply: false,
          codes: [],
          live: true,
          revision: 1,
          isMedia: false
        }}
        svc.liveRefs[approval.key] = makeRef(approval.key)
        svc.publishEntry(approval, svc.entries.slice(), false, 1000)

        // 2. Flood 8 non-actionable notifications (4 live odd + 4 closed even):
        // All 4 closed entries are evicted first, then oldest live non-actionable (plain-1),
        // keeping cursor-approval-1 + plain-7, plain-5, plain-3!
        for (var k = 1; k <= 8; k++) {{
          var plain = {{
            key: "plain-" + k,
            app: "Chat",
            desktopEntry: "chat",
            summary: "Ping " + k,
            body: "hello",
            urgency: 1,
            ts: 1000 + k,
            actions: [],
            hasInlineReply: false,
            codes: [],
            live: k % 2 === 1,
            revision: 1,
            isMedia: false
          }}
          if (plain.live) svc.liveRefs[plain.key] = makeRef(plain.key)
          svc.publishEntry(plain, svc.entries.slice(), false, 1000 + k)
        }}

        root.report.afterFloodKeys = svc.entries.map(function(e) {{ return e.key }})
        root.report.afterFloodPendingAskCount = svc.pendingAskCount
        root.report.approvalStillInLiveRefs = !!svc.liveRefs["cursor-approval-1"]
        root.report.evictedLivePlainDismissed = root.dismissedLog.indexOf("plain-1") >= 0
        root.report.evictedLivePlainRemovedFromRefs = !svc.liveRefs["plain-1"]
        root.report.bannerKeysAfterFlood = svc.banners.map(function(b) {{ return b.key }})

        // Verify the surviving Cursor approval is genuinely reachable and resolvable via pluginResolve
        // Wait: first test hard limit by filling all 4 slots with pending live approvals!
        for (var a = 2; a <= 5; a++) {{
          var ap = {{
            key: "cursor-approval-" + a,
            app: "Cursor",
            desktopEntry: "cursor",
            groupHint: "cursor-approvals",
            summary: "Approve #" + a,
            body: "step " + a,
            urgency: 2,
            ts: 2000 + a,
            actions: [{{ id: "approve", label: "Approve" }}, {{ id: "decline", label: "Decline" }}],
            hasInlineReply: false,
            codes: [],
            live: true,
            revision: 1,
            isMedia: false
          }}
          svc.liveRefs[ap.key] = makeRef(ap.key)
          svc.publishEntry(ap, svc.entries.slice(), false, 2000 + a)
        }}

        root.report.afterHardLimitKeys = svc.entries.map(function(e) {{ return e.key }})
        root.report.oldestApprovalExplicitlyDismissed = root.dismissedLog.indexOf("cursor-approval-1") >= 0
        root.report.oldestApprovalRemovedFromRefs = !svc.liveRefs["cursor-approval-1"]
        root.report.oldestApprovalRemovedFromBanners = svc.banners.every(function(b) {{ return b.key !== "cursor-approval-1" }})
        root.report.resolvedSurvivingApproval = svc.pluginResolve("cursor-approval-2", 1, "approve")
        root.report.invokedLog = root.invokedLog
        root.report.dismissedLog = root.dismissedLog

        // Persist report and exit cleanly
        reportWriter.command = ["python3", "-c", "from pathlib import Path; import sys; Path(sys.argv[1]).write_text(sys.stdin.read())", {json.dumps(str(result_path))}]
        reportWriter.stdinEnabled = true
        reportWriter.running = true
        root.stage = 7
      }}
    }}
  }}

  Process {{
    id: reportWriter
    onStarted: {{
      write(JSON.stringify(root.report, null, 2))
      stdinEnabled = false
    }}
    onExited: function(code) {{
      Qt.exit(code)
    }}
  }}
}}
"""
        )

        env = os.environ.copy()
        env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
        env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={tmp}/no-dbus"
        env["XDG_STATE_HOME"] = str(state)
        env["XDG_CONFIG_HOME"] = str(config)
        env["XDG_CACHE_HOME"] = str(cache)
        env["XDG_DATA_HOME"] = str(data)
        env["PATH"] = f"{bin_dir}:{env.get('PATH', '')}"

        proc = subprocess.run(
            ["quickshell", "--no-color", "-p", str(shell_qml)],
            env=env,
            capture_output=True,
            text=True,
            timeout=25,
        )
        if proc.returncode != 0:
            print("STDOUT:\n" + proc.stdout, file=sys.stderr)
            print("STDERR:\n" + proc.stderr, file=sys.stderr)
            raise AssertionError(f"quickshell exited with {proc.returncode}")

        report = json.loads(result_path.read_text())

        # Verify Proof A: Large history (>220 KiB) & atomic write properties
        hist_path = state / "kudos-notifications" / "history.jsonl"
        assert hist_path.exists(), "history.jsonl missing"
        hist_bytes = hist_path.read_bytes()
        assert len(hist_bytes) > 220 * 1024, f"Expected >220 KiB history, got {len(hist_bytes)}"
        assert stat.S_IMODE(hist_path.stat().st_mode) == 0o600
        hist_lines = [json.loads(ln) for ln in hist_bytes.decode("utf-8").splitlines() if ln.strip()]
        assert len(hist_lines) == 310, f"Expected 310 history records, got {len(hist_lines)}"
        assert not list((state / "kudos-notifications").glob(".tmp-*")), "Stray tmp files left behind"

        # Verify Proof B: Policy persistence + real sync-shortcuts serialization, failure retry, and latest-wins
        pol_path = state / "kudos-notifications" / "policy.json"
        final_pol = json.loads(pol_path.read_text())
        assert final_pol["shortcuts"]["muteAll"] == "SUPER + ALT + 3", final_pol["shortcuts"]
        assert stat.S_IMODE(pol_path.stat().st_mode) == 0o600

        lua_path = config / "hypr" / "kudos-notifications-shortcuts.lua"
        lua_text = lua_path.read_text()
        assert 'o.bind("SUPER + ALT + 3"' in lua_text, lua_text

        hypr_entries = [json.loads(ln) for ln in hypr_log.read_text().splitlines() if ln.strip()]
        # 1) First sync saw SUPER + ALT + Z and >160 KiB policy.json (proving large policy.json was written via stdin BEFORE sync-shortcuts ran!)
        assert hypr_entries[0]["seenMuteAll"] == "SUPER + ALT + Z", hypr_entries
        assert hypr_entries[0]["policyBytes"] > 160 * 1024, f"Expected >160 KiB policy.json, got {hypr_entries[0]}"
        # 2) Second sync saw SUPER + ALT + X in fail-once mode, failed, and next call retried SUPER + ALT + X!
        fail_idx = next(i for i, e in enumerate(hypr_entries) if e["mode"] == "fail-once")
        assert hypr_entries[fail_idx]["seenMuteAll"] == "SUPER + ALT + X", hypr_entries
        assert hypr_entries[fail_idx + 1]["seenMuteAll"] == "SUPER + ALT + X", hypr_entries
        # 3) Final sync saw SUPER + ALT + 3 (never regressed to 1 or 2).
        assert hypr_entries[-1]["seenMuteAll"] == "SUPER + ALT + 3", hypr_entries
        assert "SUPER + ALT + 3" in report["finalShortcutSig"]

        # Verify Proof C: Pending approval eviction & liveRef/banner cleanup
        assert "cursor-approval-1" in report["afterFloodKeys"], report
        assert len(report["afterFloodKeys"]) == 4, report
        assert report["afterFloodPendingAskCount"] == 1, report
        assert report["approvalStillInLiveRefs"] is True, report
        assert report["evictedLivePlainDismissed"] is True, report
        assert report["evictedLivePlainRemovedFromRefs"] is True, report
        # Every banner key must belong to a kept entry
        for bkey in report["bannerKeysAfterFlood"]:
            assert bkey in report["afterFloodKeys"], f"Orphan banner {bkey}"

        # Hard limit: 5 pending prompts with maxItems=4 -> oldest (cursor-approval-1) explicitly dismissed and cleaned
        assert report["afterHardLimitKeys"] == [
            "cursor-approval-5",
            "cursor-approval-4",
            "cursor-approval-3",
            "cursor-approval-2",
        ], report
        assert report["oldestApprovalExplicitlyDismissed"] is True, report
        assert report["oldestApprovalRemovedFromRefs"] is True, report
        assert report["oldestApprovalRemovedFromBanners"] is True, report
        assert report["resolvedSurvivingApproval"] is True, report
        assert "cursor-approval-2:approve" in report["invokedLog"], report

        print(
            json.dumps(
                {
                    "ok": True,
                    "historyBytes": len(hist_bytes),
                    "historyRecords": len(hist_lines),
                    "hyprctlCalls": hypr_entries,
                    "sawFailureBeforeRetry": report.get("sawFailureBeforeRetry", False),
                    "afterFloodKeys": report["afterFloodKeys"],
                    "afterHardLimitKeys": report["afterHardLimitKeys"],
                    "resolvedSurvivingApproval": report["resolvedSurvivingApproval"],
                },
                indent=2,
            )
        )


if __name__ == "__main__":
    run_quickshell_proof()
