import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SpectrumModel.js" as SpectrumModel

// Visual-only now-playing widget for the Omarchy bar.
//
// Three styles: "spectrum" (live 24-band Cava visualizer only), "title"
// (vinyl + scrolling track label + pulse), and "compact" (play/pause mark
// only). The widget hides completely from the bar while nothing is playing.
// Nothing here controls playback: clicking the widget opens the now-playing
// panel, and wheel events are ignored.
Panel {
  id: root

  moduleName: "mush.media"
  ipcTarget: "mush.media"

  readonly property bool vertical: bar ? bar.vertical === true : false
  readonly property int barSize: bar && bar.barSize > 0 ? bar.barSize : Style.bar.sizeHorizontal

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
  }
  Component.onDestruction: root.releaseSpectrumLease()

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

  // A free-standing bar dot for the open-panel indicator (Panel.qml / Bar.qml).
  readonly property real openPanelIndicatorWidth: surface.width
  readonly property real openPanelIndicatorHeight: Math.max(Style.space(10), Math.round(Style.bar.iconSlot * 0.55))

  // ------------------------------------------------------------- spectrum

  readonly property var pendingLevels: mediaService && mediaService.levels
    ? mediaService.levels : SpectrumModel.flatLevels(root.hasTrack ? 0.04 : 0.02)
  property var barLevels: SpectrumModel.flatLevels(0.04)
  property var leasedSpectrumService: null
  readonly property bool spectrumRequested: visible && hasTrack && playing
    && style === "spectrum" && spectrumEnabled && !opened && !vertical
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
  readonly property bool motionRunning: visible && !opened && hasTrack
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
        admitted: root.visible && !root.opened
        playing: root.playing
        tint: root.ink
      }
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
        admitted: root.visible && !root.opened
        playing: root.playing
        tint: root.ink
      }
    }

    // Transparent hit target: tooltip, click registration and panel toggle.
    WidgetButton {
      id: button
      anchors.fill: parent
      bar: root.bar
      text: " "
      keepSpace: true
      labelVisible: false
      horizontalMargin: 0
      verticalPadding: 0
      fixedWidth: surface.width
      fixedHeight: surface.height
      tooltipText: root.tooltipText
      onPressed: function(mouseButton) {
        root.toggle()
      }
    }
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

  MediaPanel {
    id: mediaPanel
    anchorItem: root
    bar: root.bar
    hostWidget: root
    media: root.mediaService
    spectrumEnabled: root.spectrumEnabled
  }
}
