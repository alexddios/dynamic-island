import QtQuick
import QtQuick.Effects
import org.kde.kirigami as Kirigami

Item {
    id: tab
    property var island
    readonly property var m: island ? island.media : null
    property real posNow: 0     // µs

    function fmt(us) {
        const s = Math.max(0, Math.floor(us / 1e6))
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }
    function syncPos() {
        if (!m) { posNow = 0; return }
        posNow = m.position + (m.status === "Playing" ? (Date.now() - island.mediaStamp) * 1000 : 0)
    }
    Timer { interval: 250; running: true; repeat: true; triggeredOnStart: true; onTriggered: { tab.syncPos(); tab.updateIdx() } }

    // ---------- letra (LRCLIB) ----------
    readonly property bool lyOn: island.cfg.lyrics !== false
    property string lyKey: ""
    property var ly: null                              // respuesta del backend
    property int curIdx: -1
    function trackKey(x) { return x ? x.artist + "|" + x.title + "|" + x.album + "|" + Math.round(x.length / 1e6) : "" }
    function fetchLyrics() {
        if (!m || !lyOn) return
        const k = trackKey(m)
        if (k === lyKey) return
        lyKey = k; ly = null; curIdx = -1
        const q = { artist: m.artist, title: m.title, album: m.album, length: m.length / 1e6 }
        island.backend("lyrics '" + island.utf8b64(JSON.stringify(q)) + "'", out => {
            if (tab.lyKey !== k) return                // ya cambió de canción
            try { tab.ly = JSON.parse(out) } catch (e) { tab.ly = { status: "error" } }
        })
    }
    onMChanged: { syncPos(); fetchLyrics() }
    onLyOnChanged: { lyKey = ""; if (lyOn) fetchLyrics() }
    Component.onCompleted: fetchLyrics()
    Timer { interval: 30000; running: !!tab.ly && tab.ly.status === "error"; repeat: true; onTriggered: { tab.lyKey = ""; tab.fetchLyrics() } }

    readonly property bool lyReady: !!ly && ly.status === "ok" && !ly.instrumental
    readonly property bool lySynced: lyReady && !!ly.synced && ly.synced.length > 0
    readonly property var lyLines: {
        if (!lyReady) return []
        if (lySynced) return ly.synced
        // sin sincronizar: reparte las frases a lo largo de la canción (aproximado)
        const txt = (ly.plain || []).filter(x => x !== "")
        const len = m && m.length > 0 ? m.length / 1e6 : txt.length * 4
        const a = len * 0.08, b = len * 0.92
        return txt.map((x, i) => ({ t: txt.length > 1 ? a + i * (b - a) / (txt.length - 1) : a, text: x }))
    }
    function updateIdx() {
        const L = lyLines
        if (!L || L.length === 0) { curIdx = -1; return }
        const t = posNow / 1e6 + 0.2
        let lo = 0, hi = L.length - 1, r = -1
        while (lo <= hi) { const mid = (lo + hi) >> 1; if (L[mid].t <= t) { r = mid; lo = mid + 1 } else hi = mid - 1 }
        if (r !== curIdx) curIdx = r
    }
    onLyLinesChanged: updateIdx()

    // ---- sin reproductor ----
    Column {
        visible: !tab.m
        anchors.centerIn: parent
        spacing: 10
        Kirigami.Icon { anchors.horizontalCenter: parent.horizontalCenter; width: 44; height: 44
            source: "multimedia-player-symbolic"; isMask: true; color: island.cDim }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Nada sonando"
            color: "white"; font.pixelSize: 16; font.weight: Font.DemiBold }
        Text { anchors.horizontalCenter: parent.horizontalCenter
            text: "Reproduce algo en Spotify, YouTube, VLC…"; color: island.cDim; font.pixelSize: 12 }
        Item { width: 1; height: 8 }
        // el volumen sigue disponible
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
            IconBtn { size: 16; tint: "white"; onClicked: island.toggleMute()
                icon: island.muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic" }
            Bar { width: 200; anchors.verticalCenter: parent.verticalCenter
                value: island.muted ? 0 : island.volume; onMoved: v => { if (island.muted) island.toggleMute(); island.setVolume(v) } }
        }
    }

    // ---- con reproductor ----
    Row {
        visible: !!tab.m
        anchors.fill: parent
        spacing: 22

        // portada
        Item {
            id: artBox
            width: 200; height: width
            anchors.verticalCenter: parent.verticalCenter
            Behavior on width { NumberAnimation { duration: 200 } }
            Rectangle { id: artMask; anchors.fill: parent; radius: 20; visible: false; layer.enabled: true }
            Rectangle { anchors.fill: parent; radius: 20; color: island.cCard2
                Kirigami.Icon { anchors.centerIn: parent; width: 56; height: 56; source: "multimedia-player-symbolic"
                    isMask: true; color: island.cDim; visible: art.status !== Image.Ready } }
            Image {
                id: art
                anchors.fill: parent
                source: tab.m ? tab.m.art : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                layer.enabled: true
                layer.effect: MultiEffect { maskEnabled: true; maskSource: artMask }
            }
        }

        Column {
            width: parent.width - artBox.width - 22
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            // selector: una etiqueta por cada cosa abierta. Clic en el nombre = manejarla; en el icono = play/pausa
            ListView {
                id: sources
                width: parent.width; height: 26
                orientation: ListView.Horizontal; spacing: 6; clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: island.players.length
                delegate: Rectangle {
                    id: src
                    required property int index
                    readonly property var p: island.players[index] || ({ player: "", label: "", status: "" })
                    readonly property bool sel: !!tab.m && tab.m.player === p.player
                    height: 26; width: srcBtn.width + srcTxt.width + 14; radius: 13
                    color: sel ? island.cCard2 : "transparent"
                    border.width: 1; border.color: sel ? island.accent : island.cCard2
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: island.selectPlayer(src.p.player) }
                    IconBtn {
                        id: srcBtn
                        x: 2; anchors.verticalCenter: parent.verticalCenter
                        size: 12; implicitHeight: 22; implicitWidth: 22; round: true
                        icon: src.p.status === "Playing" ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                        tint: src.p.status === "Playing" ? island.accent : "white"
                        onClicked: island.player("play-pause", src.p.player)
                    }
                    Text {
                        id: srcTxt
                        anchors.left: srcBtn.right; anchors.leftMargin: 3; anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, 110); elide: Text.ElideRight
                        text: src.p.label
                        color: src.sel ? "white" : island.cDim; font.pixelSize: 11
                    }
                }
            }

            Item {
                id: head
                width: parent.width; height: Math.max(headCol.height, 72)

                Column {
                    id: headCol
                    anchors.verticalCenter: parent.verticalCenter
                    width: tab.lyOn ? parent.width * 0.56 : parent.width
                    spacing: 6
                    Text {
                        id: titleTxt
                        width: parent.width; elide: Text.ElideRight; maximumLineCount: 2; wrapMode: Text.Wrap
                        text: tab.m ? (tab.m.title || "Sin título") : ""
                        color: "white"; font.pixelSize: tab.lyOn ? 18 : 20; font.weight: Font.Bold
                    }
                    Text {
                        id: artistTxt
                        width: parent.width; elide: Text.ElideRight
                        text: tab.m ? (tab.m.artist || tab.m.album || "") : ""
                        color: island.cDim; font.pixelSize: 14
                    }
                }

                // frase actual de la letra: cambia sola al ritmo de la canción
                Item {
                    id: lyricBox
                    visible: tab.lyOn
                    // ancho realmente usado a la izquierda (el más ancho de título y artista, con tope en la columna)
                    readonly property real usedW: Math.min(headCol.width, Math.max(titleTxt.contentWidth, artistTxt.contentWidth))
                    x: usedW + 14; width: parent.width - x - 6; height: parent.height
                    Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    property string shown: ""
                    readonly property string wanted: tab.lyOn && tab.lyReady && tab.curIdx >= 0 && tab.curIdx < tab.lyLines.length
                                                     ? (tab.lyLines[tab.curIdx].text || "♪") : ""
                    onWantedChanged: swap.restart()
                    Component.onCompleted: shown = wanted
                    SequentialAnimation {
                        id: swap
                        NumberAnimation { target: lyText; property: "opacity"; to: 0; duration: 110 }
                        ScriptAction { script: lyricBox.shown = lyricBox.wanted }
                        NumberAnimation { target: lyText; property: "opacity"; to: 1; duration: 220 }
                    }
                    Text {
                        id: lyText
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        text: lyricBox.shown
                        wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: 15; font.weight: Font.DemiBold; lineHeight: 1.1
                        color: "white"
                    }
                    Text {
                        visible: lyricBox.shown !== "" && tab.lyReady && !tab.lySynced
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: lyText.bottom; anchors.topMargin: 2
                        text: "aprox."; color: island.cDim; font.pixelSize: 9
                    }
                }
            }
            Item { width: 1; height: 4 }

            // progreso
            Bar {
                width: parent.width
                interactive: !!tab.m && tab.m.length > 0
                fill: island.accent
                value: tab.m && tab.m.length > 0 ? tab.posNow / tab.m.length : 0
                onMoved: v => { if (tab.m) { island.player("position " + (v * tab.m.length / 1e6).toFixed(1)); tab.posNow = v * tab.m.length } }
            }
            Item {
                width: parent.width; height: 14
                Text { anchors.left: parent.left; text: tab.fmt(tab.posNow); color: island.cDim; font.pixelSize: 11 }
                Text { anchors.right: parent.right; text: tab.m && tab.m.length > 0 ? tab.fmt(tab.m.length) : "--:--"
                    color: island.cDim; font.pixelSize: 11 }
            }

            // controles
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                IconBtn { size: 20; icon: "media-skip-backward-symbolic"; onClicked: island.player("previous") }
                Column {
                    IconBtn { size: 20; icon: "media-seek-backward-symbolic"; onClicked: island.player("position 10-") }
                }
                Rectangle {
                    width: 46; height: 46; radius: 23; color: "white"
                    anchors.verticalCenter: parent.verticalCenter
                    scale: pp.pressed ? 0.93 : 1
                    Behavior on scale { NumberAnimation { duration: 80 } }
                    Kirigami.Icon { anchors.centerIn: parent; width: 22; height: 22; isMask: true; color: "black"
                        source: tab.m && tab.m.status === "Playing" ? "media-playback-pause-symbolic" : "media-playback-start-symbolic" }
                    MouseArea { id: pp; anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: island.player("play-pause") }
                }
                IconBtn { size: 20; icon: "media-seek-forward-symbolic"; onClicked: island.player("position 10+") }
                IconBtn { size: 20; icon: "media-skip-forward-symbolic"; onClicked: island.player("next") }
            }

            // volumen
            Row {
                width: parent.width; spacing: 8
                IconBtn { size: 16; onClicked: island.toggleMute()
                    icon: island.muted || island.volume <= 0 ? "audio-volume-muted-symbolic"
                        : island.volume < 0.34 ? "audio-volume-low-symbolic"
                        : island.volume < 0.67 ? "audio-volume-medium-symbolic" : "audio-volume-high-symbolic" }
                Bar {
                    width: parent.width - 34 - 40 - 16; anchors.verticalCenter: parent.verticalCenter
                    value: island.muted ? 0 : island.volume
                    onMoved: v => { if (island.muted) island.toggleMute(); island.setVolume(v) }
                }
                Text { width: 40; anchors.verticalCenter: parent.verticalCenter
                    text: island.muted ? "off" : Math.round(island.volume * 100) + "%"
                    color: island.cDim; font.pixelSize: 12; horizontalAlignment: Text.AlignRight }
            }
        }
    }
}
