#!/usr/bin/env python3
"""Render notification cards in an isolated Quickshell and check their action row.

The quick actions (Send to AI, Copy, Snooze, Mute, Hide on banners, Close)
stay folded away at rest and show on one row when the card is hovered or
focused. At each width the row keeps as many labels as fit: every button sits
on the same line inside the card, and showing one more label would overflow it.

Run with: python3 tests/card-actions.py [--out DIR]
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
  // The drawer column is never narrower than 340 minus padding.
  property var widths: [460, 420, 380, 300]
  FloatingWindow {
    id: w
    implicitWidth: 1000
    implicitHeight: 420
    color: svc.surface
    Flow {
      id: col
      x: 16; y: 16; width: 960; spacing: 16
      // A card inside an expanded stack, with no summary: no header, so ··· sits
      // by the time, and that row must stay even without a title.
      C.NotificationCard {
        id: stacked
        width: 420
        service: svc
        compactChild: true
        entry: ({ key: "kc", appName: "T3 Code", summary: "", body: "Stacked child with no summary", time: Date.now(), urgency: 1, revision: 1 })
      }
      Repeater {
        model: root.widths.length * 2
        delegate: C.NotificationCard {
          required property int index
          readonly property bool probe: true
          width: root.widths[Math.floor(index / 2)]
          service: svc
          isBanner: index % 2 === 1
          entry: ({ key: "k" + index, appName: "T3 Code", summary: "Thread completed", body: "Normalize Cursor Approval Notifications", time: Date.now() - 60000, urgency: 1, revision: 1 })
        }
      }
    }
  }
  function find(item, pred, out) {
    if (!item) return out
    if (pred(item)) out.push(item)
    var k = item.children || []
    for (var i = 0; i < k.length; i++) find(k[i], pred, out)
    return out
  }
  property var rest: []
  // At rest the row is folded away; then make every card hot (the same state a
  // hover or keyboard focus gives) and let the row unfold.
  Timer {
    interval: 1500
    running: true
    onTriggered: {
      var cards = root.find(col, function(i) { return i.probe === true }, [])
      root.rest = cards.map(function(c) {
        var q = root.find(c, function(i) { return i.collapseOrder !== undefined }, [])[0]
        return { hot: c.hot, height: q.height, visible: q.visible }
      })
      cards.forEach(function(c) { c.overflowOpen = true })
      measure.start()
    }
  }
  Timer {
    id: measure
    interval: 500
    onTriggered: {
      var cards = root.find(col, function(i) { return i.probe === true }, [])
      var rows = cards.map(function(c) { return root.find(c, function(i) { return i.collapseOrder !== undefined }, [])[0] })
      var more = root.find(stacked, function(i) { return i.label === "More actions" && i.glyph !== undefined }, [])
      var report = { stackedMore: more.some(function(m) { return m.parent.visible }), rest: root.rest, cards: [] }
      report.cards = rows.map(function(q, n) {
        var btns = q.collapseOrder
        var tops = btns.map(function(b) { return Math.round(b.mapToItem(q, 0, 0).y) })
        var lefts = btns.map(function(b) { return b.mapToItem(q, 0, 0).x })
        var rights = btns.map(function(b) { return b.mapToItem(q, 0, 0).x + b.width })
        return { width: q.width, banner: cards[n].isBanner, level: q.level, count: btns.length,
                 shown: btns.filter(function(b) { return b.visible }).map(function(b) { return b.label }),
                 used: q.rowWidth(q.level), oneMore: q.level > 0 ? q.rowWidth(q.level - 1) : null,
                 tops: tops, minLeft: Math.min.apply(null, lefts), maxRight: Math.max.apply(null, rights),
                 labels: btns.map(function(b) { return b.iconOnly ? "" : b.label }) }
      })
      writer.command = ["python3", "-c", "import sys; open(sys.argv[1], 'w').write(sys.argv[2])", RESULT, JSON.stringify(report)]
      col.grabToImage(function(r) { r.saveToFile(OUT + "/cards.png"); writer.running = true })
    }
  }
  Process { id: writer; onExited: Qt.exit(0) }
}
"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=None, help="directory for the PNG (default: a temp dir)")
    args = ap.parse_args()

    with tempfile.TemporaryDirectory(prefix="watchout-card-actions-") as td:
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

        proc = subprocess.run(["quickshell", "--no-color", "-p", str(shell)], env=env, capture_output=True, text=True, timeout=60)
        log = proc.stdout + proc.stderr
        baseline = ("org.freedesktop.portal", "quickshell.qmlscanner", "HYPRLAND_INSTANCE_SIGNATURE", "Could not connect to DBus")
        problems = [l for l in log.splitlines()
                    if re.search(r"\b(WARN|ERROR)\b", l) and not any(b in l for b in baseline)]
        if proc.returncode != 0 or not result.exists():
            print(log, file=sys.stderr)
            raise SystemExit(f"quickshell exited {proc.returncode}")
        report = json.loads(result.read_text())
        rows = report["cards"]
        # The real pointer may rest on one card, so check the row follows each card's hot state.
        for r in report["rest"]:
            assert (r["height"] > 0) == r["hot"] and r["visible"] == r["hot"], f"actions don't follow hover: {r}"
        assert sum(not r["hot"] for r in report["rest"]) >= len(report["rest"]) - 1, report["rest"]
        assert report["stackedMore"], "a card inside an expanded stack has no ··· for its Actions rules"

        assert len(rows) == 8, f"expected 8 cards with an action row, got {len(rows)}"
        for r in rows:
            want = ["Close", "Hide", "Mute", "Snooze", "Copy", "Send to AI"] if r["banner"] else ["Close", "Mute", "Snooze", "Copy", "Send to AI"]
            assert r["shown"] == want, f"width {r['width']} banner={r['banner']}: shows {r['shown']}"
            assert len(set(r["tops"])) == 1, f"buttons wrap at width {r['width']}: {r}"
            assert r["minLeft"] >= 0 and r["maxRight"] <= r["width"] + 0.5, f"row overflows at width {r['width']}: {r}"
            assert r["used"] <= r["width"], r
            assert r["oneMore"] is None or r["oneMore"] > r["width"], f"a label was dropped that fits: {r}"
        assert any(r["level"] == 0 for r in rows), "no width kept every label"
        assert not problems, "QML warnings:\n" + "\n".join(problems)

        for r in rows:
            print(f"width {r['width']:>4}: " + " · ".join(l or "◻" for l in r["labels"]))
        print("card-actions: OK")


if __name__ == "__main__":
    main()
