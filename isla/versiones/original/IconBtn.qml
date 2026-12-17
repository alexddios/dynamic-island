import QtQuick
import org.kde.kirigami as Kirigami

// Botón de icono monocromo con efecto hover.
Item {
    id: b
    property string icon: ""
    property string glyph: ""          // alternativa de texto
    property color tint: "white"
    property int size: 18
    property bool active: false
    property bool round: false
    property bool badge: false
    property color activeColor: "#33ffffff"
    signal clicked()

    implicitWidth: size + 18
    implicitHeight: size + 14

    Rectangle {
        anchors.fill: parent
        radius: b.round ? height / 2 : 9
        color: b.active ? b.activeColor : (ma.containsMouse ? "#22ffffff" : "transparent")
        scale: ma.pressed ? 0.92 : 1
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on scale { NumberAnimation { duration: 80 } }
    }
    Kirigami.Icon {
        visible: b.icon !== ""
        anchors.centerIn: parent
        width: b.size; height: b.size
        source: b.icon
        isMask: true
        color: b.tint
    }
    Text {
        visible: b.glyph !== ""
        anchors.centerIn: parent
        text: b.glyph; color: b.tint; font.pixelSize: b.size
    }
    Rectangle {
        visible: b.badge
        width: 8; height: 8; radius: 4; color: "#ff453a"
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 3
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: b.clicked()
    }
}
