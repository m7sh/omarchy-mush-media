import QtQuick
import QtQuick.Window
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SpectrumModel.js" as SpectrumModel

// Visual-only now-playing widget for the Omarchy bar.
//
// Four styles: "spectrum" (live 24-band Cava visualizer only), "title"
// (vinyl + scrolling track label + pulse), "compact" (play/pause mark
// only), and "pulse" (horizontal Shibumi Pulse 2 lightning arc). The widget
// hides completely from the bar while nothing is playing.
// It has no popup, panel or playback controls; clicks do nothing and wheel
// events are ignored.
BarWidget {
  id: root

  moduleName: "mush.media"

  // Own service, resolved once it is loaded by the shell. Retried briefly
  // because the service and the bar widget load side by side at startup.
  property var mediaService: null
  function resolveService() {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.serviceFor !== "function") return false
    var service = root.bar.shell.serviceFor(root.moduleName)
    if (!service) return false
    root.mediaService = service
    return true
  }
  onBarChanged: {
    root.mediaService = null
    root.resolveService()
  }
  Component.onCompleted: {
    root.resolveService()
    root.syncSpectrumLease()
    Qt.callLater(root.attachSpanOverlay)
  }
  Component.onDestruction: {
    root.detachSpanOverlay()
    root.releaseSpectrumLease()
  }

  Timer {
    id: resolveTimer
    interval: 250
    repeat: true
    running: root.mediaService === null
    onTriggered: if (root.resolveService()) stop()
  }

  // Writable so `omarchy agent look plugin --set style=...` can preview them.
  property string style: SpectrumModel.normalizeStyle(setting("style", "spectrum"))
  property bool spectrumEnabled: setting("spectrum", true) !== false
  property int titleWidth: SpectrumModel.normalizeTitleWidth(setting("titleWidth", 120))
  property int pulseWidth: SpectrumModel.normalizePulseWidth(setting("pulseWidth", 180))
  property bool spanBar: setting("spanBar", true) !== false
  readonly property bool pulseSpanActive: hasTrack && style === "pulse" && !vertical && spanBar
  readonly property bool isDarkBar: (root.bar && root.bar.background && root.bar.background.hslLightness !== undefined
    ? root.bar.background.hslLightness
    : Commons.Color.background.hslLightness) < root.ink.hslLightness
  property var barGapSegments: []
  property var hostWindow: root.Window.window
  property var hostContentItem: hostWindow ? hostWindow.contentItem : null

  readonly property bool hasTrack: !!mediaService && mediaService.hasTrack === true
  // Take no space in the bar at all until there is a track to show.
  visible: hasTrack
  readonly property bool playing: hasTrack && mediaService.playing === true
  readonly property string title: mediaService ? String(mediaService.trackTitle || "") : ""
  readonly property string artist: mediaService ? String(mediaService.trackArtist || "") : ""
  readonly property string trackLabel: mediaService ? String(mediaService.trackLabel || "") : ""

  readonly property color ink: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color accent: root.bar ? root.bar.urgent : Commons.Color.accent

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property string tooltipText: {
    if (!root.hasTrack) return strings.t("tooltip.nothing", "Nothing playing")
    var label = root.trackLabel || root.title || root.artist
    return root.playing ? label : label + " · " + strings.t("tooltip.paused", "Paused")
  }

  // ------------------------------------------------------------- spectrum

  readonly property var pendingLevels: mediaService && mediaService.levels
    ? mediaService.levels : SpectrumModel.flatLevels(root.hasTrack ? 0.04 : 0.02)
  property var barLevels: SpectrumModel.flatLevels(0.04)
  property var leasedSpectrumService: null
  readonly property bool spectrumRequested: visible && hasTrack && playing
    && (style === "spectrum" || style === "pulse") && spectrumEnabled && !vertical
    && mediaService !== null

  onPendingLevelsChanged: {
    if (!root.playing && !SpectrumModel.sameLevels(root.barLevels, root.pendingLevels))
      root.barLevels = root.pendingLevels
  }
  onMediaServiceChanged: {
    root.barLevels = SpectrumModel.flatLevels(root.hasTrack ? 0.04 : 0.02)
    root.syncSpectrumLease()
  }
  onSpectrumRequestedChanged: root.syncSpectrumLease()

  function syncSpectrumLease() {
    var next = root.spectrumRequested ? root.mediaService : null
    if (leasedSpectrumService === next) return
    if (leasedSpectrumService && typeof leasedSpectrumService.endSpectrum === "function")
      leasedSpectrumService.endSpectrum(root)
    leasedSpectrumService = next
    if (leasedSpectrumService && typeof leasedSpectrumService.beginSpectrum === "function")
      leasedSpectrumService.beginSpectrum(root)
  }

  function releaseSpectrumLease() {
    if (leasedSpectrumService && typeof leasedSpectrumService.endSpectrum === "function")
      leasedSpectrumService.endSpectrum(root)
    leasedSpectrumService = null
  }

  // ------------------------------------------------------------- motion

  readonly property bool pulseSettling: titlePulse.settling || verticalPulse.settling
  readonly property bool showsAnimatedMark: style === "spectrum" || style === "title" || vertical
  readonly property bool motionRunning: visible && hasTrack
    && ((playing && showsAnimatedMark) || pulseSettling)

  onPlayingChanged: {
    if (!root.playing) return
    titleVinyl.rotation = 0
  }

  function advanceMotion() {
    if (!root.motionRunning) return
    const delta = 40
    if (root.playing) {
      if (titleVinyl.visible) titleVinyl.rotation = (titleVinyl.rotation + delta * 360 / 3200) % 360
      if (titleRow.visible) titleClip.advance(delta)
    }
    if (titlePulse.visible) titlePulse.advance(delta)
    if (verticalPulse.visible) verticalPulse.advance(delta)
    if (root.hasTrack && !SpectrumModel.sameLevels(root.barLevels, root.pendingLevels))
      root.barLevels = root.pendingLevels
  }

  Timer {
    id: motionTimer
    interval: 40
    repeat: true
    running: root.motionRunning && !Style.reduceMotion
    onTriggered: root.advanceMotion()
  }

  // ------------------------------------------------------------- layout

  readonly property real padX: Style.space(5)
  readonly property real gap: Style.space(6)
  readonly property real spectrumWidth: Style.space(88)
  readonly property real titleVinylSize: Style.space(16)

  readonly property real surfaceWidth: {
    if (!root.hasTrack) return 0
    if (root.vertical) return root.barSize
    if (root.style === "compact") return Style.bar.iconSlot
    if (root.style === "pulse") return root.spanBar ? 0 : root.pulseWidth
    if (root.style === "title")
      return 2 * padX + titleVinylSize + gap + titleWidth + gap + Style.space(16)
    return 2 * padX + spectrumWidth
  }
  readonly property real surfaceHeight: root.vertical ? Style.space(34) : root.barSize

  implicitWidth: surface.width
  implicitHeight: surface.height

  Item {
    id: surface
    anchors.centerIn: parent
    width: implicitWidth
    height: implicitHeight
    implicitWidth: root.surfaceWidth
    implicitHeight: root.surfaceHeight

    // ---- spectrum style (horizontal): live Cava bars only ----
    MediaSpectrum {
      id: spectrumView
      visible: root.hasTrack && root.style === "spectrum" && !root.vertical
      anchors.centerIn: parent
      width: root.spectrumWidth
      height: Style.space(20)
      barWidth: 2
      levels: root.spectrumEnabled ? root.barLevels : SpectrumModel.flatLevels(0.04)
      tint: root.ink
      themeColors: root.spectrumEnabled && root.mediaService ? root.mediaService.themeColors : []
      opacity: root.playing ? 1 : 0.38
    }

    // ---- title style (horizontal) ----
    Row {
      id: titleRow
      visible: root.hasTrack && root.style === "title" && !root.vertical
      anchors.centerIn: parent
      spacing: root.gap

      BarVinyl {
        id: titleVinyl
        anchors.verticalCenter: parent.verticalCenter
        size: root.titleVinylSize
        tint: root.playing ? root.accent : Util.alpha(root.ink, 0.5)
      }

      Item {
        id: titleClip
        anchors.verticalCenter: parent.verticalCenter
        width: root.titleWidth
        height: Style.space(22)
        clip: true

        property real elapsed: 0
        property real scrollX: 0

        function reset() {
          elapsed = 0
          scrollX = 0
        }

        function advance(milliseconds) {
          if (marqueeText.implicitWidth <= width) { reset(); return }
          const distance = marqueeText.implicitWidth - width + 4
          const duration = Math.max(100, distance) * 20
          elapsed = (elapsed + milliseconds) % (2000 + duration + 900)
          scrollX = elapsed < 2000 ? 0
            : distance * Math.min(1, (elapsed - 2000) / duration)
        }

        Text {
          id: marqueeText
          anchors.verticalCenter: parent.verticalCenter
          x: -titleClip.scrollX
          textFormat: Text.PlainText
          text: root.trackLabel || root.title || root.artist
          color: Util.alpha(root.ink, root.playing ? 0.85 : 0.42)
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
          renderType: Text.NativeRendering
          onTextChanged: titleClip.reset()
          onImplicitWidthChanged: titleClip.reset()
          Behavior on color {
            ColorAnimation { duration: Style.duration(160) }
          }
        }
      }

      MediaPulse {
        id: titlePulse
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(16)
        height: Style.space(14)
        admitted: root.visible
        playing: root.playing
        tint: root.ink
      }
    }

    // ---- pulse style (horizontal, slot mode when spanBar=false) ----
    Pulse2Arc {
      id: pulse2View
      visible: root.hasTrack && root.style === "pulse" && !root.vertical && !root.spanBar
      anchors.fill: parent
      playing: root.playing
      spectrumActive: root.spectrumEnabled
      levels: root.spectrumEnabled && root.mediaService ? root.mediaService.levels : []
      ink: root.accent
      dark: root.isDarkBar
    }

    // ---- compact style (horizontal) ----
    OpticalGlyph {
      visible: root.hasTrack && root.style === "compact" && !root.vertical
      anchors.centerIn: parent
      width: Style.bar.iconSize
      height: Style.bar.iconSize
      text: root.playing ? "\u{F03E4}" : "\u{F040A}"
      fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
      fontSize: Style.font.body
      paintedSize: Style.bar.iconSize
      color: root.playing ? root.ink : Util.alpha(root.ink, 0.55)
    }

    // ---- vertical bar: glyph + pulse ----
    Column {
      visible: root.hasTrack && root.vertical
      anchors.centerIn: parent
      spacing: Style.space(2)

      OpticalGlyph {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Style.bar.iconSize
        height: Style.bar.iconSize
        text: root.playing ? "\u{F03E4}" : "\u{F040A}"
        fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
        fontSize: Style.font.body
        paintedSize: Style.bar.iconSize
        color: root.playing ? root.ink : Util.alpha(root.ink, 0.55)
      }

      MediaPulse {
        id: verticalPulse
        anchors.horizontalCenter: parent.horizontalCenter
        width: Style.space(14)
        height: Style.space(12)
        admitted: root.visible
        playing: root.playing
        tint: root.ink
      }
    }

    // Hover target for the tooltip only; clicks do nothing.
    WidgetButton {
      id: button
      anchors.fill: parent
      bar: root.bar
      text: " "
      keepSpace: true
      labelVisible: false
      pressable: false
      horizontalMargin: 0
      verticalPadding: 0
      fixedWidth: surface.width
      fixedHeight: surface.height
      tooltipText: root.tooltipText
    }
  }

  // ------------------------------------------------------------- full-bar gap overlay

  function sameSegments(a, b) {
    if (!a || !b || a.length !== b.length) return false
    for (var i = 0; i < a.length; i++) {
      if (Math.abs(a[i].x - b[i].x) > 0.5 || Math.abs(a[i].width - b[i].width) > 0.5) return false
    }
    return true
  }

  function findBarRow(host) {
    // Walk up from `root` to find the horizontal section container
    // (the child of the full-width bar Loader whose children are LeftModules, Center, RightModules, etc.).
    var cur = root
    for (var up = 0; up < 16 && cur && cur !== host; up++) {
      var p = cur.parent
      if (p && p !== host && p.width >= host.width - 2 && p.children && p.children.length >= 2 && p.children.length <= 16) {
        // Verify this container actually spans the bar and isn't a single slot
        if (cur.width < host.width * 0.6 || p.toString().indexOf("QQuickLoader") === -1) {
          // Keep walking until parent is the full-width Loader, or return p if p has multiple section-like children.
          if (p.parent && p.parent.toString && p.parent.toString().indexOf("QQuickLoader") >= 0) {
            return p
          }
        }
      }
      cur = p
    }
    // Fallback: look for the first full-width multi-child container under host.children[0].
    if (host.children && host.children.length > 0) {
      var queue = [host.children[0]]
      for (var qi = 0; qi < queue.length && qi < 30; qi++) {
        var node = queue[qi]
        if (!node || !node.children) continue
        if (node.width >= host.width - 2 && node.children.length >= 3 && node.children.length <= 12) {
          // Check it's not the background/loader wrapper by verifying children include a Modules/Row item.
          for (var nc = 0; nc < node.children.length; nc++) {
            var cname = node.children[nc] ? node.children[nc].toString() : ""
            if (cname.indexOf("Modules") >= 0 || cname.indexOf("Section") >= 0) return node
          }
        }
        for (var j = 0; j < node.children.length; j++) queue.push(node.children[j])
      }
    }
    return null
  }

  function isAncestorOfRoot(item) {
    var cur = root
    for (var i = 0; i < 16 && cur; i++) {
      if (cur === item) return true
      cur = cur.parent
    }
    return false
  }

  function collectSlotBoxes(node, host, depth, out) {
    if (!node || depth > 5 || !node.visible) return
    if (node === root || node === spanOverlay) return
    var name = node.toString ? node.toString() : ""
    // Measure each ModuleSlot directly (skipping our own slot).
    if (name.indexOf("ModuleSlot") >= 0) {
      if (isAncestorOfRoot(node)) return
      if (node.width > 1 && node.height > 1) {
        var p0 = node.mapToItem(host, 0, 0)
        var p1 = node.mapToItem(host, node.width, 0)
        var x1 = Math.min(p0.x, p1.x)
        var x2 = Math.max(p0.x, p1.x)
        if (isFinite(x1) && isFinite(x2) && x2 - x1 > 1 && x2 > 0 && x1 < host.width) {
          out.push({ x1: x1, x2: x2 })
        }
      }
      return
    }
    if (!node.children) return
    for (var i = 0; i < node.children.length; i++) {
      collectSlotBoxes(node.children[i], host, depth + 1, out)
    }
  }

  function updateBarGaps() {
    var host = root.hostContentItem
    var win = root.hostWindow
    if (!root.pulseSpanActive || !host || !win) {
      if (root.barGapSegments.length > 0) root.barGapSegments = []
      return
    }
    var barRow = findBarRow(host)
    if (!barRow) {
      if (root.barGapSegments.length > 0) root.barGapSegments = []
      return
    }

    var boxes = []
    try {
      collectSlotBoxes(barRow, host, 0, boxes)
    } catch (_err) {}

    if (boxes.length < 2) {
      if (root.barGapSegments.length > 0) root.barGapSegments = []
      return
    }

    // Sort by left edge and merge nearby widgets (< 28 px apart) into islands
    // (left group, center/workspaces, right group).
    boxes.sort(function(a, b) { return a.x1 - b.x1 })
    var islands = [{ x1: boxes[0].x1, x2: boxes[0].x2 }]
    for (var i = 1; i < boxes.length; i++) {
      var prev = islands[islands.length - 1]
      var cur = boxes[i]
      if (cur.x1 <= prev.x2 + 28) {
        if (cur.x2 > prev.x2) prev.x2 = cur.x2
      } else {
        islands.push({ x1: cur.x1, x2: cur.x2 })
      }
    }

    var pad = 2
    var segs = []
    for (var g = 0; g + 1 < islands.length; g++) {
      var gx1 = Math.max(0, islands[g].x2 + pad)
      var gx2 = Math.min(host.width, islands[g + 1].x1 - pad)
      if (gx2 - gx1 >= 12) segs.push({ x: gx1, width: gx2 - gx1 })
    }

    if (!sameSegments(root.barGapSegments, segs)) root.barGapSegments = segs
  }

  function attachSpanOverlay() {
    var host = root.hostContentItem
    if (!spanOverlay) return
    if (root.pulseSpanActive && host) {
      if (spanOverlay.parent !== host) spanOverlay.parent = host
      spanOverlay.x = 0
      spanOverlay.y = 0
      spanOverlay.width = Qt.binding(function() { return host.width })
      spanOverlay.height = Qt.binding(function() { return host.height })
      spanOverlay.z = 1
      root.updateBarGaps()
    } else {
      root.detachSpanOverlay()
    }
  }

  function detachSpanOverlay() {
    if (!spanOverlay) return
    if (spanOverlay.parent !== root) {
      spanOverlay.parent = root
      spanOverlay.width = 0
      spanOverlay.height = 0
    }
  }

  onHostContentItemChanged: Qt.callLater(root.attachSpanOverlay)
  onPulseSpanActiveChanged: Qt.callLater(root.attachSpanOverlay)

  Timer {
    id: gapTimer
    interval: 500
    repeat: true
    running: root.pulseSpanActive
    triggeredOnStart: true
    onTriggered: root.updateBarGaps()
  }

  Pulse2Arc {
    id: spanOverlay
    visible: root.pulseSpanActive && root.barGapSegments.length > 0 && parent !== root
    segments: root.barGapSegments
    playing: root.playing
    spectrumActive: root.spectrumEnabled
    levels: root.spectrumEnabled && root.mediaService ? root.mediaService.levels : []
    ink: root.accent
    dark: root.isDarkBar
  }

  // A small spinning vinyl mark drawn with Canvas, shared by the bar styles.
  component BarVinyl: Item {
    id: vinyl
    property real size: Style.space(18)
    property color tint: "white"

    width: size
    height: size
    transformOrigin: Item.Center

    Canvas {
      anchors.fill: parent
      antialiasing: true
      property color canvasTint: vinyl.tint
      onCanvasTintChanged: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        const ctx = getContext("2d")
        const s = Math.min(width, height)
        const cx = width / 2
        const cy = height / 2
        ctx.clearRect(0, 0, width, height)
        ctx.strokeStyle = canvasTint
        ctx.fillStyle = canvasTint
        ctx.lineWidth = Math.max(1, s * 0.08)
        ctx.beginPath()
        ctx.arc(cx, cy, s * 0.4, 0, Math.PI * 2)
        ctx.stroke()
        ctx.globalAlpha = 0.55
        ctx.lineWidth = Math.max(1, s * 0.055)
        ctx.beginPath()
        ctx.arc(cx, cy, s * 0.25, -0.35, 2.35)
        ctx.stroke()
        ctx.beginPath()
        ctx.arc(cx, cy, s * 0.25, 2.8, 5.5)
        ctx.stroke()
        ctx.globalAlpha = 1
        ctx.beginPath()
        ctx.arc(cx, cy, Math.max(1.2, s * 0.09), 0, Math.PI * 2)
        ctx.fill()
      }
      Component.onCompleted: requestPaint()
    }
  }
}
