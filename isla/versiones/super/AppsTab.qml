import QtQuick
import QtQuick.Controls.Basic as QC
import org.kde.kirigami as Kirigami

Item {
    id: tab
    property var island
    property var apps: []
    property var favIds: ["obsidian.desktop", "google-chrome.desktop", "spotify.desktop"]
    property bool adding: false
    readonly property var favs: favIds.map(id => apps.find(a => a.id === id)).filter(a => a)
    readonly property var filtered: {
        const q = search.text.trim().toLowerCase()
        return apps.filter(a => favIds.indexOf(a.id) === -1 && (q === "" || a.name.toLowerCase().indexOf(q) !== -1))
    }
    Component.onCompleted: {
        island.backend("apps", out => { try { tab.apps = JSON.parse(out) } catch (e) {} })
        island.loadStore("apps", v => { if (v && v.length !== undefined) tab.favIds = v })
    }
    Component.onDestruction: island.typing = false
    onAddingChanged: { search.text = ""; if (adding) search.forceActiveFocus() }
    readonly property bool focusedNow: search.activeFocus
    onFocusedNowChanged: island.typing = focusedNow

    function saveFavs(l) { favIds = l; island.saveStore("apps", l) }
    function launch(a) { island.backend("launch '" + a.path + "'"); island.closeIsland() }
    function addFav(a) { saveFavs(favIds.concat([a.id])); adding = false }
    function removeFav(a) { saveFavs(favIds.filter(i => i !== a.id)) }

    Column {
        anchors.fill: parent; spacing: 8
        Rectangle {
            visible: tab.adding
            width: parent.width; height: tab.adding ? 34 : 0; radius: 12; color: island.cCard
            QC.TextField {
                id: search
                anchors.fill: parent; anchors.leftMargin: 10
                color: "white"; font.pixelSize: 14; background: null
                placeholderText: "Buscar aplicaciones…"; placeholderTextColor: island.cDim
                selectionColor: island.accent
                Keys.onEscapePressed: tab.adding = false
                onAccepted: if (tab.filtered.length > 0) tab.addFav(tab.filtered[0])
            }
        }
        GridView {
            id: grid
            width: parent.width; height: parent.height - (tab.adding ? 42 : 0)
            clip: true
            cellWidth: width / 6; cellHeight: 84
            model: tab.adding ? tab.filtered : tab.favs.concat([{ id: "__add__", name: "Añadir", icon: "list-add" }])
            QC.ScrollBar.vertical: QC.ScrollBar { width: 4 }
            delegate: Item {
                required property var modelData
                required property int index
                width: grid.cellWidth; height: grid.cellHeight
                Rectangle {
                    anchors.fill: parent; anchors.margins: 3; radius: 12
                    color: ma.containsMouse ? island.cCard2 : (tab.adding && index === 0 && search.text !== "" ? island.cCard : "transparent")
                }
                Column {
                    anchors.centerIn: parent; spacing: 5; width: parent.width - 10
                    Kirigami.Icon { anchors.horizontalCenter: parent.horizontalCenter; width: 40; height: 40
                        source: modelData.icon || "application-x-executable" ; fallback: "application-x-executable" }
                    Text { width: parent.width; text: modelData.name; color: "white"; font.pixelSize: 11
                        elide: Text.ElideRight; horizontalAlignment: Text.AlignHCenter }
                }
                MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (tab.adding) tab.addFav(modelData)
                        else if (modelData.id === "__add__") tab.adding = true
                        else if (mouse.button === Qt.RightButton) tab.removeFav(modelData)
                        else tab.launch(modelData)
                    } }
            }
        }
    }
}
