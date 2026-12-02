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
        // Apps & Rules: Omarchy's Apps list, plus an app added by name.
        sw.navigateTo("apps")
        root.stage = 72
        return
      case 72: {
        var installed = sw.installedRows.length
        // Through the window's add flow: open, type, press its Add app button.
        sw.openAppAdd()
        sw.appAddName = "My backup script"
        root.find(sw.contentItem, function(i) { return i.objectName === "appAddSubmit" }).clicked()
        var added = sw.appAddOpen ? sw.appAddError : ""
        var dup = svc.addCustomApp("my backup script")
        var empty = svc.addCustomApp("   ")
        // An installed app's name is refused, so it can't get a second row.
        var firstInstalled = sw.installedRows.length > 0 ? sw.installedRows[0].appName : ""
        var installedDup = firstInstalled ? svc.addCustomApp(firstInstalled.toUpperCase()) : "none installed"
        // A name that is also an Object.prototype key is an ordinary app.
        var ctorAdded = svc.addCustomApp("constructor")
        var ctorListed = sw.yourApps.filter(function(a) { return a.appKey === "constructor" }).length
        svc.removeAppRules("constructor")
        // With no rule yet, the setters treat the key as an ordinary app too.
        svc.setAppCoalesce("constructor", "Constructor", "latest")
        var ctorRule = Object.prototype.hasOwnProperty.call(svc.policy.apps, "constructor") ? svc.policy.apps["constructor"].coalesce : ""
        var ctorSaved = JSON.stringify(svc.policy.apps).indexOf('"constructor"') >= 0
        svc.removeAppRules("constructor")
        // A refused name keeps the editor open with the reason.
        sw.openAppAdd()
        sw.appAddName = "MY BACKUP SCRIPT"
        sw.submitAppAdd()
        var dupShown = sw.appAddOpen && sw.appAddError.length > 0
        sw.appFilter = "zz-no-such-app-zz"
        root.report.apps = { installed: installed, added: added, dup: dup, empty: empty, dupShown: dupShown, installedDup: installedDup, ctorAdded: ctorAdded, ctorListed: ctorListed, ctorRule: ctorRule, ctorSaved: ctorSaved,
                             noMatch: sw.filteredInstalledRows.length }
        sw.appFilter = ""
        root.stage = 73
        return
      }
      case 73: {
        var mine = sw.yourApps.filter(function(a) { return a.appKey === "my backup script" })
        var row = root.find(sw.contentItem, function(i) { return i.appKey === "my backup script" && i.removable !== undefined })
        root.report.apps.listed = mine.length
        root.report.apps.removable = !!(row && row.removable)
        root.report.apps.ruleLabel = svc.policy.apps["my backup script"] ? svc.policy.apps["my backup script"].label : ""
        root.shot("v4-apps")
        sw.navigateTo("actions")
        sw.newActionRule()
        sw.setAct("name", "Picker test")
        sw.setAct("source", "app")
        sw.pickActionSource()
        root.stage = 730
        return
      }
      case 730: {
        if (!sw.actDraft.appKey) return
        if (sw.actDraft.appKey !== "picker-web") return root.fail("web app picker lost the desktop ID")
        sw.pickActionSource()
        root.stage = 7301
        return
      }
      case 7301: {
        if (sw.actDraft.appKey === "picker-web") return
        var built = sw.actionRuleFromDraft(sw.actDraft)
        if (!built.rule || built.rule.match.appKey !== "my backup script") return root.fail("sender picker lost the service ID")
        sw.setAct("source", "webhook")
        sw.setAct("webhookId", "previous-hook")
        sw.pickActionSource()
        root.stage = 7302
        return
      }
      case 7302: {
        if (sw.actDraft.webhookId !== "") return
        sw.closeActionEditor()
        sw.navigateTo("apps")
        root.stage = 731
        return
      }
      case 731: {
        sw.closeAppAdd()
        root.report.apps.closed = !sw.appAddOpen
        root.stage = 74
        return
      }
      case 74: {
        // The row's own × button.
        var row = root.find(sw.contentItem, function(i) { return i.appKey === "my backup script" && i.removable !== undefined })
        root.find(row, function(i) { return i.objectName === "appRemove" }).clicked()
        root.stage = 741
        return
      }
      case 741: {
        // Installed apps subsections: every installed app lands in exactly one group,
        // folding a group animates its body to zero height, and filtering unfolds matches.
        var groups = sw.installedAppGroups
        var groupTotal = 0
        for (var gi = 0; gi < groups.length; gi++) groupTotal += groups[gi].apps.length
        root.report.apps.groupCount = groups.length
        root.report.apps.groupTotal = groupTotal
        root.report.apps.groupIds = groups.map(function(g) { return g.id })
        if (groups.length > 0) {
          var gid = groups[0].id
          root.report.apps.foldedGroupId = gid
          root.report.apps.foldedSampleApp = groups[0].apps[0].appName
          var ghdr = root.find(sw.contentItem, function(i) { return i.objectName === "appGroupHeader-" + gid })
          var garea = null
          for (var gk = 0; gk < ghdr.children.length; gk++) if (ghdr.children[gk].pressAndHoldInterval !== undefined) garea = ghdr.children[gk]
          garea.clicked(null)
        }
        root.ticks = 0
        root.stage = 742
        return
      }
      case 742: {
        if (root.ticks < 4) return
        var gid = root.report.apps.foldedGroupId
        var gbody = gid ? root.find(sw.contentItem, function(i) { return i.objectName === "appGroupBody-" + gid }) : null
        root.report.apps.collapsedAppGroups = svc.settingsCollapsedAppGroups
        root.report.apps.foldedAppBodyZero = !!(gbody && gbody.height === 0 && gbody.opacity === 0)
        // Filtering for an app inside the folded group temporarily unfolds it.
        sw.appFilter = root.report.apps.foldedSampleApp || ""
        root.ticks = 0
        root.stage = 743
        return
      }
      case 743: {
        if (root.ticks < 4) return
        var gid = root.report.apps.foldedGroupId
        var gbody = gid ? root.find(sw.contentItem, function(i) { return i.objectName === "appGroupBody-" + gid }) : null
        root.report.apps.filterUnfoldedBody = !!(gbody && gbody.height > 0 && gbody.opacity > 0.9)
        root.report.apps.collapsedPreservedDuringFilter = svc.settingsCollapsedAppGroups
        sw.appFilter = ""
        root.stage = 75
        return
      }
      case 75:
        root.report.apps.afterRemove = sw.yourApps.filter(function(a) { return a.appKey === "my backup script" }).length
        // Appearance: upload an icon through bin/bar-icon-import.
        sw.navigateTo("appearance")
        svc.importBarIcon(GOOD_ICON)
        root.stage = 76
        return
      case 76: {
        if (svc.barIconImporting) return
        var mark = root.find(sw.contentItem, function(i) { return i.objectName === "brandMark" })
        root.report.icon = { barIcon: svc.design.barIcon, path: svc.design.customIcon, error: svc.barIconError,
                             mark: mark ? String(mark.source) : "" }
        root.shot("v4-icon")
        sw.scrollToItem(root.find(sw.contentItem, function(i) { return i.objectName === "customIconRow" }))
        root.stage = 761
        return
      }
      case 761:
        root.shot("v4-icon-row")
        // A JPEG renamed .svg is refused and the upload stays.
        svc.importBarIcon(BAD_ICON)
        root.stage = 77
        return
      case 77: {
        if (svc.barIconImporting) return
        root.report.icon.badError = svc.barIconError
        root.report.icon.afterBad = svc.design.customIcon
        root.find(sw.contentItem, function(i) { return i.objectName === "customIconRemove" }).clicked()
        root.stage = 78
        return
      }
      case 78:
        root.report.icon.afterRemove = { barIcon: svc.design.barIcon, path: svc.design.customIcon }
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

        applications = tmp / "data" / "applications"
        applications.mkdir()
        (applications / "picker-web.desktop").write_text(
            "[Desktop Entry]\nType=Application\nName=Picker Web\nExec=omarchy-launch-webapp https://example.test\n"
        )
        picker = tmp / "bin" / "omarchy-menu-select"
        picker.write_text("""#!/usr/bin/env python3
import sys
from pathlib import Path
flag = Path(__file__).with_suffix('.picked')
if sys.argv[1] == 'Choose webhook':
    suffix = 'Any webhook'
elif flag.exists():
    suffix = 'Services & other senders · my backup script'
else:
    suffix = 'Web apps · picker-web'
    flag.touch()
row = next(option for option in sys.argv[2:] if option.endswith(suffix))
print(row.split('\\t', 1)[1])
""")
        picker.chmod(0o755)

        result = tmp / "result.json"
        shell = tmp / "shell.qml"
        good = tmp / "my-icon.svg"
        good.write_text('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="9" fill="none" stroke="#7aa2f7" stroke-width="2.5"/><circle cx="12" cy="12" r="3" fill="#7aa2f7"/></svg>')
        bad = tmp / "photo.svg"
        bad.write_bytes(b"\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00" + b"\x00" * 64)
        shell.write_text(SHELL.replace("OUT + ", json.dumps(str(out)) + " + ").replace("RESULT", json.dumps(str(result)))
                         .replace("GOOD_ICON", json.dumps(str(good))).replace("BAD_ICON", json.dumps(str(bad))))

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
        a = report["apps"]
        assert a["installed"] > 0, f"no installed apps picked up from the Apps list: {a}"
        assert a["added"] == "" and a["listed"] == 1 and a["removable"] and a["ruleLabel"] == "My backup script", a
        assert a["dup"] and a["empty"] and a["dupShown"], f"duplicate or empty names must be refused: {a}"
        assert a["closed"], a
        assert a["ctorRule"] == "latest" and a["ctorSaved"], f"setters must store a rule for constructor: {a}"
        assert a["ctorAdded"] == "" and a["ctorListed"] == 1, f"an app named constructor must get a row: {a}"
        assert "Installed apps" in a["installedDup"], f"an installed app's name must be refused: {a}"
        assert a["noMatch"] == 0 and a["afterRemove"] == 0, a
        assert a["groupCount"] >= 2 and a["groupTotal"] == a["installed"], f"installed apps must split across groups without losing any: {a}"
        assert a["collapsedAppGroups"] == [a["foldedGroupId"]] and a["foldedAppBodyZero"], f"folding an app category must collapse its body and persist on Service: {a}"
        assert a["filterUnfoldedBody"] and a["collapsedPreservedDuringFilter"] == [a["foldedGroupId"]], f"filtering must unfold matching folded categories without losing fold state: {a}"
        ic = report["icon"]
        assert ic["barIcon"] == "custom" and ic["error"] == "", ic
        assert ic["path"].startswith(str(tmp / "state")) and "/bar-icon-" in ic["path"], ic
        assert ic["mark"] == "file://" + ic["path"], f"the Settings mark must show the uploaded icon: {ic}"
        assert "PNG or SVG" in ic["badError"] and ic["afterBad"] == ic["path"], ic
        assert ic["afterRemove"] == {"barIcon": "bell", "path": ""}, ic
        assert not os.path.exists(ic["path"]), "Remove must delete the uploaded file"
        assert not problems, "QML warnings:\n" + "\n".join(problems)

        print(json.dumps({"icon": report["icon"], "apps": report["apps"], "search": s, "afterEnter": report["afterEnter"], "collapsed": report["collapsed"],
                          "afterNavigate": report["afterNavigate"], "shots": report["shots"]}, indent=1))
        print("settings-render: OK")


if __name__ == "__main__":
    main()
