import QtQuick
import QtQuick.Controls.Basic as QC
import org.kde.kirigami as Kirigami

// Bandeja: suelta aquí archivos, enlaces o texto y arrástralos a otro sitio.
// Guarda REFERENCIAS (no copias): al sacarlos se copia el archivo original.
Rectangle {
    id: tray
    property var island
    property var items: []          // [{type:"file"|"link"|"text", url, path, text, name}]
    property var info: ({})         // path -> {exists, dir, size}
    property bool over: false
    property bool selfDrag: false      // hay un arrastre que sale de esta misma bandeja
    radius: 16
    color: island.cCard
    border.width: over ? 2 : 0
    border.color: island.accent

    // ---------- datos ----------
    Component.onCompleted: island.loadStore("tray", v => { if (Array.isArray(v)) { tray.items = v; tray.refreshInfo() } })
    function save() { island.saveStore("tray", items) }
    function refreshInfo() {
        const paths = items.filter(i => i.type === "file").map(i => i.path)
        if (paths.length === 0) { info = ({}); return }
        island.backend("trayinfo '" + island.utf8b64(JSON.stringify(paths)) + "'", out => { try { tray.info = JSON.parse(out) } catch (e) {} })
    }
    function baseName(p) { const parts = p.split("/").filter(x => x !== ""); return parts.length ? parts[parts.length - 1] : p }
    function addFromDrop(drop) {
        const add = []
        if (drop.hasUrls && drop.urls.length > 0) {
            for (const u of drop.urls) {
                const s = u.toString()
                if (s.indexOf("file://") === 0) {
                    const p = decodeURIComponent(s.substring(7))
                    add.push({ type: "file", url: s, path: p, name: baseName(p) })
                } else add.push({ type: "link", url: s, name: s.replace(/^https?:\/\//, "") })
            }
        } else if (drop.hasText && drop.text.trim() !== "") {
            const t = drop.text.substring(0, 5000)
            add.push({ type: "text", text: t, name: t.trim().split("\n")[0].substring(0, 60) })
        }
        const key = i => i.type === "text" ? "t:" + i.text : "u:" + i.url
        const have = new Set(items.map(key))
        const fresh = add.filter(i => !have.has(key(i)))
        if (fresh.length === 0) { island.toast("Ya estaba en la bandeja"); return }
        items = fresh.concat(items).slice(0, 60)
        save(); refreshInfo()
        island.toast(fresh.length === 1 ? "Añadido a la bandeja" : fresh.length + " elementos añadidos")
    }
    function removeAt(i) { const a = items.slice(); a.splice(i, 1); items = a; save(); refreshInfo() }
    function clearAll() { items = []; info = ({}); save() }

    function fmtSize(b) { return b >= 1073741824 ? (b / 1073741824).toFixed(1) + " GB" : b >= 1048576 ? (b / 1048576).toFixed(1) + " MB"
                          : b >= 1024 ? Math.round(b / 1024) + " KB" : b + " B" }
    function ext(n) { const m = /\.([^./]+)$/.exec(n); return m ? m[1].toLowerCase() : "" }
    function isImage(n) { return ["png", "jpg", "jpeg", "gif", "webp", "bmp", "svg"].indexOf(ext(n)) !== -1 }
    function iconFor(it) {
        if (it.type === "link") return "internet-services"
        if (it.type === "text") return "text-x-generic"
        if (info[it.path] && info[it.path].dir) return "folder"
        const e = ext(it.name)
        if (e === "pdf") return "application-pdf"
        if (["zip", "tar", "gz", "xz", "7z", "rar", "zst"].indexOf(e) !== -1) return "application-x-archive"
        if (["mp3", "flac", "ogg", "wav", "m4a", "opus"].indexOf(e) !== -1) return "audio-x-generic"
        if (["mp4", "mkv", "webm", "avi", "mov"].indexOf(e) !== -1) return "video-x-generic"
        if (["doc", "docx", "odt", "rtf"].indexOf(e) !== -1) return "x-office-document"
        if (["xls", "xlsx", "ods", "csv"].indexOf(e) !== -1) return "x-office-spreadsheet"
        if (["ppt", "pptx", "odp"].indexOf(e) !== -1) return "x-office-presentation"
        return "text-x-generic"
    }
    function subtitle(it) {
        if (it.type === "link") return "enlace"
        if (it.type === "text") return "texto"
        const f = info[it.path]
        if (!f) return it.path.replace(/^\/home\/[^/]+/, "~")
        if (!f.exists) return "no se encuentra el archivo original"
        return (f.dir ? "carpeta" : fmtSize(f.size)) + " · " + it.path.replace(/^\/home\/[^/]+/, "~")
    }

    // ---------- cabecera ----------
    Item {
        id: head
        x: 12; y: 6; width: parent.width - 24; height: 24
        Text { anchors.verticalCenter: parent.verticalCenter; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold
            text: "Bandeja · " + tray.items.length }
        IconBtn { anchors.right: parent.right; anchors.rightMargin: -8; anchors.verticalCenter: parent.verticalCenter; size: 13
            visible: tray.items.length > 0
            icon: "edit-clear-all-symbolic"; tint: island.cDim; onClicked: { tray.clearAll(); island.toast("Bandeja vaciada") } }
    }

    // ---------- vacío ----------
    Column {
        visible: tray.items.length === 0
        anchors.centerIn: parent; spacing: 8; width: parent.width - 40
        Kirigami.Icon { anchors.horizontalCenter: parent.horizontalCenter; width: 38; height: 38; source: "folder-download-symbolic"
            isMask: true; color: tray.over ? island.accent : island.cDim }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: tray.over ? "Suéltalo aquí" : "Suelta aquí archivos, enlaces o texto"
            color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold; horizontalAlignment: Text.AlignHCenter; width: parent.width; wrapMode: Text.Wrap }
        Text { anchors.horizontalCenter: parent.horizontalCenter; width: parent.width; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
            text: "Luego arrástralos desde aquí adonde quieras. Se copian: el original no se mueve."; color: island.cDim; font.pixelSize: 11 }
    }

    // ---------- lista ----------
    ListView {
        id: list
        visible: tray.items.length > 0
        x: 8; y: 34; width: parent.width - 16; height: parent.height - 34 - 6
        clip: true; spacing: 4
        interactive: false                 // para que arrastrar un elemento no lo confunda con desplazar la lista
        model: tray.items
        WheelHandler { onWheel: event => list.contentY = Math.max(0, Math.min(Math.max(0, list.contentHeight - list.height), list.contentY - event.angleDelta.y)) }
        delegate: Rectangle {
            id: card
            required property var modelData
            required property int index
            readonly property var f: modelData.type === "file" ? tray.info[modelData.path] : null
            readonly property bool missing: !!f && !f.exists
            width: list.width; height: 46; radius: 12
            color: dma.containsMouse || dh.active ? island.cCard2 : "#232326"
            opacity: missing ? 0.55 : 1

            // --- datos que viajan al arrastrar ---
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction | Qt.LinkAction
            Drag.mimeData: modelData.type === "text"
                ? ({ "text/plain": modelData.text })
                : ({ "text/uri-list": modelData.url + "\r\n", "text/plain": modelData.type === "file" ? modelData.path : modelData.url })
            Drag.imageSource: Qt.resolvedUrl("drag.png")     // imagen fija: nada asíncrono mientras dura el arrastre
            property bool dragging: false
            function dragStarted() { if (dragging) return; dragging = true; tray.selfDrag = true; island.holdOpen(true) }
            function dragEnded()   { if (!dragging) return; dragging = false; tray.selfDrag = false; island.holdOpen(false) }
            Drag.onDragFinished: dropAction => card.dragEnded()
            Component.onDestruction: if (dragging) { tray.selfDrag = false; island.holdOpen(false) }

            Rectangle { // miniatura / icono
                x: 7; y: 6; width: 34; height: 34; radius: 8; color: island.cCard2; clip: true
                Image { id: thumb; anchors.fill: parent; visible: modelData.type === "file" && tray.isImage(modelData.name) && !card.missing
                    source: visible ? modelData.url : ""; sourceSize.width: 68; sourceSize.height: 68
                    fillMode: Image.PreserveAspectCrop; asynchronous: true }
                Kirigami.Icon { anchors.centerIn: parent; width: 22; height: 22; visible: !thumb.visible || thumb.status !== Image.Ready
                    source: tray.iconFor(modelData) }
            }
            Column {
                x: 50; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 50 - 30
                Text { width: parent.width; text: modelData.name; elide: Text.ElideMiddle; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold }
                Text { width: parent.width; text: tray.subtitle(modelData); elide: Text.ElideMiddle
                    color: card.missing ? island.cOrange : island.cDim; font.pixelSize: 10 }
            }
            IconBtn { anchors.right: parent.right; anchors.rightMargin: 0; anchors.verticalCenter: parent.verticalCenter; size: 11
                icon: "edit-delete-symbolic"; tint: island.cDim; onClicked: tray.removeAt(index) }

            MouseArea { id: dma; anchors.fill: parent; anchors.rightMargin: 30; hoverEnabled: true; cursorShape: Qt.OpenHandCursor
                onClicked: {
                    if (modelData.type === "text") { island.backend("clipset '" + island.utf8b64(modelData.text) + "'"); island.toast("Texto copiado") }
                    else if (!card.missing) { Qt.openUrlExternally(modelData.url); island.closeIsland() }
                } }
            DragHandler {
                id: dh
                target: null
                enabled: !card.missing
                // Al empezar el arrastre el sistema toma el puntero y este gesto pasa a "inactivo": NO es el final
                // del arrastre. El final llega por Drag.onDragFinished (no cancelar aquí).
                onActiveChanged: if (active) { card.dragStarted(); card.Drag.active = true }
            }
        }
    }

    // ---------- zona de suelta: toda la bandeja ----------
    DropArea {
        anchors.fill: parent
        z: -1                            // por debajo de los elementos; los eventos de arrastre llegan igualmente
        onEntered: drag => {
            if (tray.selfDrag || !(drag.hasUrls || drag.hasText)) { drag.accepted = false; return }   // no aceptes tu propio arrastre
            if (!tray.over) { tray.over = true; island.holdOpen(true) }
        }
        onExited: { if (tray.over) { tray.over = false; island.holdOpen(false) } }
        onDropped: drop => {
            if (tray.over) { tray.over = false; island.holdOpen(false) }
            tray.addFromDrop(drop); drop.accept(Qt.CopyAction)
        }
    }
}
