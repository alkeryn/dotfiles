import QtQuick
import QtQuick.Shapes
import Quickshell.Io

// Use the same backlight class as the laptop brightness keys.
Item {
  id: root

  required property var theme
  required property var fonts

  implicitHeight: theme.bar_height
  implicitWidth: content.implicitWidth

  property bool available: false
  property int percentage: 0
  property real wheel_accum: 0
  property int pending_steps: 0

  // Serialize polls and relative changes so quick scrolls don't race each
  // other. Both `info` and `set` report the resulting percentage with -m.
  function sync_brightness() {
    if (!root.theme.laptop || control.running) return;
    const args = ["brightnessctl", "--class=backlight", "-m"];
    const delta = Math.min(100, Math.abs(root.pending_steps) * 5);
    if (delta === 0) args.push("info");
    else args.push("set", root.pending_steps > 0 ? "+" + delta + "%" : delta + "%-");
    root.pending_steps = 0;
    control.exec(args);
  }

  Process {
    id: control
    stdout: StdioCollector {
      onStreamFinished: {
        // brightnessctl -m: device,class,current,percentage,max
        const fields = this.text.trim().split(",");
        root.available = fields[1] === "backlight" && /^\d+%$/.test(fields[3]);
        if (root.available) root.percentage = parseInt(fields[3], 10);
      }
    }
    onExited: if (root.pending_steps !== 0) Qt.callLater(root.sync_brightness)
  }

  Timer {
    interval: 1000
    running: root.theme.laptop
    repeat: true
    triggeredOnStart: true
    onTriggered: root.sync_brightness()
  }

  Row {
    id: content
    height: parent.height
    spacing: root.fonts.advance(0, " ")

    PolyText {
      theme: root.theme
      fonts: root.fonts
      segments: [{ text: root.percentage + "%", color: root.theme.foreground }]
    }

    Rectangle {
      id: moon
      // Match the visible digits, not the center of the bar's line box.
      readonly property rect digit_bounds: root.fonts.ready
        ? root.fonts.metrics(0).tightBoundingRect("0") : Qt.rect(0, 0, 0, 0)
      y: Math.round(root.fonts.font_baseline(0) + digit_bounds.y)
      width: digit_bounds.height
      height: width
      radius: width / 2
      color: "transparent"
      border.color: root.theme.foreground

      Shape {
        anchors.fill: parent
        visible: root.percentage > 0
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          strokeWidth: -1
          fillColor: root.theme.foreground
          // The lit left rim stays circular. The shadow edge flattens at
          // half brightness, then bows right as the moon becomes full.
          PathAngleArc {
            centerX: moon.radius; centerY: moon.radius
            radiusX: moon.radius; radiusY: moon.radius
            startAngle: -90; sweepAngle: -180
          }
          PathAngleArc {
            moveToStart: false
            centerX: moon.radius; centerY: moon.radius
            radiusX: moon.radius * Math.abs(1 - root.percentage / 50)
            radiusY: moon.radius
            startAngle: 90; sweepAngle: root.percentage < 50 ? 180 : -180
          }
        }
      }
    }
  }

  MouseArea {
    anchors.fill: parent
    enabled: root.available
    acceptedButtons: Qt.NoButton
    onWheel: function(wheel) {
      root.wheel_accum += wheel.angleDelta.y;
      const steps = Math.trunc(root.wheel_accum / 120);
      if (steps === 0) return;
      root.wheel_accum -= steps * 120;
      root.pending_steps += steps;
      root.sync_brightness();
    }
  }
}
