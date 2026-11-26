import QtQuick 6.11
import Quickshell.Io

Process {
  id: worker
  property string input
  property var done
  property bool ended: false
  property bool drained: false
  property int code
  stdinEnabled: true
  onStarted: {
    write(input)
    input = ""
    stdinEnabled = false
  }
  stdout: StdioCollector {
    id: output
    waitForEnd: true
    onStreamFinished: { worker.drained = true; worker.finish() }
  }
  onExited: function(exitCode) {
    code = exitCode
    ended = true
    finish()
  }
  function finish() {
    if (!ended || !drained) return
    var result = {status:"failed",message:"Action helper unavailable."}
    try { result = JSON.parse(output.text) } catch (_) {}
    if (code !== 0) result.status = "failed"
    if (done) done(result)
    destroy()
  }
}
