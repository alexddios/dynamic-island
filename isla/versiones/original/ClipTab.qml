import QtQuick
import QtQuick.Controls.Basic as QC

Item {
    id: tab
    property var island
    property var items: []
    function load() { island.backend("clip", out => { try { tab.items = JSON.parse(out) } catch (e) {} }) }
    Component.onCompleted: load()
    Timer { interval: 2000; running: true; repeat: true; onTriggered: tab.load() }

    Row {
        anchors.fill: parent; spacing: 10

        // ---- historial del portapapeles ----
        Column {
            width: parent.width * 0.5 - 5; height: parent.height; spacing: 8
            Item {
                width: parent.width; height: 24
                Text { anchors.verticalCenter: parent.verticalCenter; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold
                    text: "Portapapeles · " + tab.items.length }
                IconBtn { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; size: 14
                    icon: "edit-clear-all-symbolic"; tint: island.cDim
                    onClicked: { island.backend("clipclear"); tab.items = []; island.toast("Historial vaciado") } }
            }
            ListView {
                width: parent.width; height: parent.height - 32
                clip: true; spacing: 4
                model: tab.items
                QC.ScrollBar.vertical: QC.ScrollBar { width: 4 }
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width - 8
                    height: Math.min(64, lbl.implicitHeight + 16)
                    radius: 12; color: ma.containsMouse ? island.cCard2 : island.cCard
                    Text { id: lbl; x: 12; width: parent.width - 24; anchors.verticalCenter: parent.verticalCenter
                        text: modelData.text.trim(); color: "white"; font.pixelSize: 12; font.family: "monospace"
                        elide: Text.ElideRight; maximumLineCount: 3; wrapMode: Text.WrapAnywhere }
                    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: { island.backend("clipset '" + island.utf8b64(modelData.text) + "'"); island.toast("Copiado") } }
                }
            }
        }

        // ---- bandeja de archivos ----
        Bandeja {
            island: tab.island
            width: parent.width - parent.width * 0.5 - 5; height: parent.height
        }
    }
}
