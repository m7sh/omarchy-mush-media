import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SpectrumModel.js" as SpectrumModel

// The now-playing detail panel. Purely a read-out: artwork on a spinning
// vinyl, title/artist/album/player, the shared Cava spectrum and a progress
// bar with times. There are no transport, shuffle, repeat or seek controls.
// Escape or the close button dismisses; Tab switches panels as usual.
KeyboardPanel {
  id: root

  property var hostWidget: null
  property var media: null
  property bool spectrumEnabled: true

  owner: hostWidget
  open: hostWidget ? hostWidget.opened === true : false
  focusTarget: root.loadedContent
  contentWidth: fittedContentWidth(Style.space(324))
  contentHeight: fittedContentHeight(root.loadedContentHeight)

  readonly property var player: media ? media.activePlayer : null
  readonly property bool active: !!media && media.hasTrack === true
  readonly property bool playing: active && media.playing === true
  readonly property string trackTitle: media ? String(media.trackTitle || "") : ""
  readonly property string trackArtist: media ? String(media.trackArtist || "") : ""
  readonly property string trackAlbum: media ? String(media.trackAlbum || "") : ""
  readonly property string playerName: media ? String(media.playerName || "") : ""
  readonly property string artUrl: media ? String(media.trackArtUrl || "") : ""

  readonly property color contentForeground: bar ? bar.foreground : Commons.Color.popups.text
  readonly property color contentAccent: bar ? bar.urgent : Commons.Color.accent
  readonly property string contentFontFamily: bar ? bar.fontFamily : Style.font.family

  property QtObject strings: Commons.Translations {
    directory: Qt.resolvedUrl("i18n")
  }

  // ------------------------------------------------------------- spectrum

  readonly property var pendingLevels: media && media.levels
    ? media.levels : SpectrumModel.flatLevels(active ? 0.04 : 0.02)
  property var levels: SpectrumModel.flatLevels(0.04)
  readonly property var spectrumThemeColors: media && media.themeColors ? media.themeColors : []
  property var leasedSpectrumService: null
  readonly property bool spectrumRequested: open && visible && active && spectrumEnabled
    && !!media && typeof media.beginSpectrum === "function"

  onSpectrumRequestedChanged: syncSpectrumLease()
  onMediaChanged: syncSpectrumLease()

  function syncSpectrumLease() {
    var next = root.spectrumRequested ? root.media : null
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

  Component.onCompleted: {
    root.resetPosition()
    root.syncSpectrumLease()
  }
  Component.onDestruction: releaseSpectrumLease()

  // ------------------------------------------------------------- progress

  readonly property real currentLength: player && player.lengthSupported === true
    ? Math.max(0, Number(player.length) || 0) : 0
  readonly property bool progressShown: open && active && !!player
    && player.positionSupported === true && player.lengthSupported === true
    && isFinite(currentLength) && currentLength > 0
  property real currentPosition: 0
  property real lastPositionRead: 0

  function syncPosition() {
    var target = player
    if (!progressShown || !target) return
    var reported = Number(target.position)
    currentPosition = Math.max(0, Math.min(currentLength, isFinite(reported) ? reported : 0))
    lastPositionRead = Date.now()
  }

  function resetPosition() {
    if (!open) return
    if (progressShown) syncPosition()
    else currentPosition = 0
  }

  onPlayerChanged: resetPosition()
  onPlayingChanged: resetPosition()
  onOpenChanged: {
    if (open) resetPosition()
    syncSpectrumLease()
  }
  onPendingLevelsChanged: {
    if (open && visible && !playing && !SpectrumModel.sameLevels(levels, pendingLevels))
      levels = pendingLevels
  }
  onActiveChanged: {
    if (!active && !SpectrumModel.sameLevels(levels, SpectrumModel.flatLevels(0.02)))
      levels = SpectrumModel.flatLevels(0.02)
  }

  property Connections mediaConnections: Connections {
    target: root.media
    ignoreUnknownSignals: true
    function onTrackTitleChanged() { root.resetPosition() }
    function onTrackArtistChanged() { root.resetPosition() }
    function onActivePlayerChanged() { root.resetPosition() }
  }

  // ------------------------------------------------------------- motion

  readonly property bool motionRunning: open && visible && active && playing

  function advanceMotion() {
    if (!motionRunning) return
    if (!SpectrumModel.sameLevels(levels, pendingLevels)) levels = pendingLevels
    if (progressShown && Date.now() - lastPositionRead >= 1000) syncPosition()
  }

  property Timer motionTimer: Timer {
    interval: 40
    repeat: true
    running: root.motionRunning
    onTriggered: root.advanceMotion()
  }

  // ------------------------------------------------------------- content

  content: PanelKeyCatcher {
    id: keyCatcher
    anchors.fill: parent
    implicitHeight: panelColumn.implicitHeight

    onCloseRequested: root.close()
    onTabRequested: function(direction) {
      if (root.hostWidget && typeof root.hostWidget.switchPanel === "function")
        root.hostWidget.switchPanel(direction)
    }

    Column {
      id: panelColumn
      width: parent.width
      spacing: Style.space(9)

      Item {
        width: parent.width
        height: Style.space(24)

        Text {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("panel.nowPlaying", "NOW PLAYING")
          color: root.contentForeground
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
          font.letterSpacing: 1
        }

        PanelActionButton {
          anchors.right: parent.right
          anchors.rightMargin: -Style.space(4)
          anchors.verticalCenter: parent.verticalCenter
          iconText: "✕"
          fontSize: Style.font.bodySmall
          tooltipText: strings.t("panel.close", "Close")
          foreground: root.contentForeground
          fontFamily: root.contentFontFamily
          onClicked: root.close()
        }
      }

      PanelSeparator {
        foreground: root.contentForeground
      }

      Row {
        width: parent.width
        spacing: Style.space(10)
        visible: root.active

        PanelVinyl {
          id: vinylArtwork
          width: Style.space(84)
          height: width
          tint: root.contentAccent
          artSource: root.open ? root.artUrl : ""
          spinning: root.open && root.playing
        }

        Item {
          width: parent.width - vinylArtwork.width - parent.spacing
          height: Math.max(vinylArtwork.height, metaColumn.implicitHeight)

          Column {
            id: metaColumn
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            spacing: Style.space(3)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.trackTitle || strings.t("panel.unknownTitle", "Unknown title")
              color: root.contentForeground
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.body
              font.weight: Font.Medium
              elide: Text.ElideRight
              maximumLineCount: 1
              renderType: Text.NativeRendering
            }

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: root.trackArtist
              color: Util.alpha(root.contentForeground, 0.68)
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              maximumLineCount: 1
              renderType: Text.NativeRendering
            }

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: root.trackAlbum
              color: Util.alpha(root.contentForeground, 0.45)
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              maximumLineCount: 1
              renderType: Text.NativeRendering
            }

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: root.playerName
              color: Util.alpha(root.contentForeground, 0.4)
              font.family: root.contentFontFamily
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
              maximumLineCount: 1
              renderType: Text.NativeRendering
            }
          }
        }
      }

      MediaSpectrum {
        width: parent.width
        height: Style.space(42)
        visible: root.active
        levels: root.levels
        tint: root.contentAccent
        themeColors: root.spectrumThemeColors
        opacity: root.playing ? 1 : 0.4
      }

      Item {
        width: parent.width
        height: Style.space(20)
        visible: root.progressShown

        Rectangle {
          id: progressTrack
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          height: Math.max(3, Style.space(4))
          radius: height / 2
          color: Util.alpha(root.contentForeground, 0.12)

          Rectangle {
            height: parent.height
            width: parent.width * Math.min(1,
              root.currentPosition / Math.max(1, root.currentLength))
            radius: height / 2
            color: root.contentAccent
          }
        }

        Text {
          anchors.left: parent.left
          anchors.bottom: parent.bottom
          textFormat: Text.PlainText
          text: SpectrumModel.formatTime(root.currentPosition)
          color: Util.alpha(root.contentForeground, 0.58)
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          renderType: Text.NativeRendering
        }

        Text {
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          textFormat: Text.PlainText
          text: SpectrumModel.formatTime(root.currentLength)
          color: Util.alpha(root.contentForeground, 0.58)
          font.family: root.contentFontFamily
          font.pixelSize: Style.font.caption
          renderType: Text.NativeRendering
        }
      }

      Item {
        width: parent.width
        height: Style.space(46)
        visible: !root.active

        Column {
          anchors.centerIn: parent
          spacing: 1

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: strings.t("panel.nothingTitle", "Nothing playing")
            color: root.contentForeground
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.body
            font.weight: Font.Medium
            renderType: Text.NativeRendering
          }

          Text {
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: strings.t("panel.nothingSubtitle", "No active media player")
            color: Util.alpha(root.contentForeground, 0.45)
            font.family: root.contentFontFamily
            font.pixelSize: Style.font.caption
            renderType: Text.NativeRendering
          }
        }
      }
    }
  }

  // Vinyl record drawn with Canvas around the album art; spins only while
  // playing and the panel is open.
  component PanelVinyl: Item {
    id: vinyl
    required property color tint
    required property string artSource
    required property bool spinning
    property int revolutionMs: 7000
    readonly property bool rotating: visible && spinning && !Style.reduceMotion

    onSpinningChanged: if (spinning) rotation = 0
    onVisibleChanged: if (!visible) rotation = 0

    Timer {
      interval: 40
      repeat: true
      running: vinyl.rotating
      onTriggered: vinyl.rotation = (vinyl.rotation + interval * 360 / vinyl.revolutionMs) % 360
    }

    Canvas {
      anchors.fill: parent
      antialiasing: true
      property color canvasTint: vinyl.tint
      onCanvasTintChanged: requestPaint()
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      Component.onCompleted: requestPaint()
      onPaint: {
        const ctx = getContext("2d")
        const s = Math.min(width, height)
        const cx = width / 2
        const cy = height / 2
        const radius = s * 0.44
        ctx.clearRect(0, 0, width, height)
        ctx.save()
        ctx.translate(cx, cy)
        ctx.strokeStyle = canvasTint
        ctx.lineWidth = Math.max(1, radius * 0.045)
        ctx.beginPath()
        ctx.arc(0, 0, radius, 0, Math.PI * 2)
        ctx.stroke()
        ctx.globalAlpha = 0.55
        ctx.lineWidth = Math.max(1, radius * 0.035)
        for (let i = 0; i < 2; i++) {
          ctx.beginPath()
          ctx.arc(0, 0, radius * 0.68, i * Math.PI - 0.35, i * Math.PI + 2.35)
          ctx.stroke()
        }
        ctx.restore()
      }
    }

    Rectangle {
      id: disc
      anchors.centerIn: parent
      width: parent.width * 0.46
      height: width
      radius: width / 2
      color: Util.alpha(vinyl.tint, 0.16)

      SizedImage {
        id: art
        anchors.centerIn: parent
        width: parent.width * 0.72
        height: width
        crop: true
        cache: false
        url: vinyl.artSource
        visible: String(url) !== "" && status === Image.Ready
      }

      Text {
        anchors.centerIn: parent
        visible: !art.visible
        textFormat: Text.PlainText
        text: "\u{F075A}"
        color: vinyl.tint
        font.family: root.contentFontFamily
        font.pixelSize: Style.font.iconLarge
        renderType: Text.NativeRendering
      }

      Rectangle {
        anchors.centerIn: parent
        width: Math.max(2, Style.space(3))
        height: width
        radius: width / 2
        color: Commons.Color.popups.background
      }
    }
  }
}
