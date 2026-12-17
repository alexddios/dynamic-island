import QtQuick
import QtQuick.Controls.Basic as QC
import org.kde.kirigami as Kirigami

Item {
    id: tab
    property var island
    property real now: Date.now() / 1000
    Component.onCompleted: island.notifUnread = 0
    Timer { interval: 1000; running: true; repeat: true; onTriggered: tab.now = Date.now() / 1000 }
    // al estar en esta pestaña, lo nuevo no cuenta como no leído
    Connections { target: island; function onNotifUnreadChanged() { if (island.notifUnread > 0) island.notifUnread = 0 } }

    function ago(sec) {
        const s = Math.max(0, now - sec)
        if (s < 60) return "ahora"
        if (s < 3600) return Math.floor(s / 60) + " min"
        if (s < 86400) return Math.floor(s / 3600) + " h"
        return Math.floor(s / 86400) + " d"
    }
    function removeAt(i) { const a = island.notifHistory.slice(); a.splice(i, 1); island.notifHistory = a }

    Column {
        anchors.fill: parent; spacing: 8
        Item {
            width: parent.width; height: 24
            Text { anchors.verticalCenter: parent.verticalCenter; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold
                text: "Notificaciones · " + island.notifHistory.length }
            IconBtn { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; size: 14
                icon: "edit-clear-all-symbolic"; tint: island.cDim
                onClicked: { island.backend("notifclear"); island.notifHistory = [] } }
        }
        ListView {
            width: parent.width; height: parent.height - 32
            clip: true; spacing: 5
            model: island.notifHistory
            QC.ScrollBar.vertical: QC.ScrollBar { width: 4 }
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: ListView.view.width - 8
                height: Math.max(52, col.implicitHeight + 18)
                radius: 14; color: ma.containsMouse ? island.cCard2 : island.cCard
                Rectangle { x: 10; y: 10; width: 32; height: 32; radius: 9; color: island.cCard2
                    Kirigami.Icon { anchors.centerIn: parent; width: 22; height: 22
                        source: island.notifIconSource(modelData); fallback: "preferences-desktop-notification" } }
                Column {
                    id: col
                    x: 52; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 52 - 14
                    Row { width: parent.width
                        Text { width: parent.width - ag.width; text: modelData.app; color: island.cDim; font.pixelSize: 10
                            font.capitalization: Font.AllUppercase; elide: Text.ElideRight }
                        Text { id: ag; text: tab.ago(modelData.ts); color: island.cDim; font.pixelSize: 10 } }
                    Text { width: parent.width; text: modelData.summary; color: "white"; font.pixelSize: 13
                        font.weight: Font.DemiBold; elide: Text.ElideRight }
                    Text { visible: modelData.body !== ""; width: parent.width; text: modelData.body; color: "#c7c7cc"
                        font.pixelSize: 12; maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight }
                }
                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: tab.removeAt(index) }
            }
            Text { visible: parent.count === 0; anchors.centerIn: parent; text: "Sin notificaciones"
                color: island.cDim; font.pixelSize: 13 }
        }
    }
}
