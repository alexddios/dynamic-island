import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import QtQuick.Controls.Basic as QC
import org.kde.kirigami as Kirigami

// Inicio: lo importante de cada pestaña de un vistazo (Claude, música, el día y las tareas)
Item {
    id: tab
    property var island
    property real now: Date.now() / 1000

    // ---------------- datos ----------------
    property var d: null                       // lo mismo que usa la pestaña de Claude
    property var weather: null
    property var cal: null
    property var tasks: []
    property bool tasksLoaded: false
    readonly property var u: d ? d.usage : null
    readonly property var l5: d && d.limits && d.limits.fiveHour ? d.limits.fiveHour : null
    readonly property var l7: d && d.limits && d.limits.sevenDay ? d.limits.sevenDay : null
    readonly property var m: island ? island.media : null

    function loadClaude() { island.backend("claude", out => { try { tab.d = JSON.parse(out) } catch (e) {} }) }
    function loadDay() {
        const city = island.cfg.city || "", ics = island.cfg.ics || ""
        if (city !== "") island.backend("weather '" + island.utf8b64(city) + "'", out => { try { tab.weather = JSON.parse(out) } catch (e) {} })
        if (ics !== "") island.backend("cal '" + island.utf8b64(ics) + "' 14", out => { try { tab.cal = JSON.parse(out) } catch (e) {} })
    }
    Component.onCompleted: {
        loadClaude(); loadDay()
        island.loadStore("tasks", v => { if (Array.isArray(v)) tab.tasks = v; tab.tasksLoaded = true })
    }
    Component.onDestruction: island.typing = false
    Timer { interval: 15000; running: true; repeat: true; onTriggered: tab.loadClaude() }
    Timer { interval: 600000; running: true; repeat: true; onTriggered: tab.loadDay() }
    Timer { interval: 1000; running: true; repeat: true; onTriggered: { tab.now = Date.now() / 1000; tab.syncPos() } }

    // ---------------- utilidades ----------------
    function dur(sec) {
        sec = Math.max(0, sec)
        const h = Math.floor(sec / 3600), mi = Math.floor(sec % 3600 / 60)
        return h >= 24 ? Math.floor(h / 24) + " d " + (h % 24) + " h" : (h > 0 ? h + " h " : "") + mi + " min"
    }
    function frac(w) {
        if (!w) return -1
        if (w.resetsAt && w.resetsAt < now) return 0
        return Math.max(0, Math.min(1, w.pct / 100))
    }
    function pctColor(p) { return p >= 0.85 ? island.cRed : p > 0.7 ? island.cOrange : island.cGreen }
    function launch(mode, path, sid, label) {
        island.backend("launchclaude " + mode + " '" + island.utf8b64(path || "") + "' " + (sid || ""), out => {
            let r = {}; try { r = JSON.parse(out) } catch (e) {}
            island.toast(r.ok ? label : "No encuentro ninguna terminal")
        })
        island.closeIsland()
    }
    // música: posición actual (la del reproductor + lo que ha pasado desde que se leyó)
    property real posNow: 0
    function syncPos() {
        if (!m) { posNow = 0; return }
        posNow = m.position + (m.status === "Playing" ? (Date.now() - island.mediaStamp) * 1000 : 0)
    }
    function fmtUs(us) {
        const s = Math.max(0, Math.floor(us / 1e6))
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }
    // tiempo
    function wIcon(c) {
        if (c === 0) return "weather-clear"
        if (c <= 2) return "weather-few-clouds"
        if (c === 3) return "weather-overcast"
        if (c === 45 || c === 48) return "weather-fog"
        if (c >= 51 && c <= 57) return "weather-showers-scattered"
        if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return "weather-showers"
        if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "weather-snow"
        if (c >= 95) return "weather-storm"
        return "weather-clouds"
    }
    function wText(c) {
        if (c === 0) return "Despejado"
        if (c === 1) return "Mayormente despejado"
        if (c === 2) return "Parcialmente nublado"
        if (c === 3) return "Nublado"
        if (c === 45 || c === 48) return "Niebla"
        if (c >= 51 && c <= 57) return "Llovizna"
        if ((c >= 61 && c <= 65) || c === 80 || c === 81) return "Lluvia"
        if (c === 66 || c === 67) return "Lluvia helada"
        if (c >= 71 && c <= 77 || c === 85 || c === 86) return "Nieve"
        if (c === 82) return "Chubascos fuertes"
        if (c >= 95) return "Tormenta"
        return "Variable"
    }
    readonly property var nextEvent: {
        if (!cal || !cal.events) return null
        for (const e of cal.events) if (e.end > now || e.allDay && e.end > now - 86400) return e
        return null
    }
    function eventWhen(e) {
        const s = new Date(e.start * 1000), t = new Date()
        const today0 = new Date(t.getFullYear(), t.getMonth(), t.getDate()).getTime() / 1000
        const day = e.start < today0 + 86400 ? "Hoy" : e.start < today0 + 2 * 86400 ? "Mañana"
                  : island.dayNames[s.getDay()].charAt(0).toUpperCase() + island.dayNames[s.getDay()].slice(1) + " " + s.getDate()
        return day + (e.allDay ? " · todo el día" : " · " + Qt.formatTime(s, "HH:mm"))
    }
    // tareas (mismo formato que la pestaña de Notas)
    function saveTasks() { if (tasksLoaded) island.saveStore("tasks", tasks) }
    function toggleTask(i) { const a = tasks.slice(); a[i] = { t: a[i].t, done: !a[i].done }; tasks = a; saveTasks() }
    function addTask(t) { t = t.trim(); if (!t) return; tasks = tasks.concat([{ t: t, done: false }]); saveTasks() }
    readonly property int pending: tasks.filter(x => !x.done).length
    // primero las pendientes y luego las hechas, sin perder el índice real
    readonly property var taskOrder: tasks.map((x, i) => i).sort((a, b) => (tasks[a].done - tasks[b].done) || (a - b))

    // ---------------- piezas ----------------
    component Card: Rectangle {
        id: card
        property string title
        property string glyph: ""
        property string icon: ""
        property string link: ""               // pestaña que abre «Abrir ›»
        default property alias body: inner.data
        readonly property Item content: inner
        radius: 18; color: island.cCard
        border.width: 1; border.color: island.cLine
        Row {
            x: 15; y: 12; spacing: 6; z: 2
            Kirigami.Icon { visible: card.icon !== ""; source: card.icon; width: 14; height: 14; isMask: true; color: island.cDim
                anchors.verticalCenter: parent.verticalCenter }
            Text { visible: card.glyph !== ""; text: card.glyph; color: island.cDim; font.pixelSize: 13; font.bold: true
                anchors.verticalCenter: parent.verticalCenter }
            Text { text: card.title; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter }
        }
        Text {
            visible: card.link !== ""; z: 2
            anchors.right: parent.right; anchors.rightMargin: 15; y: 12
            text: "Abrir  ›"; color: lma.containsMouse ? "white" : island.cDim; font.pixelSize: 12
            MouseArea { id: lma; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: island.openTab(island.tabIndex(card.link)) }
        }
        Item { id: inner; z: 1; x: 15; y: 36; width: parent.width - 30; height: parent.height - 36 - 14 }
    }

    component Ring: Item {
        id: ring
        property real frac: -1
        property color fill: island.accent
        property real thick: Math.max(6, width * 0.09)
        property real shown: Math.max(0, frac)
        Behavior on shown { NumberAnimation { duration: 800; easing.type: Easing.OutCubic } }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: island.cCard2; strokeWidth: ring.thick; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2
                    radiusX: ring.width / 2 - ring.thick / 2; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: ring.fill; strokeWidth: ring.thick; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2
                    radiusX: ring.width / 2 - ring.thick / 2; radiusY: radiusX; startAngle: -90; sweepAngle: 359.9 * ring.shown }
            }
        }
    }

    component Pill: Rectangle {
        id: pill
        property string label
        property string icon: ""
        property bool primary: false
        signal clicked()
        height: 32; radius: 16; width: pr.width + 26
        color: primary ? (pma.containsMouse ? Qt.lighter(island.accent, 1.15) : island.accent)
                       : (pma.containsMouse ? island.cCard2 : island.cCard)
        border.width: primary ? 0 : 1; border.color: island.cLine
        Behavior on color { ColorAnimation { duration: 120 } }
        Row { id: pr; anchors.centerIn: parent; spacing: 6
            Kirigami.Icon { visible: pill.icon !== ""; width: 15; height: 15; isMask: true; color: "white"; source: pill.icon
                anchors.verticalCenter: parent.verticalCenter }
            Text { text: pill.label; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter } }
        MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pill.clicked() }
    }

    // ---------------- distribución ----------------
    Row {
        anchors.fill: parent
        spacing: 12

        Column {
            id: colL
            width: (parent.width - 12) * 0.58; height: parent.height
            spacing: 12

            // ======== Claude ========
            Card {
                id: claudeCard
                width: parent.width; height: Math.round((parent.height - 12) * 0.55)
                glyph: "✺"; title: "Claude"; link: "ClaudeTab.qml"
                readonly property real ringS: Math.max(64, Math.min(content.height - 34, content.width * 0.2, 118))

                Row {
                    id: rings
                    spacing: 16
                    Repeater {
                        model: [
                            { t: "Bloque de 5 h", w: tab.l5, tok: tab.u ? tab.u.block.tokens : -1 },
                            { t: "Semana", w: tab.l7, tok: tab.u ? tab.u.week.tokens : -1 }
                        ]
                        Column {
                            id: rs
                            required property var modelData
                            readonly property real f: tab.frac(modelData.w)
                            spacing: 4
                            Ring {
                                width: claudeCard.ringS; height: width
                                frac: rs.f
                                fill: rs.f >= 0 ? tab.pctColor(rs.f) : island.accent
                                Column {
                                    anchors.centerIn: parent
                                    Text { anchors.horizontalCenter: parent.horizontalCenter
                                        text: rs.f >= 0 ? Math.round(rs.f * 100) + "%" : "—"
                                        color: rs.f >= 0 ? tab.pctColor(rs.f) : island.cDim
                                        font.pixelSize: Math.max(15, claudeCard.ringS * 0.24); font.weight: Font.Bold }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter
                                        text: rs.modelData.tok >= 0 ? island.fmtTok(rs.modelData.tok) : ""
                                        color: island.cDim; font.pixelSize: 10 }
                                }
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: rs.modelData.t
                                color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold }
                            Text { anchors.horizontalCenter: parent.horizontalCenter
                                text: !rs.modelData.w || !rs.modelData.w.resetsAt ? " "
                                      : rs.modelData.w.resetsAt < tab.now ? "reiniciado" : "reinicia en " + tab.dur(rs.modelData.w.resetsAt - tab.now)
                                color: island.cDim; font.pixelSize: 10 }
                        }
                    }
                }

                // estado, última conversación y botones
                Item {
                    anchors.left: rings.right; anchors.leftMargin: 20
                    anchors.right: parent.right; height: parent.height - claudeBtns.height - 10
                    Column {
                        width: parent.width; spacing: 4
                        Row {
                            spacing: 8
                            Rectangle { width: 10; height: 10; radius: 5; color: island.stateColor; anchors.verticalCenter: parent.verticalCenter
                                Behavior on color { ColorAnimation { duration: 350 } } }
                            Text { text: island.stateText + (island.claudeState === "working" && island.workSince > 0 ? "  " + island.elapsed() : "")
                                color: "white"; font.pixelSize: 20; font.weight: Font.Bold; font.features: { "tnum": 1 } }
                        }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: (island.sessionCount === 1 ? "1 sesión" : island.sessionCount + " sesiones")
                                  + (tab.u ? "  ·  hoy " + island.fmtTok(tab.u.today.tokens) + " tokens" : "")
                            color: island.cDim; font.pixelSize: 12
                        }
                        Item { width: 1; height: 6 }
                        Rectangle {
                            visible: !!(tab.d && tab.d.last)
                            width: parent.width; height: lastCol.height + 16; radius: 12
                            color: Qt.rgba(1, 1, 1, 0.04); border.width: 1; border.color: island.cLine
                            Column {
                                id: lastCol
                                x: 12; y: 8; width: parent.width - 24; spacing: 2
                                Text { text: "Última conversación" + (tab.d && tab.d.last ? "  ·  " + tab.d.last.name : "")
                                    color: island.cDim; font.pixelSize: 10; elide: Text.ElideRight; width: parent.width }
                                Text { text: tab.d && tab.d.last ? tab.d.last.text : ""; color: "white"; font.pixelSize: 12
                                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; width: parent.width }
                            }
                        }
                    }
                }
                Row {
                        id: claudeBtns
                        anchors.bottom: parent.bottom; anchors.right: parent.right
                        spacing: 8
                        Pill {
                            primary: true; icon: "media-playback-start-symbolic"; label: "Continuar"
                            visible: !!(tab.d && tab.d.last)
                            onClicked: tab.launch("resume", tab.d.last.project, tab.d.last.sessionId, "Abriendo: " + tab.d.last.text)
                        }
                        Pill { icon: "list-add-symbolic"; label: "Nueva sesión"; onClicked: tab.launch("new", "", "", "Nueva sesión de Claude") }
                }
            }

            // ======== Música ========
            Card {
                id: musicCard
                width: parent.width; height: parent.height - claudeCard.height - 12
                icon: "multimedia-player-symbolic"; title: tab.m ? (tab.m.status === "Playing" ? "Sonando" : "En pausa") : "Música"
                link: "MusicTab.qml"
                clip: true

                // la carátula, muy difuminada, de fondo
                Rectangle { id: bgMask; parent: musicCard; anchors.fill: parent; radius: musicCard.radius; visible: false; layer.enabled: true }
                Image {
                    parent: musicCard; z: 0
                    anchors.fill: parent
                    source: tab.m ? tab.m.art : ""
                    sourceSize: Qt.size(200, 200)
                    fillMode: Image.PreserveAspectCrop; asynchronous: true
                    visible: !!(tab.m && tab.m.art)
                    opacity: 0.55
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        autoPaddingEnabled: false
                        blurEnabled: true; blur: 1.0; blurMax: 48
                        saturation: 0.5; brightness: -0.15
                        maskEnabled: true; maskSource: bgMask
                    }
                }

                Rectangle { id: artMask; anchors.fill: art; radius: 12; visible: false; layer.enabled: true }
                Rectangle { visible: !!tab.m; anchors.fill: art; radius: 12; color: island.cCard2 }
                Image {
                    id: art
                    visible: !!tab.m
                    width: Math.min(parent.height, 132); height: width
                    anchors.verticalCenter: parent.verticalCenter
                    source: tab.m ? tab.m.art : ""
                    sourceSize: Qt.size(320, 320)
                    fillMode: Image.PreserveAspectCrop; asynchronous: true
                    layer.enabled: true
                    layer.effect: MultiEffect { maskEnabled: true; maskSource: artMask }
                }
                Column {
                    visible: !!tab.m
                    anchors.left: art.right; anchors.leftMargin: 16; anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Text { text: tab.m ? tab.m.title : ""; color: "white"; font.pixelSize: 17; font.weight: Font.Bold
                        elide: Text.ElideRight; width: parent.width }
                    Text { text: tab.m ? tab.m.artist : ""; color: "#c7c7cc"; font.pixelSize: 13
                        elide: Text.ElideRight; width: parent.width }
                    Item { width: 1; height: 6 }
                    Rectangle {
                        width: parent.width; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.15)
                        Rectangle { height: parent.height; radius: 2; color: "white"
                            width: tab.m && tab.m.length > 0 ? parent.width * Math.min(1, tab.posNow / tab.m.length) : 0 }
                    }
                    Item {
                        width: parent.width; height: 14
                        Text { text: tab.fmtUs(tab.posNow); color: island.cDim; font.pixelSize: 10; font.features: { "tnum": 1 } }
                        Text { anchors.right: parent.right; text: tab.m ? tab.fmtUs(tab.m.length) : ""; color: island.cDim; font.pixelSize: 10
                            font.features: { "tnum": 1 } }
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 18
                        IconBtn { size: 20; round: true; icon: "media-skip-backward-symbolic"; onClicked: island.player("previous") }
                        IconBtn { size: 26; round: true
                            icon: tab.m && tab.m.status === "Playing" ? "media-playback-pause-symbolic" : "media-playback-start-symbolic"
                            onClicked: island.player("play-pause") }
                        IconBtn { size: 20; round: true; icon: "media-skip-forward-symbolic"; onClicked: island.player("next") }
                    }
                }
                Column {
                    visible: !tab.m
                    anchors.centerIn: parent; spacing: 6
                    Kirigami.Icon { anchors.horizontalCenter: parent.horizontalCenter; width: 30; height: 30; isMask: true
                        color: island.cDim; source: "folder-music-symbolic" }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "No suena nada"; color: island.cDim; font.pixelSize: 13 }
                }
            }
        }

        Column {
            width: parent.width - colL.width - 12; height: parent.height
            spacing: 12

            // ======== Hoy ========
            Card {
                id: dayCard
                width: parent.width; height: Math.round(Math.min(190, (parent.height - 12) * 0.42))
                icon: "view-calendar-symbolic"; title: tab.weather ? "Hoy en " + tab.weather.name : "Hoy"
                link: "HoyTab.qml"
                Row {
                    visible: !!tab.weather
                    spacing: 12
                    Kirigami.Icon { width: 46; height: 46; source: tab.weather ? tab.wIcon(tab.weather.code) : ""
                        anchors.verticalCenter: parent.verticalCenter }
                    Text { text: tab.weather ? Math.round(tab.weather.temp) + "°" : ""; color: "white"; font.pixelSize: 36; font.weight: Font.Bold
                        anchors.verticalCenter: parent.verticalCenter }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text { text: tab.weather ? tab.wText(tab.weather.code) : ""; color: "white"; font.pixelSize: 13 }
                        Text { text: tab.weather && tab.weather.days && tab.weather.days.length
                                     ? "máx " + Math.round(tab.weather.days[0].max) + "° · mín " + Math.round(tab.weather.days[0].min) + "°" : ""
                            color: island.cDim; font.pixelSize: 11 }
                    }
                }
                Text {
                    visible: !tab.weather
                    text: island.cfg.city ? "Cargando el tiempo…" : "Pon tu ciudad en la pestaña Hoy"
                    color: island.cDim; font.pixelSize: 12
                }
                // próximo evento del calendario
                Rectangle {
                    anchors.bottom: parent.bottom; width: parent.width
                    height: 40; radius: 12
                    visible: dayCard.content.height > 96
                    color: Qt.rgba(1, 1, 1, 0.04); border.width: 1; border.color: island.cLine
                    Rectangle { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 3; height: 24; radius: 1.5; color: island.accent }
                    Column {
                        x: 22; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 32
                        Text { width: parent.width; elide: Text.ElideRight; color: "white"; font.pixelSize: 12
                            text: tab.nextEvent ? tab.nextEvent.summary : island.cfg.ics ? "Sin eventos próximos" : "Sin calendario conectado" }
                        Text { visible: !!tab.nextEvent; width: parent.width; elide: Text.ElideRight; color: island.cDim; font.pixelSize: 10
                            text: tab.nextEvent ? tab.eventWhen(tab.nextEvent) + (tab.nextEvent.location ? " · " + tab.nextEvent.location : "") : "" }
                    }
                }
            }

            // ======== Tareas ========
            Card {
                id: tasksCard
                width: parent.width; height: parent.height - dayCard.height - 12
                icon: "checkbox-symbolic"
                title: "Tareas" + (tab.pending > 0 ? " · " + tab.pending + " pendientes" : "")
                link: "NotesTab.qml"

                ListView {
                    id: taskList
                    width: parent.width; height: parent.height - addBox.height - 8
                    clip: true; spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    model: tab.taskOrder
                    QC.ScrollBar.vertical: QC.ScrollBar { width: 4 }
                    delegate: Item {
                        id: trow
                        required property int modelData
                        readonly property var task: tab.tasks[modelData] || ({ t: "", done: false })
                        width: ListView.view.width; height: 30
                        Rectangle { anchors.fill: parent; radius: 8; color: tma.containsMouse ? Qt.rgba(1, 1, 1, 0.05) : "transparent" }
                        Rectangle {
                            id: check
                            x: 4; anchors.verticalCenter: parent.verticalCenter
                            width: 18; height: 18; radius: 9
                            color: trow.task.done ? island.accent : "transparent"
                            border.width: trow.task.done ? 0 : 1.5; border.color: island.cDim
                            Behavior on color { ColorAnimation { duration: 150 } }
                            Text { anchors.centerIn: parent; visible: trow.task.done; text: "✓"; color: "white"; font.pixelSize: 11; font.bold: true }
                        }
                        Text {
                            anchors.left: check.right; anchors.leftMargin: 10; anchors.right: parent.right; anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            text: trow.task.t; elide: Text.ElideRight
                            color: trow.task.done ? island.cDim : "white"; font.pixelSize: 13
                            font.strikeout: trow.task.done
                        }
                        MouseArea { id: tma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: tab.toggleTask(trow.modelData) }
                    }
                    Text { visible: taskList.count === 0; anchors.centerIn: parent
                        text: tab.tasksLoaded ? "Nada pendiente" : "…"; color: island.cDim; font.pixelSize: 12 }
                }
                // añadir una tarea sin salir de Inicio
                Rectangle {
                    id: addBox
                    anchors.bottom: parent.bottom; width: parent.width; height: 34; radius: 11
                    color: Qt.rgba(1, 1, 1, 0.05)
                    border.width: 1; border.color: addIn.activeFocus ? Qt.rgba(island.accent.r, island.accent.g, island.accent.b, 0.6) : island.cLine
                    Kirigami.Icon { x: 10; anchors.verticalCenter: parent.verticalCenter; width: 14; height: 14; isMask: true
                        color: island.cDim; source: "list-add-symbolic" }
                    TextInput {
                        id: addIn
                        x: 32; width: parent.width - 42; anchors.verticalCenter: parent.verticalCenter
                        color: "white"; font.pixelSize: 13; selectByMouse: true; clip: true
                        selectionColor: island.accent
                        onActiveFocusChanged: island.typing = activeFocus
                        Keys.onReturnPressed: { tab.addTask(text); text = "" }
                        Keys.onEnterPressed: { tab.addTask(text); text = "" }
                        Keys.onEscapePressed: { text = ""; focus = false }
                        Text { visible: addIn.text === ""; text: "Añadir tarea…"; color: island.cDim; font.pixelSize: 13 }
                    }
                }
            }
        }
    }
}
