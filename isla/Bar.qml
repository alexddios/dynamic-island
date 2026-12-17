import QtQuick

// Barra / deslizador. value en 0..1. Emite moved(v) al arrastrar.
Item {
    id: b
    property real value: 0
    property color fill: "white"
    property color track: "#33ffffff"
    property int thickness: 6
    property bool interactive: true
    property bool handle: true
    signal moved(real v)
    implicitHeight: 20

    readonly property real v: Math.max(0, Math.min(1, value))
    Rectangle {
        id: tr
        width: parent.width; height: b.thickness; radius: height / 2
        anchors.verticalCenter: parent.verticalCenter
        color: b.track
        Rectangle {
            width: tr.width * b.v; height: parent.height; radius: height / 2; color: b.fill
        }
        Rectangle {
            visible: b.interactive && b.handle
            width: 12; height: 12; radius: 6; color: "white"
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(tr.width - width, tr.width * b.v - width / 2))
            scale: ma.pressed || ma.containsMouse ? 1.15 : 0.9
            Behavior on scale { NumberAnimation { duration: 100 } }
        }
    }
    MouseArea {
        id: ma
        enabled: b.interactive
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        function emit(mx) { b.moved(Math.max(0, Math.min(1, mx / width))) }
        onPressed: mouse => emit(mouse.x)
        onPositionChanged: mouse => { if (pressed) emit(mouse.x) }
    }
}
