import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs.Commons as Commons
import "SpectrumModel.js" as SpectrumModel

// One process-wide service for the Media plugin. It owns two things:
//   - the now-playing state read straight from MPRIS (display only, no
//     transport actions), and
//   - one shared, lazy Cava process for every bar output and panel that asks
//     for a spectrum through the begin/endSpectrum lease API.
Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null
  property var manifest: null

  // ------------------------------------------------------------- now playing

  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var activePlayer: choosePlayer(players)
  readonly property bool hasTrack: activePlayer !== null
    && !!(activePlayer.trackTitle || activePlayer.trackArtist)
  readonly property bool playing: activePlayer !== null && activePlayer.isPlaying === true
  readonly property string trackTitle: activePlayer ? String(activePlayer.trackTitle || "") : ""
  readonly property string trackArtist: activePlayer ? String(activePlayer.trackArtist || "") : ""
  readonly property string trackAlbum: activePlayer ? String(activePlayer.trackAlbum || "") : ""
  readonly property string trackArtUrl: activePlayer ? String(activePlayer.trackArtUrl || "") : ""
  readonly property string playerName: activePlayer ? playerLabel(activePlayer) : ""
  readonly property string trackLabel: trackTitle && trackArtist
    ? trackTitle + "  ·  " + trackArtist : trackTitle || trackArtist

  function isProxyPlayer(player) {
    var dbus = String(player && player.dbusName || "").toLowerCase()
    var desktop = String(player && player.desktopEntry || "").toLowerCase()
    return dbus.indexOf("playerctld") !== -1 || desktop === "playerctld"
  }

  function playerLabel(player) {
    if (!player) return ""
    if (player.identity) return String(player.identity)
    if (player.desktopEntry) return String(player.desktopEntry)
    var dbus = String(player.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\./, "")
    return dbus.replace(/\.instance[0-9]+$/, "")
  }

  // Pick the player worth showing: one with a track title or artist. A
  // playing real player beats a playing playerctld proxy, and playing beats
  // paused; ties resolve by bus name so the choice does not flicker.
  function choosePlayer(list) {
    var items = list && typeof list.length === "number" ? list : []
    var best = null
    var bestScore = -1
    var bestKey = ""
    for (var i = 0; i < items.length; i++) {
      var p = items[i]
      if (!p) continue
      if (!(p.trackTitle || p.trackArtist)) continue
      var score = (p.isPlaying === true ? 4 : 0) + (isProxyPlayer(p) ? 0 : 2)
      var key = String(p.dbusName || p.desktopEntry || p.identity || i)
      if (score > bestScore || (score === bestScore && key < bestKey)) {
        best = p
        bestScore = score
        bestKey = key
      }
    }
    return best
  }

  // ------------------------------------------------------------- cava state

  readonly property int bandCount: SpectrumModel.BandCount
  property bool workersEnabled: true
  property int maximumRetries: 3
  property var spectrumClients: []
  property var levels: SpectrumModel.flatLevels(0.04)
  property var themeColors: []
  property string state: "inactive"
  property bool availabilityKnown: false
  property bool cavaAvailable: false
  property bool intentionalStop: false
  property bool probeCancelled: false
  property int failureCount: 0
  property int workerStartCount: 0
  property int lastExitCode: 0
  property string lastError: ""

  readonly property int clientCount: spectrumClients.length
  readonly property bool spectrumWanted: workersEnabled && clientCount > 0 && playing
  readonly property bool workerRunning: cavaProcess.running
  readonly property bool probeRunning: cavaProbe.running
  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string themeDir: home + "/.local/state/omarchy/current/theme"
  readonly property string cavaThemePath: themeDir + "/cava_theme"
  readonly property string colorsPath: themeDir + "/colors.toml"

  property string cavaThemeText: ""
  property string colorsText: ""

  function applyTheme() {
    themeColors = SpectrumModel.themePalette(cavaThemeText, colorsText)
  }

  function reloadTheme() {
    cavaThemeFile.reload()
    colorsFile.reload()
  }

  function resetLevels() {
    var next = SpectrumModel.flatLevels(hasTrack ? 0.04 : 0.02)
    if (!SpectrumModel.sameLevels(levels, next)) levels = next
  }

  function beginSpectrum(owner) {
    if (!owner || spectrumClients.indexOf(owner) >= 0) return false
    var next = spectrumClients.slice()
    next.push(owner)
    spectrumClients = next
    return true
  }

  function endSpectrum(owner) {
    if (!owner || spectrumClients.indexOf(owner) < 0) return false
    spectrumClients = spectrumClients.filter(function(candidate) {
      return candidate !== owner
    })
    return true
  }

  function spectrumConfig() {
    return SpectrumModel.cavaConfig(bandCount)
  }

  function diagnosticStatus() {
    return {
      active: hasTrack,
      available: cavaAvailable,
      availabilityKnown: availabilityKnown,
      bandCount: bandCount,
      clientCount: clientCount,
      failureCount: failureCount,
      lastError: lastError,
      lastExitCode: lastExitCode,
      playing: playing,
      probeRunning: probeRunning,
      startCount: workerStartCount,
      state: state,
      workerRunning: workerRunning
    }
  }

  function applySpectrumLine(raw) {
    if (!spectrumWanted || !cavaProcess.running) return
    var parsed = SpectrumModel.parseLine(raw, bandCount)
    if (!parsed) return
    if (!SpectrumModel.sameLevels(levels, parsed)) levels = parsed
  }

  function startCava() {
    if (!spectrumWanted || intentionalStop || cavaProcess.running
        || failureCount >= maximumRetries) return
    state = "starting"
    cavaProcess.stdinEnabled = true
    cavaProcess.running = true
  }

  function stopWorkers() {
    retryTimer.stop()
    failureCount = 0
    if (cavaProbe.running) {
      probeCancelled = true
      cavaProbe.running = false
    }
    if (cavaProcess.running) {
      intentionalStop = true
      cavaProcess.running = false
    }
    state = "inactive"
    resetLevels()
  }

  function scheduleRetry() {
    if (!spectrumWanted || failureCount >= maximumRetries) {
      state = "failed"
      return
    }
    retryTimer.interval = Math.min(8000,
      500 * Math.pow(2, Math.max(0, failureCount - 1)))
    state = "failed"
    retryTimer.restart()
  }

  function syncSpectrum() {
    if (!spectrumWanted) {
      stopWorkers()
      return
    }
    if (intentionalStop || cavaProcess.running || cavaProbe.running
        || retryTimer.running) return
    if (!availabilityKnown) {
      state = "probing"
      probeCancelled = false
      cavaProbe.running = true
      return
    }
    if (!cavaAvailable) {
      state = "unavailable"
      resetLevels()
      return
    }
    startCava()
  }

  onSpectrumWantedChanged: syncSpectrum()
  onPlayingChanged: if (!playing && !SpectrumModel.sameLevels(levels, SpectrumModel.flatLevels(0.04))) resetLevels()
  onClientCountChanged: {
    if (clientCount === 0) {
      availabilityKnown = false
      cavaAvailable = false
      failureCount = 0
    }
  }
  Component.onCompleted: {
    resetLevels()
    applyTheme()
  }
  Component.onDestruction: stopWorkers()

  FileView {
    id: cavaThemeFile
    path: root.cavaThemePath
    watchChanges: true
    printErrors: false
    onLoaded: {
      root.cavaThemeText = text()
      root.applyTheme()
    }
    onLoadFailed: {
      root.cavaThemeText = ""
      root.applyTheme()
    }
    onFileChanged: reload()
  }

  FileView {
    id: colorsFile
    path: root.colorsPath
    watchChanges: true
    printErrors: false
    onLoaded: {
      root.colorsText = text()
      root.applyTheme()
    }
    onLoadFailed: {
      root.colorsText = ""
      root.applyTheme()
    }
    onFileChanged: reload()
  }

  // A theme switch rewrites these files; read them again alongside Color.
  Connections {
    target: Commons.Color
    function onAccentChanged() { root.reloadTheme() }
    function onBackgroundChanged() { root.reloadTheme() }
    function onForegroundChanged() { root.reloadTheme() }
  }

  Timer {
    id: retryTimer
    repeat: false
    onTriggered: root.syncSpectrum()
  }

  Process {
    id: cavaProbe
    command: ["sh", "-c", "command -v cava >/dev/null 2>&1"]
    onExited: function(exitCode) {
      if (root.probeCancelled) {
        root.probeCancelled = false
        root.availabilityKnown = false
        if (root.spectrumWanted)
          Qt.callLater(function() { root.syncSpectrum() })
        return
      }
      root.availabilityKnown = true
      root.cavaAvailable = exitCode === 0
      if (!root.spectrumWanted) {
        root.state = "inactive"
        return
      }
      if (!root.cavaAvailable) {
        root.state = "unavailable"
        root.resetLevels()
        return
      }
      root.startCava()
    }
  }

  Process {
    id: cavaProcess
    command: ["cava", "-p", "/dev/stdin"]
    stdinEnabled: true
    onStarted: {
      root.workerStartCount++
      root.lastError = ""
      root.state = "running"
      write(root.spectrumConfig())
      stdinEnabled = false
    }
    stdout: SplitParser {
      splitMarker: "\n"
      onRead: function(line) { root.applySpectrumLine(line) }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.lastError = String(text || "").trim().slice(0, 512)
      }
    }
    onExited: function(exitCode) {
      root.lastExitCode = Number(exitCode)
      var stoppedByOwner = root.intentionalStop
      root.intentionalStop = false
      root.resetLevels()
      if (stoppedByOwner) {
        root.state = "inactive"
        if (root.spectrumWanted)
          Qt.callLater(function() { root.syncSpectrum() })
        return
      }
      if (!root.spectrumWanted) {
        root.state = "inactive"
        return
      }
      root.failureCount++
      root.scheduleRetry()
    }
  }

  IpcHandler {
    target: "mush.media-spectrum"

    function status(): string {
      return JSON.stringify(root.diagnosticStatus())
    }

    function theme(): string {
      return JSON.stringify(root.themeColors)
    }
  }
}
