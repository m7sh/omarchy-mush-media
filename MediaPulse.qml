import QtQuick

// Three-bar now-playing pulse. The parent widget's existing animation tick
// calls advance(); the pulse starts where it left off, then rests when the
// track pauses or the widget is hidden.
Item {
  id: root

  required property bool playing
  property color tint: "white"
  property bool admitted: true
  property real barH1: 0.08
  property real barH2: 0.08
  property real barH3: 0.08

  implicitWidth: 16
  implicitHeight: 14

  property real elapsed: 0
  property bool settling: false
  property real restElapsed: 0
  property var restStart: [0.08, 0.08, 0.08]
  property var pulseStart: [0.08, 0.08, 0.08]

  readonly property var pulseDurations: [[220, 300, 260, 280], [310, 280, 340, 290], [380, 320, 350, 400]]
  readonly property var pulseTargets: [[0.85, 0.18, 0.70, 0.10], [0.45, 0.92, 0.28, 0.65], [0.60, 0.12, 0.95, 0.32]]

  function pulseAt(milliseconds, band, firstLevel) {
    const durations = pulseDurations[band]
    const targets = pulseTargets[band]
    const period = durations.reduce(function(sum, value) { return sum + value }, 0)
    let time = milliseconds % period
    let from = milliseconds < period
      ? (firstLevel === undefined ? 0.08 : firstLevel) : targets[3]
    for (let index = 0; index < durations.length; index++) {
      if (time <= durations[index]) {
        const eased = (1 - Math.cos(Math.PI * time / durations[index])) / 2
        return from + (targets[index] - from) * eased
      }
      time -= durations[index]
      from = targets[index]
    }
    return targets[3]
  }

  function restAt(milliseconds, band, from) {
    const duration = [380, 430, 480][band]
    const remaining = 1 - Math.min(1, Math.max(0, milliseconds) / duration)
    return 0.08 + (from - 0.08) * remaining * remaining * remaining
  }

  function advance(milliseconds) {
    if (playing) {
      elapsed += milliseconds
      barH1 = pulseAt(elapsed, 0, pulseStart[0])
      barH2 = pulseAt(elapsed, 1, pulseStart[1])
      barH3 = pulseAt(elapsed, 2, pulseStart[2])
    } else if (settling) {
      restElapsed = Math.min(480, restElapsed + milliseconds)
      barH1 = restAt(restElapsed, 0, restStart[0])
      barH2 = restAt(restElapsed, 1, restStart[1])
      barH3 = restAt(restElapsed, 2, restStart[2])
      settling = barH1 !== 0.08 || barH2 !== 0.08 || barH3 !== 0.08
    }
  }

  function cancelRest() {
    settling = false
    if (!playing) { barH1 = 0.08; barH2 = 0.08; barH3 = 0.08 }
  }

  onPlayingChanged: {
    elapsed = 0
    if (playing) {
      settling = false
      pulseStart = [barH1, barH2, barH3]
    } else if (visible && admitted) {
      restElapsed = 0
      restStart = [barH1, barH2, barH3]
      settling = barH1 !== 0.08 || barH2 !== 0.08 || barH3 !== 0.08
    } else cancelRest()
  }
  onVisibleChanged: if (!visible) cancelRest()
  onAdmittedChanged: if (!admitted) cancelRest()

  Row {
    anchors.fill: parent
    spacing: 2

    Repeater {
      model: 3

      delegate: Item {
        required property int index
        readonly property real level: index === 0 ? root.barH1
          : index === 1 ? root.barH2 : root.barH3
        width: Math.max(2, (parent.width - 4) / 3)
        height: parent.height

        Rectangle {
          anchors.bottom: parent.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.max(2, parent.width - 1)
          height: Math.max(width, parent.height * parent.level)
          radius: width / 2
          color: root.tint
        }
      }
    }
  }
}
