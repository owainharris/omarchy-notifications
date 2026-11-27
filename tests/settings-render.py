#!/usr/bin/env python3
"""Render the Settings window in an isolated Quickshell and check its sidebar.

Opens SettingsWindow against a real Service with throwaway XDG dirs, then:
1. renders every pane and fails on any QML warning or error,
2. searches "sound" and checks the sidebar lists setting-level results
   grouped under their panes, and that Enter on a row opens its pane,
3. collapses the Automation group, checks the rows fold to zero height and
   the state is kept on the Service, and that pane navigation unfolds it,
4. saves PNGs of the idle, search and collapsed states to --out.

Run with: python3 tests/settings-render.py [--out DIR]
Needs a Wayland session (the window opens briefly on screen).
"""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OMARCHY_SHELL = Path("/usr/share/omarchy/shell")

SHELL = r"""import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "./plugin" as Plugin
import "./plugin/components" as C

ShellRoot {
  id: root
  Plugin.Service { id: svc; soundEnabled: false }

  property var report: ({ panes: [], shots: [] })
  property int stage: 0
  property int ticks: 0
  property var panes: ["general", "focus", "apps", "actions", "webhooks", "plugins", "appearance", "shortcuts"]
  property int paneIdx: 0

  C.SettingsWindow { id: sw; service: svc; implicitWidth: 960; implicitHeight: 740 }

  function find(item, pred) {
    if (!item) return null
    if (pred(item)) return item
    var kids = item.children || []
    for (var i = 0; i < kids.length; i++) { var f = find(kids[i], pred); if (f) return f }
    return null
  }
  function fail(msg) { console.error("RENDER_FAIL: " + msg); Qt.exit(1) }
  function shot(name) {
    var path = OUT + "/" + name + ".png"
    root.find(sw.contentItem, function(i) { return i.objectName === "settingsRoot" }).grabToImage(function(r) { r.saveToFile(path) })
    report.shots.push(path)
  }
  function write() {
    writer.command = ["python3", "-c", "import sys; open(sys.argv[1], 'w').write(sys.argv[2])", RESULT, JSON.stringify(report)]
    writer.running = true
  }
  Process { id: writer; onExited: Qt.exit(0) }

  Timer {
    interval: 120
    repeat: true
    running: true
    onTriggered: {
      root.ticks++
      if (root.ticks > 400) root.fail("timed out at stage " + root.stage)
      switch (root.stage) {
      case 0:
        if (!sw.contentItem || sw.contentItem.width < 100) return
        root.stage = 1
        return
      case 1:  // every pane renders
        if (root.paneIdx < root.panes.length) {
          sw.navigateTo(root.panes[root.paneIdx])
          root.report.panes.push(sw.activePane)
          root.paneIdx++
          return
        }
        sw.navigateTo("general")
        root.stage = 2
        return
      case 2:
        root.report.openScroll = root.find(sw.contentItem, function(i) { return i.contentY !== undefined && i.contentHeight > 1000 }).contentY
        root.shot("v4-general")
        // The tooltip shows for the search box once the hover delay passes.
        sw.tipEnter(root.find(sw.contentItem, function(i) { return i.objectName === "searchBox" }), "Search settings", "/", "below")
        root.stage = 3
        return
      case 3:
        if (!sw.tipShown) return
        root.shot("v4-tooltip")
        sw.tipExit(null)
        root.find(sw.contentItem, function(i) { return i.objectName === "searchField" }).text = "sound"
        root.stage = 4
        return
      case 4: {
        if (sw.searchResults.length === 0) return
        var groups = sw.searchResults.map(function(g) { return { pane: g.pane, rows: g.rows.map(function(r) { return r.title }) } })
        root.report.search = { query: sw.searchQuery, groups: groups, count: sw.searchCount }
        root.shot("v4-search")
        root.stage = 41
        return
      }
      case 41: {
        // Enter on the first setting row outside General opens its pane.
        var target = null
        for (var i = 0; i < sw.searchResults.length && !target; i++)
          if (sw.searchResults[i].pane !== "general" && sw.searchResults[i].rows.length > 0) target = sw.searchResults[i]
        if (!target) root.fail("no setting row outside General matched")
        root.report.searchTarget = target.pane
        sw.searchCursor = target.rows[0].index
        sw.activateSearchCursor()
        root.stage = 5
        return
      }
      case 5:
        root.report.afterEnter = { pane: sw.activePane, query: sw.searchQuery }
        root.shot("v4-search-opened")
        root.stage = 51
        return
      case 51:
        // A setting inside a folded disclosure is still found.
        root.find(sw.contentItem, function(i) { return i.objectName === "searchField" }).text = "base url"
        root.stage = 52
        return
      case 52:
        if (sw.searchResultsFor !== "base url") return
        root.report.baseUrl = sw.searchResults.map(function(g) { return g.pane + ":" + g.rows.map(function(r) { return r.title }).join("|") })
        root.find(sw.contentItem, function(i) { return i.objectName === "searchField" }).text = ""
        sw.navigateTo("plugins")
        // Fold "Look" through its header's own click handler.
        var hdr = root.find(sw.contentItem, function(i) { return i.objectName === "groupHeader-2" })
        var area = null
        for (var k = 0; k < hdr.children.length; k++) if (hdr.children[k].pressAndHoldInterval !== undefined) area = hdr.children[k]
        area.clicked(null)
        root.stage = 6
        root.ticks = 0
        return
      case 6:
        if (root.ticks < 4) return  // let the fold animation finish
        root.report.collapsed = { service: svc.settingsCollapsedGroups, window: sw.collapsedGroups }
        var body = root.find(sw.contentItem, function(i) { return i.clip === true && i.height === 0 && i.opacity === 0 })
        root.report.foldedBodyFound = !!body
        root.shot("v4-collapsed")
        root.stage = 7
        return
      case 7:
        sw.navigateTo("appearance")
        root.stage = 71
        return
      case 71:
        root.report.afterNavigate = { collapsed: svc.settingsCollapsedGroups, pane: sw.activePane }
        root.stage = 8
        root.ticks = 0
        return
      case 8:
        if (root.ticks < 3) return
        root.write()
        root.stage = 9
        return
      }
    }
  }
}
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=None, help="directory for PNGs (default: a temp dir)")
    args = ap.parse_args()

    with tempfile.TemporaryDirectory(prefix="watchout-settings-render-") as td:
        tmp = Path(td)
        out = Path(args.out).resolve() if args.out else tmp / "out"
        out.mkdir(parents=True, exist_ok=True)
        for d in ("state", "config", "cache", "data", "bin"):
            (tmp / d).mkdir()
        (tmp / "Commons").symlink_to(OMARCHY_SHELL / "Commons")
        (tmp / "Ui").symlink_to(OMARCHY_SHELL / "Ui")
        (tmp / "plugin").symlink_to(ROOT)
        for noop in ("pw-play", "wl-copy", "hyprctl"):
            p = tmp / "bin" / noop
            p.write_text("#!/bin/sh\nexit 0\n")
            p.chmod(0o755)

        result = tmp / "result.json"
        shell = tmp / "shell.qml"
        shell.write_text(SHELL.replace("OUT + ", json.dumps(str(out)) + " + ").replace("RESULT", json.dumps(str(result))))

        env = os.environ.copy()
        env.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
        env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={tmp}/no-dbus"
        for k, d in (("XDG_STATE_HOME", "state"), ("XDG_CONFIG_HOME", "config"), ("XDG_CACHE_HOME", "cache"), ("XDG_DATA_HOME", "data")):
            env[k] = str(tmp / d)
        env["PATH"] = f"{tmp / 'bin'}:{env.get('PATH', '')}"

        proc = subprocess.run(["quickshell", "--no-color", "-p", str(shell)], env=env, capture_output=True, text=True, timeout=90)
        log = proc.stdout + proc.stderr
        # The sandbox has no D-Bus or Hyprland, and qmlscanner can't resolve
        # Service.qml's absolute Security.js import; all expected here.
        baseline = ("org.freedesktop.portal", "quickshell.qmlscanner", "HYPRLAND_INSTANCE_SIGNATURE",
                    "Could not connect to DBus")
        problems = [l for l in log.splitlines()
                    if re.search(r"\b(WARN|ERROR)\b|RENDER_FAIL", l) and not any(b in l for b in baseline)]
        if proc.returncode != 0 or not result.exists():
            print(log, file=sys.stderr)
            raise SystemExit(f"quickshell exited {proc.returncode}")
        report = json.loads(result.read_text())

        assert report["openScroll"] == 0, f"settings opened scrolled to {report['openScroll']}"
        assert report["panes"] == ["general", "focus", "apps", "actions", "webhooks", "plugins", "appearance", "shortcuts"], report["panes"]
        s = report["search"]
        assert s["groups"], "search returned no groups"
        assert any(g["rows"] for g in s["groups"]), "search returned no setting rows"
        assert report["afterEnter"]["pane"] == report["searchTarget"], report["afterEnter"]
        assert report["afterEnter"]["query"] == "sound", "opening a result must keep the search"
        assert any(g.startswith("webhooks:") and "Advanced address" in g for g in report["baseUrl"]), report["baseUrl"]
        assert report["collapsed"]["service"] == [2], report["collapsed"]
        assert report["foldedBodyFound"], "collapsed group body did not fold to zero height"
        assert report["afterNavigate"]["collapsed"] == [], "navigating into a folded group must unfold it"
        assert not problems, "QML warnings:\n" + "\n".join(problems)

        print(json.dumps({"search": s, "afterEnter": report["afterEnter"], "collapsed": report["collapsed"],
                          "afterNavigate": report["afterNavigate"], "shots": report["shots"]}, indent=1))
        print("settings-render: OK")


if __name__ == "__main__":
    main()
