import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import "SpectrumModel.js" as SpectrumModel

// GPU-native audio-reactive horizontal lightning wave modeled after
// Shibumi-Shell's Pulse 2 aesthetic: sleek electric filament during quiet
// passages, erupting into sharp crackling bolts, secondary forks, and
// white-hot flashes on bass transients.
//
// Uses QtQuick.Shapes (PathPolyline) + a static MultiEffect horizontal edge
// mask instead of software Canvas 2D stroking, dropping CPU drastically while
// keeping silky smooth feathered fades around bar widgets.
Item {
  id: root

  required property bool playing
  property var levels: []
  property var segments: []
  property color ink: Commons.Color.accent
  property bool dark: true
  property real radius: Math.min(height / 2, 10)
  property bool spectrumActive: true

  readonly property bool animated: visible && playing && !Style.reduceMotion
  readonly property int bandCount: 24
  readonly property int tickMs: 40

  property real smoothOverall: 0
  property real smoothBass: 0
  property real prevBass: 0
  property real strike: 0
  property real strikeCooldown: 0
  property real phase: 0
  property real seed: 1.7
  property int paintTick: 0

  // Plain JS array mutated in place to avoid QML property notification churn.
  property var _smoothed: SpectrumModel.flatLevels(0.04, bandCount)

  // Normalized effective segments used by the Repeater.
  readonly property var activeSegments: {
    const totalW = width
    if (totalW < 10) return []
    const provided = segments
    if (provided && typeof provided.length === "number" && provided.length > 0) {
      const out = []
      for (let i = 0; i < provided.length; i++) {
        const seg = provided[i]
        if (!seg) continue
        const sx = Math.max(0, Number(seg.x) || 0)
        const sw = Math.min(totalW - sx, Number(seg.width) || 0)
        if (sw >= 12) out.push({ x: sx, width: sw })
      }
      return out
    }
    return [{ x: 0, width: totalW }]
  }

  function mixColor(a, b, t) {
    return Qt.rgba(
      a.r + (b.r - a.r) * t,
      a.g + (b.g - a.g) * t,
      a.b + (b.b - a.b) * t,
      1
    )
  }

  readonly property color hot: mixColor(
    ink,
    dark ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1),
    dark ? 0.85 : 0.25
  )

  // Dynamic visual scalars bound directly by ShapePaths.
  readonly property real energyNow: playing ? Math.max(0.06, Math.min(1, smoothOverall)) : 0.06
  readonly property real strikeNow: playing ? Math.min(1, strike) : 0
  readonly property real dynamicNow: Math.pow(energyNow, 1.15)
  readonly property real intensityNow: Math.min(1, dynamicNow * 1.1 + strikeNow * 0.85)
  readonly property real forkAlphaNow: Math.min(1, Math.max(0, (energyNow - 0.22) * 1.35) + strikeNow * 0.95)

  function hash(n) {
    const v = Math.sin(n * 127.1) * 43758.5453
    return v - Math.floor(v)
  }

  function knots(x) {
    const i = Math.floor(x)
    const f = x - i
    return hash(i) + (hash(i + 1) - hash(i)) * f
  }

  function sampleBand(u) {
    // Mirror across bar center so bass drives the middle and highs crackle outward.
    const arr = _smoothed
    if (!arr || arr.length === 0) return 0.06
    const dist = Math.abs(u - 0.5) * 2
    const idx = Math.min(arr.length - 1, dist * (arr.length - 1))
    const lo = Math.floor(idx)
    const hi = Math.min(arr.length - 1, lo + 1)
    return arr[lo] + (arr[hi] - arr[lo]) * (idx - lo)
  }

  function buildPolyline(sx, sw, totalW, h, ampScale, seedOffset, freqScale, timeSpeed, jaggedness) {
    const cy = h * 0.5
    const lane = h * 0.5
    const steps = Math.max(14, Math.min(160, Math.round(sw / 5.5)))
    const t = phase * timeSpeed
    const s = seed + seedOffset + Math.floor(t * 3.0) * 0.43
    const pts = new Array(steps + 1)
    for (let i = 0; i <= steps; i++) {
      const localU = i / steps
      const lx = localU * sw
      const gx = sx + lx
      const globalU = totalW > 0 ? gx / totalW : localU
      const pin = Math.pow(Math.max(0, 4 * localU * (1 - localU)), 0.48)
      const level = sampleBand(globalU)
      const punch = Math.pow(Math.max(0, level), 1.35)
      const j1 = knots(gx * 0.11 * freqScale + s + t * 2.4) - 0.5
      const j2 = knots(gx * 0.31 * freqScale + s * 1.9 - t * 4.8) - 0.5
      const amp = Math.min(
        lane * 0.84,
        (0.9 + lane * (0.14 + 1.25 * punch + 0.65 * strikeNow)) * ampScale
      )
      pts[i] = Qt.point(lx, cy + pin * amp * (1.35 * j1 + jaggedness * j2))
    }
    return pts
  }

  opacity: playing ? 1 : 0.36

  onPlayingChanged: {
    if (!playing) {
      strike = 0
      smoothOverall = 0.08
      smoothBass = 0.04
      paintTick++
    }
  }

  function stepFrame() {
    const dt = tickMs / 1000
    phase += dt

    const raw = root.levels && root.levels.length > 0 ? root.levels : []
    const energy = SpectrumModel.audioEnergy(raw)
    const hasAudio = root.spectrumActive && raw.length > 0 && energy.peak > 0.005

    const arr = _smoothed
    for (let i = 0; i < bandCount; i++) {
      const target = hasAudio
        ? Math.max(0, Math.min(1, Number(raw[i]) || 0))
        : Math.max(0.03, 0.07 + 0.05 * Math.sin(phase * 2.4 + i * 0.55))
      const cur = arr[i] || 0.04
      arr[i] = cur + (target - cur) * (target > cur ? 0.65 : 0.25)
    }

    const targetOverall = hasAudio ? energy.overall : 0.10
    const targetBass = hasAudio ? energy.bass : 0.06

    smoothOverall += (targetOverall - smoothOverall) * (targetOverall > smoothOverall ? 0.55 : 0.20)
    smoothBass += (targetBass - smoothBass) * (targetBass > smoothBass ? 0.60 : 0.22)

    if (strikeCooldown > 0) strikeCooldown = Math.max(0, strikeCooldown - dt)
    const jump = targetBass - prevBass
    if (hasAudio && strikeCooldown <= 0 && (jump > 0.11 || (targetBass > 0.62 && strike < 0.18))) {
      strike = Math.min(1, Math.max(strike, 0.62 + Math.min(0.38, targetBass * 0.45 + jump * 1.5)))
      strikeCooldown = 0.15
      seed = (seed + 17.31) % 997.0
    } else {
      strike *= 0.76
      if (strike < 0.008) strike = 0
    }
    prevBass = targetBass

    paintTick++
  }

  Timer {
    id: frameTimer
    running: root.animated
    repeat: true
    interval: root.tickMs
    triggeredOnStart: true
    onTriggered: root.stepFrame()
  }

  Repeater {
    model: root.activeSegments

    delegate: Item {
      id: segItem
      required property var modelData
      required property int index

      x: modelData.x
      y: 0
      width: modelData.width
      height: root.height

      readonly property real fadeFraction: Math.min(0.34, Math.max(0.03, 28 / Math.max(1, width)))
      property var mainPoints: []
      property var forkPoints: []

      function rebuildPaths() {
        if (width < 10 || height <= 4) {
          mainPoints = []
          forkPoints = []
          return
        }
        mainPoints = root.buildPolyline(x, width, root.width, height, 1.0, index * 3.1, 1.0, 1.0, 0.88)
        if (root.forkAlphaNow > 0.05) {
          forkPoints = root.buildPolyline(x, width, root.width, height, 1.22, 19.3 + index * 7.1, 1.32, 1.6, 1.05)
        } else if (forkPoints.length > 0) {
          forkPoints = []
        }
      }

      readonly property int trigger: root.paintTick
      onTriggerChanged: rebuildPaths()
      onWidthChanged: rebuildPaths()
      onHeightChanged: rebuildPaths()
      Component.onCompleted: rebuildPaths()

      // Static horizontal feather mask (recomputed only when gap width changes).
      Item {
        id: fadeMask
        anchors.fill: parent
        visible: false
        layer.enabled: true

        Rectangle {
          anchors.fill: parent
          gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: segItem.fadeFraction; color: "white" }
            GradientStop { position: 1.0 - segItem.fadeFraction; color: "white" }
            GradientStop { position: 1.0; color: "transparent" }
          }
        }
      }

      // GPU scene-graph geometry for all strokes inside this gap.
      Shape {
        id: arcShape
        anchors.fill: parent
        visible: false
        layer.enabled: true
        layer.smooth: true
        preferredRendererType: Shape.CurveRenderer

        // Subtle centered flash glow on bass strikes
        ShapePath {
          strokeColor: "transparent"
          fillGradient: RadialGradient {
            centerX: segItem.width * 0.5
            centerY: segItem.height * 0.5
            focalX: centerX
            focalY: centerY
            centerRadius: Math.max(segItem.width * 0.45, segItem.height)
            GradientStop {
              position: 0.0
              color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b,
                Math.min(0.32, root.strikeNow * 0.26 + Math.max(0, root.energyNow - 0.42) * 0.12))
            }
            GradientStop { position: 1.0; color: "transparent" }
          }
          startX: 0; startY: 0
          PathLine { x: segItem.width; y: 0 }
          PathLine { x: segItem.width; y: segItem.height }
          PathLine { x: 0; y: segItem.height }
          PathLine { x: 0; y: 0 }
        }

        // Secondary fork — outer glow
        ShapePath {
          fillColor: "transparent"
          strokeColor: segItem.forkPoints.length > 0
            ? Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.30 * root.forkAlphaNow)
            : "transparent"
          strokeWidth: 2.2 + 0.9 * root.strikeNow
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.RoundCap
          PathPolyline { path: segItem.forkPoints }
        }

        // Secondary fork — hot core
        ShapePath {
          fillColor: "transparent"
          strokeColor: segItem.forkPoints.length > 0
            ? Qt.rgba(root.hot.r, root.hot.g, root.hot.b, 0.52 * root.forkAlphaNow)
            : "transparent"
          strokeWidth: 0.7 + 0.3 * root.strikeNow
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.RoundCap
          PathPolyline { path: segItem.forkPoints }
        }

        // Primary bolt — outer halo
        ShapePath {
          fillColor: "transparent"
          strokeColor: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.14 + 0.28 * root.intensityNow)
          strokeWidth: 4.4 + 3.2 * root.strikeNow + 1.4 * root.dynamicNow
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.RoundCap
          PathPolyline { path: segItem.mainPoints }
        }

        // Primary bolt — mid electric glow
        ShapePath {
          fillColor: "transparent"
          strokeColor: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.30 + 0.42 * root.intensityNow)
          strokeWidth: 2.0 + 1.4 * root.strikeNow + 0.6 * root.dynamicNow
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.RoundCap
          PathPolyline { path: segItem.mainPoints }
        }

        // Primary bolt — crisp white-hot core
        ShapePath {
          fillColor: "transparent"
          strokeColor: Qt.rgba(root.hot.r, root.hot.g, root.hot.b, 0.42 + 0.55 * root.intensityNow)
          strokeWidth: 0.8 + 0.65 * root.strikeNow + 0.25 * root.dynamicNow
          joinStyle: ShapePath.RoundJoin
          capStyle: ShapePath.RoundCap
          PathPolyline { path: segItem.mainPoints }
        }
      }

      // Single GPU mask pass feathers both ends cleanly over the glassy bar.
      MultiEffect {
        source: arcShape
        anchors.fill: arcShape
        maskEnabled: true
        maskSource: fadeMask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 0.5
      }
    }
  }
}
