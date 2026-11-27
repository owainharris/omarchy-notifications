import QtQuick 6.11
import Quickshell.Io

Item {
  id: writer
  width: 0
  height: 0
  visible: false

  property string lastError: ""
  property bool busy: activeJob !== null
  property int retryCount: 0
  property int retryBaseMs: 250
  property int retryMaxMs: 5000
  // Optional callback () => { path, payload } invoked when a retry fires so retries always write the latest state.
  property var retryProvider: null

  property var pendingJob: null
  property var activeJob: null
  property bool procExited: false
  property bool stderrDone: false
  property int procCode: 0
  property int procStatus: 0
  property bool startedOnce: false

  signal writeSucceeded(string path)
  signal writeFailed(string path, int code, string errorText)

  readonly property string atomicWriteScript:
    "import os, sys, tempfile\n" +
    "p = sys.argv[1]\n" +
    "d = os.path.dirname(p)\n" +
    "os.makedirs(d, mode=0o700, exist_ok=True)\n" +
    "data = sys.stdin.buffer.read()\n" +
    "fd, tmp = tempfile.mkstemp(dir=d, prefix='.tmp-')\n" +
    "try:\n" +
    "    os.chmod(tmp, 0o600)\n" +
    "    with os.fdopen(fd, 'wb') as f:\n" +
    "        f.write(data)\n" +
    "        f.flush()\n" +
    "        os.fsync(f.fileno())\n" +
    "    os.replace(tmp, p)\n" +
    "    dfd = os.open(d, os.O_DIRECTORY)\n" +
    "    try:\n" +
    "        os.fsync(dfd)\n" +
    "    finally:\n" +
    "        os.close(dfd)\n" +
    "except BaseException:\n" +
    "    try:\n" +
    "        os.unlink(tmp)\n" +
    "    except OSError:\n" +
    "        pass\n" +
    "    raise\n"

  function submit(path, payload) {
    if (!path) return
    pendingJob = { path: String(path), payload: String(payload === undefined || payload === null ? "" : payload) }
    retryTimer.stop()
    Qt.callLater(writer.pump)
  }

  function pump() {
    if (activeJob || !pendingJob || proc.running) return
    activeJob = pendingJob
    pendingJob = null
    procExited = false
    stderrDone = false
    procCode = 0
    procStatus = 0
    startedOnce = false
    proc.command = ["python3", "-c", atomicWriteScript, activeJob.path]
    proc.stdinEnabled = true
    proc.running = true
  }

  function finishIfReady() {
    if (!activeJob || !procExited || !stderrDone) return
    var job = activeJob
    var ok = procCode === 0 && procStatus === 0
    var errText = String(stderrCollector.text || "").trim()
    activeJob = null
    procExited = false
    stderrDone = false
    if (ok) {
      lastError = ""
      retryCount = 0
      writeSucceeded(job.path)
      if (pendingJob) Qt.callLater(writer.pump)
      return
    }
    lastError = errText || ("Atomic write failed (" + procCode + ")")
    console.warn("WatchOut AtomicFileWriter:", job.path, lastError)
    writeFailed(job.path, procCode, lastError)
    if (pendingJob) {
      Qt.callLater(writer.pump)
    } else {
      retryCount = retryCount + 1
      var delay = Math.min(retryMaxMs, retryBaseMs * Math.pow(2, Math.min(retryCount - 1, 5)))
      retryTimer.failedJob = job
      retryTimer.interval = delay
      retryTimer.restart()
    }
  }

  Timer {
    id: retryTimer
    property var failedJob: null
    repeat: false
    onTriggered: {
      if (writer.pendingJob || writer.activeJob) return
      var fresh = writer.retryProvider ? writer.retryProvider() : null
      if (fresh && fresh.path) {
        writer.submit(fresh.path, fresh.payload)
      } else if (failedJob && failedJob.path) {
        writer.submit(failedJob.path, failedJob.payload)
      }
    }
  }

  Process {
    id: proc
    stderr: StdioCollector {
      id: stderrCollector
      waitForEnd: true
      onStreamFinished: {
        writer.stderrDone = true
        writer.finishIfReady()
      }
    }
    onStarted: {
      writer.startedOnce = true
      writer.procExited = false
      writer.stderrDone = false
      if (stdinEnabled && writer.activeJob) {
        write(writer.activeJob.payload)
        stdinEnabled = false
      }
    }
    onExited: function(code, status) {
      writer.procCode = code
      writer.procStatus = status
      writer.procExited = true
      writer.finishIfReady()
    }
    onRunningChanged: {
      if (!running && writer.activeJob && !writer.startedOnce && !writer.procExited) {
        writer.procCode = -1
        writer.procStatus = 1
        writer.procExited = true
        writer.stderrDone = true
        writer.finishIfReady()
      }
    }
  }
}
