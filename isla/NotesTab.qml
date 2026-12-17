import QtQuick
import QtQuick.Controls.Basic as QC

Item {
    id: tab
    property var island
    property var tasks: []
    property bool loaded: false

    Component.onCompleted: {
        island.loadStore("notes", v => { if (v && v.text !== undefined) note.text = v.text; tab.loaded = true })
        island.loadStore("tasks", v => { if (Array.isArray(v)) tab.tasks = v })
    }
    Component.onDestruction: island.typing = false
    readonly property bool focusedNow: note.activeFocus || taskIn.activeFocus || detailText.activeFocus
    property int openIdx: -1           // tarea abierta en detalle (-1 = ninguna)
    onFocusedNowChanged: island.typing = focusedNow

    function saveTasks() { island.saveStore("tasks", tasks) }
    function addTask() {
        const t = taskIn.text.trim(); if (!t) return
        tasks = tasks.concat([{ t: t, done: false }]); taskIn.text = ""; saveTasks()
    }
    function toggle(i) { const a = tasks.slice(); a[i] = { t: a[i].t, done: !a[i].done }; tasks = a; saveTasks() }
    function remove(i) { const a = tasks.slice(); a.splice(i, 1); tasks = a; openIdx = -1; saveTasks() }
    function rename(i, t) {
        if (i < 0 || i >= tasks.length || tasks[i].t === t) return
        const a = tasks.slice(); a[i] = { t: t, done: a[i].done }; tasks = a; saveTasks()
    }
    function openTask(i) { openIdx = i; detailText.text = tasks[i].t }
    function closeTask() {
        const t = detailText.text.trim()
        if (openIdx >= 0) { if (t) rename(openIdx, t); else remove(openIdx) }
        openIdx = -1
    }
    function clearDone() { tasks = tasks.filter(x => !x.done); saveTasks() }

    Timer { id: saveT; interval: 700; onTriggered: if (tab.loaded) tab.island.saveStore("notes", { text: note.text }) }

    Row {
        anchors.fill: parent; spacing: 10

        // notas rápidas
        Rectangle {
            width: parent.width * 0.5 - 5; height: parent.height; radius: 16; color: island.cCard
            Text { x: 12; y: 9; text: "Nota rápida"; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
            QC.ScrollView {
                anchors.fill: parent; anchors.topMargin: 28; anchors.margins: 6
                QC.TextArea {
                    id: note
                    wrapMode: TextEdit.Wrap
                    color: "white"; font.pixelSize: 13
                    placeholderText: "Escribe aquí… se guarda solo"
                    placeholderTextColor: island.cDim
                    selectionColor: island.accent
                    background: null
                    onTextChanged: saveT.restart()
                }
            }
        }

        // tareas
        Rectangle {
            width: parent.width * 0.5 - 5; height: parent.height; radius: 16; color: island.cCard
            Text { x: 12; y: 9; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold
                text: "Tareas · " + tab.tasks.filter(x => !x.done).length + " pendientes" }
            IconBtn { anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 2
                size: 14; icon: "edit-clear-all-symbolic"; tint: island.cDim; onClicked: tab.clearDone() }

            Rectangle {
                id: inBox
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                anchors.margins: 10; anchors.topMargin: 32
                height: 32; radius: 10; color: island.cCard2
                QC.TextField {
                    id: taskIn
                    anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 34
                    color: "white"; font.pixelSize: 13; background: null
                    placeholderText: "Nueva tarea…"; placeholderTextColor: island.cDim
                    selectionColor: island.accent
                    onAccepted: tab.addTask()
                }
                IconBtn { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    size: 14; icon: "list-add-symbolic"; onClicked: tab.addTask() }
            }

            ListView {
                anchors.top: inBox.bottom; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.margins: 8; anchors.topMargin: 6
                clip: true; spacing: 1
                model: tab.tasks
                QC.ScrollBar.vertical: QC.ScrollBar { width: 4 }
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    width: ListView.view.width - 6
                    // con el ratón encima (tras un instante) se ve el texto entero
                    readonly property bool expanded: hoverT.ready && txt.truncatedFull
                    height: expanded ? Math.max(32, fullTxt.implicitHeight + 14) : 32
                    Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    clip: true
                    HoverHandler { id: rowHover }
                    Timer {
                        id: hoverT; interval: 280
                        property bool ready: false
                        running: rowHover.hovered && !ready
                        onTriggered: ready = true
                    }
                    Connections { target: rowHover; function onHoveredChanged() { if (!rowHover.hovered) hoverT.ready = false } }
                    Rectangle { anchors.fill: parent; radius: 8; color: rowHover.hovered ? "#14ffffff" : "transparent" }
                    Rectangle {
                        id: chk; x: 4; y: 7
                        width: 18; height: 18; radius: 9
                        color: modelData.done ? island.accent : "transparent"
                        border.width: 2; border.color: modelData.done ? island.accent : island.cDim
                        Text { anchors.centerIn: parent; text: "✓"; color: "black"; font.pixelSize: 11; font.bold: true; visible: modelData.done }
                        MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: tab.toggle(index) }
                    }
                    Text {
                        id: txt
                        // true si el texto no cabe en una línea
                        readonly property bool truncatedFull: fullTxt.implicitHeight > height + 2
                        x: 32; y: 0; height: 32; verticalAlignment: Text.AlignVCenter; width: parent.width - 32 - 28
                        visible: !row.expanded
                        text: modelData.t; elide: Text.ElideRight; font.pixelSize: 13
                        color: modelData.done ? island.cDim : "white"; font.strikeout: modelData.done
                    }
                    Text {
                        id: fullTxt
                        x: 32; y: 7; width: txt.width
                        opacity: row.expanded ? 1 : 0
                        text: modelData.t; wrapMode: Text.Wrap; font.pixelSize: 13; lineHeight: 1.1
                        color: modelData.done ? island.cDim : "white"; font.strikeout: modelData.done
                    }
                    MouseArea {
                        x: txt.x; width: txt.width; height: parent.height
                        cursorShape: Qt.PointingHandCursor
                        onClicked: tab.openTask(row.index)
                    }
                    IconBtn { anchors.right: parent.right; y: 2
                        size: 12; icon: "edit-delete-symbolic"; tint: island.cDim; onClicked: tab.remove(index) }
                }
            }

            // tarea abierta: texto completo y editable
            Rectangle {
                id: detail
                anchors.fill: parent; radius: 16; color: island.cSolid
                visible: opacity > 0
                opacity: tab.openIdx >= 0 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }
                MouseArea { anchors.fill: parent }   // no dejar pasar clics a la lista
                readonly property var task: tab.openIdx >= 0 && tab.openIdx < tab.tasks.length ? tab.tasks[tab.openIdx] : null

                IconBtn { id: backBtn; x: 2; y: 2; size: 14; icon: "go-previous-symbolic"; onClicked: tab.closeTask() }
                Text { anchors.left: backBtn.right; anchors.verticalCenter: backBtn.verticalCenter
                    text: "Tarea"; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
                Row {
                    anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 2
                    IconBtn { size: 14; icon: detail.task && detail.task.done ? "edit-undo-symbolic" : "checkmark-symbolic"
                        tint: detail.task && detail.task.done ? island.cDim : island.accent
                        onClicked: tab.toggle(tab.openIdx) }
                    IconBtn { size: 14; icon: "edit-delete-symbolic"; tint: island.cDim; onClicked: tab.remove(tab.openIdx) }
                }
                Rectangle {
                    anchors.fill: parent; anchors.margins: 10; anchors.topMargin: 36
                    radius: 10; color: island.cCard2
                    QC.ScrollView {
                        anchors.fill: parent; anchors.margins: 4
                        QC.TextArea {
                            id: detailText
                            wrapMode: TextEdit.Wrap
                            color: detail.task && detail.task.done ? island.cDim : "white"; font.pixelSize: 13
                            selectionColor: island.accent
                            background: null
                            Keys.onEscapePressed: tab.closeTask()
                            Keys.onReturnPressed: (e) => { if (e.modifiers & Qt.ShiftModifier) e.accepted = false; else tab.closeTask() }
                        }
                    }
                }
            }
        }
    }
}
