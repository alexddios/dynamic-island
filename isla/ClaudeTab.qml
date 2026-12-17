import QtQuick
import QtQuick.Controls.Basic as QC
import org.kde.kirigami as Kirigami

// Claude: qué está pasando ahora, a qué ritmo gastas los límites y las conversaciones para retomarlas
Item {
    id: tab
    property var island
    property var d: null
    readonly property var u: d ? d.usage : null
    readonly property var lim: d ? d.limits : null
    property real now: Date.now() / 1000
    property string heatInfo: ""                 // lo que dice el mapa de actividad al pasar el ratón

    function load() { island.backend("claude", out => { try { tab.d = JSON.parse(out) } catch (e) {} }) }
    Component.onCompleted: load()
    Timer { interval: 6000; running: true; repeat: true; onTriggered: tab.load() }
    Timer { interval: 1000; running: true; repeat: true; onTriggered: tab.now = Date.now() / 1000 }

    // ---------------- utilidades ----------------
    function ago(sec) {
        const s = Math.max(0, tab.now - sec)
        if (s < 60) return "ahora"
        if (s < 3600) return "hace " + Math.floor(s / 60) + " min"
        if (s < 86400) return "hace " + Math.floor(s / 3600) + " h"
        return "hace " + Math.floor(s / 86400) + " d"
    }
    function dur(sec) {
        sec = Math.max(0, sec)
        const h = Math.floor(sec / 3600), m = Math.floor(sec % 3600 / 60)
        return h >= 24 ? Math.floor(h / 24) + " d " + (h % 24) + " h" : (h > 0 ? h + " h " : "") + m + " min"
    }
    function hhmm(sec) { return Qt.formatTime(new Date(sec * 1000), "HH:mm") }
    // «a las 23:10», «mañana a las 9:00» o «el sábado a las 14:00»
    function whenTs(sec) {
        const t = new Date(sec * 1000), n = new Date()
        if (t.toDateString() === n.toDateString()) return "a las " + hhmm(sec)
        if (new Date(n.getTime() + 86400000).toDateString() === t.toDateString()) return "mañana a las " + hhmm(sec)
        return "el " + island.dayNames[t.getDay()] + " a las " + hhmm(sec)
    }
    function short(p) { return (p || "").replace(/^\/home\/[^/]+/, "~") }
    function pctColor(p) { return p >= 85 ? island.cRed : p > 70 ? island.cOrange : island.cGreen }
    // abrir una conversación en una terminal (sin tener que abrir la consola a mano)
    function launch(mode, path, sid, label) {
        island.backend("launchclaude " + mode + " '" + island.utf8b64(path || "") + "' " + (sid || ""), out => {
            let r = {}; try { r = JSON.parse(out) } catch (e) {}
            island.toast(r.ok ? label : "No encuentro ninguna terminal")
        })
        island.closeIsland()
    }
    // color fijo para cada proyecto (sale de su nombre)
    readonly property var projPalette: ["#0a84ff", "#30d158", "#ff9f0a", "#bf5af2", "#ff375f", "#64d2ff", "#ffd60a", "#5e5ce6"]
    function projColor(name) {
        let h = 0
        for (let i = 0; i < name.length; i++) h = (h * 31 + name.charCodeAt(i)) >>> 0
        return projPalette[h % projPalette.length]
    }

    // ---------------- sesiones abiertas ----------------
    function waiting(s) { return !!s.waitingFor || s.status === "waiting" }
    function rank(s) { return waiting(s) ? 0 : s.status === "busy" ? 1 : 2 }
    readonly property var sessions: d ? d.sessions.slice().sort((a, b) => rank(a) - rank(b) || b.updatedAt - a.updatedAt) : []
    readonly property var focusS: sessions.length ? sessions[0] : null
    function sState(s) { return waiting(s) ? "te espera" : s.status === "busy" ? "trabajando" : "en reposo" }
    function sColor(s) { return waiting(s) ? island.cBlue : s.status === "busy" ? island.cOrange : island.cGreen }

    // ---------------- ritmo de uso ----------------
    // Para cada límite: % usado, cuánto ha pasado de la ventana y, a este ritmo, si llegarás al 100 % y cuándo.
    // Claude Code no siempre dice cuándo se reinicia. Para el bloque de 5 h se estima (empieza con tu primer mensaje:
    // por eso la «~»); para la semana no hay forma fiable, así que sin dato oficial solo se enseña el %.
    function pace(kind) {
        const L = lim ? (kind === "5h" ? lim.fiveHour : lim.sevenDay) : null
        const span = kind === "5h" ? 5 * 3600 : 7 * 86400
        let end = 0, exact = false
        if (L && L.resetsAt) { end = L.resetsAt; exact = true }
        else if (u && kind === "5h" && u.block.end > now) end = u.block.end
        const start = end - span
        const tf = end > 0 ? Math.max(0, Math.min(1, (now - start) / span)) : -1
        const pct = L ? (L.resetsAt && L.resetsAt < now ? 0 : L.pct) : -1
        const tokens = u ? (kind === "5h" ? u.block.tokens : u.week.tokens) : -1
        const msgs = u ? (kind === "5h" ? u.block.msgs : u.week.msgs) : 0
        let note = "", warn = false
        if (pct < 0) note = tokens >= 0 ? island.fmtTok(tokens) + " tokens · " + msgs + " mensajes (sin % oficial)" : ""
        else if (pct >= 100) { note = "Límite alcanzado" + (end > 0 ? " · vuelve " + whenTs(end) : ""); warn = true }
        else if (end <= 0) note = "Claude Code no dice cuándo se reinicia"
        else if (tf > 0.03 && pct > 0) {
            const hit = start + 100 * (now - start) / pct          // cuándo se llega al 100 % a este ritmo
            if (end > 0 && hit < end) { note = "A este ritmo llegas al 100 % " + whenTs(hit); warn = true }
            else note = "Vas bien: a este ritmo acabarás en torno al " + Math.round(pct / tf) + " %"
        } else note = pct > 0 ? "Ventana recién empezada" : "Sin gastar todavía"
        const reset = end > 0 ? (exact ? "" : "~") + hhmm(end) + (kind === "7d" ? " del " + island.dayNames[new Date(end * 1000).getDay()] : "")
                                + " · en " + dur(end - now) : ""
        return { pct: pct, tf: tf, note: note, warn: warn, reset: reset, tokens: tokens }
    }
    readonly property var p5: pace("5h")
    readonly property var p7: pace("7d")

    // ---------------- piezas ----------------
    component Card: Rectangle {
        id: card
        property string title
        property string hint: ""
        default property alias body: cardIn.data
        readonly property Item content: cardIn
        radius: 18; color: island.cCard
        border.width: 1; border.color: island.cLine
        Text { x: 15; y: 12; text: card.title; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
        Text { anchors.right: parent.right; anchors.rightMargin: 15; y: 13; text: card.hint; color: island.cDim; font.pixelSize: 11
            width: Math.min(implicitWidth, card.width * 0.6); elide: Text.ElideLeft; horizontalAlignment: Text.AlignRight }
        Item { id: cardIn; x: 15; y: 36; width: parent.width - 30; height: parent.height - 36 - 13 }
    }

    component Pill: Rectangle {
        id: pill
        property string label
        property string icon: ""
        property bool primary: false
        property string tip: ""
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
        MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: pill.clicked()
            QC.ToolTip.visible: containsMouse && pill.tip !== ""; QC.ToolTip.text: pill.tip; QC.ToolTip.delay: 400 }
    }

    // una fila del ritmo: nombre, %, barra con la marca de «cuánto tiempo ha pasado» y la previsión
    component PaceRow: Item {
        id: pr5
        property string label
        property var p
        height: 64
        Text { text: pr5.label; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold }
        Text { anchors.right: parent.right; y: -4
            text: pr5.p.pct >= 0 ? Math.round(pr5.p.pct) + " %" : "—"
            color: pr5.p.pct >= 0 ? tab.pctColor(pr5.p.pct) : island.cDim
            font.pixelSize: 22; font.weight: Font.Bold; font.features: { "tnum": 1 } }
        Rectangle {
            id: track
            y: 24; width: parent.width; height: 10; radius: 5
            color: Qt.rgba(1, 1, 1, 0.08)
            Rectangle {
                height: parent.height; radius: 5
                width: pr5.p.pct >= 0 ? parent.width * Math.min(1, pr5.p.pct / 100) : 0
                color: tab.pctColor(pr5.p.pct)
                Behavior on width { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
            }
            // marca de tiempo: si la barra la pasa, vas más rápido de lo que da la ventana
            Rectangle {
                visible: pr5.p.tf >= 0
                x: parent.width * pr5.p.tf - 1; y: -4
                width: 2; height: parent.height + 8; radius: 1
                color: "white"; opacity: 0.85
            }
        }
        Text {
            y: 40; width: parent.width - resetTxt.width - 10
            text: pr5.p.note; elide: Text.ElideRight
            color: pr5.p.warn ? island.cOrange : island.cDim; font.pixelSize: 11
        }
        Text { id: resetTxt; anchors.right: parent.right; y: 40; text: pr5.p.reset; color: island.cDim; font.pixelSize: 11 }
    }

    // ---------------- distribución ----------------
    Column {
        anchors.fill: parent
        spacing: 10

        Row {
            id: topRow
            width: parent.width; height: Math.round(Math.max(176, Math.min(220, parent.height * 0.38)))
            spacing: 10

            // ======== Ahora ========
            Card {
                id: nowCard
                width: (parent.width - 10) * 0.5; height: parent.height
                title: "Ahora"
                hint: tab.focusS ? tab.short(tab.focusS.cwd) : ""
                readonly property bool showNums: !waitBox.visible && tab.sessions.length <= 2 && !!tab.u
                readonly property bool bigNums: (otherList.height > 0 ? otherList.y + otherList.height : 46) + 48 <= nowBtns.y

                Text {
                    id: bigGlyph
                    text: island.claudeState === "done" ? "✓" : "✺"
                    color: island.stateColor; font.pixelSize: 40; font.weight: Font.Bold
                    Behavior on color { ColorAnimation { duration: 350 } }
                    RotationAnimation on rotation { id: bigSpin; running: false; from: 0; to: 360; duration: 1100; easing.type: Easing.InOutCubic }
                    Timer { running: island.claudeState === "working"; interval: 2600; repeat: true; triggeredOnStart: true; onTriggered: bigSpin.restart() }
                }
                Column {
                    anchors.left: bigGlyph.right; anchors.leftMargin: 14; anchors.right: parent.right
                    y: 2; spacing: 1
                    Text {
                        text: island.stateText + (island.claudeState === "working" && island.workSince > 0 ? "  " + island.elapsed() : "")
                        color: "white"; font.pixelSize: 22; font.weight: Font.Bold; font.features: { "tnum": 1 }
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight
                        text: tab.focusS ? tab.focusS.name : "Ninguna sesión abierta"
                        color: "#c7c7cc"; font.pixelSize: 13
                    }
                }
                // lo que está esperando (permiso, pregunta…)
                Rectangle {
                    id: waitBox
                    visible: !!(tab.focusS && tab.focusS.waitingFor)
                    y: 56; width: parent.width; height: visible ? 30 : 0; radius: 10
                    color: Qt.rgba(island.cBlue.r, island.cBlue.g, island.cBlue.b, 0.16)
                    border.width: 1; border.color: Qt.rgba(island.cBlue.r, island.cBlue.g, island.cBlue.b, 0.4)
                    Text { x: 10; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 20; elide: Text.ElideRight
                        text: "Necesita: " + (tab.focusS ? tab.focusS.waitingFor : ""); color: "white"; font.pixelSize: 12 }
                }
                // el resto de sesiones abiertas
                Column {
                    id: otherList
                    y: waitBox.visible ? 92 : 58
                    width: parent.width; spacing: 2
                    Repeater {
                        model: tab.sessions.slice(1, 3)
                        Row {
                            required property var modelData
                            spacing: 8; width: parent.width
                            Rectangle { width: 7; height: 7; radius: 3.5; color: tab.sColor(modelData); anchors.verticalCenter: parent.verticalCenter }
                            Text { text: modelData.name + "  ·  " + tab.sState(modelData) + "  ·  " + tab.ago(modelData.updatedAt / 1000)
                                color: island.cDim; font.pixelSize: 11; elide: Text.ElideRight; width: parent.width - 15 }
                        }
                    }
                }
                // los números de hoy (si queda sitio); si las otras sesiones ocupan el hueco, en una sola línea
                Text {
                    visible: nowCard.showNums && !nowCard.bigNums
                    anchors.bottom: nowBtns.top; anchors.bottomMargin: 8
                    width: parent.width; elide: Text.ElideRight
                    text: tab.u ? island.fmtTok(tab.u.today.tokens) + " tokens hoy  ·  " + tab.u.today.msgs + " mensajes  ·  "
                                  + tab.sessions.length + (tab.sessions.length === 1 ? " sesión abierta" : " sesiones abiertas") : ""
                    color: "white"; font.pixelSize: 11; font.weight: Font.DemiBold
                }
                Row {
                    visible: nowCard.showNums && nowCard.bigNums
                    anchors.bottom: nowBtns.top; anchors.bottomMargin: 12
                    spacing: 22
                    Repeater {
                        model: tab.u ? [
                            { v: island.fmtTok(tab.u.today.tokens), t: "tokens hoy" },
                            { v: String(tab.u.today.msgs), t: "mensajes hoy" },
                            { v: String(tab.sessions.length), t: tab.sessions.length === 1 ? "sesión abierta" : "sesiones abiertas" }
                        ] : []
                        Column {
                            required property var modelData
                            Text { text: modelData.v; color: "white"; font.pixelSize: 18; font.weight: Font.Bold; font.features: { "tnum": 1 } }
                            Text { text: modelData.t; color: island.cDim; font.pixelSize: 10 }
                        }
                    }
                }
                Row {
                    id: nowBtns
                    anchors.bottom: parent.bottom
                    spacing: 8
                    Pill { primary: true; icon: "list-add-symbolic"; label: "Nueva sesión"
                        onClicked: tab.launch("new", "", "", "Nueva sesión de Claude") }
                    Pill {
                        visible: !!(tab.d && tab.d.last)
                        icon: "document-open-recent-symbolic"; label: "Retomar la última"
                        tip: tab.d && tab.d.last ? tab.d.last.name + " · " + tab.d.last.text : ""
                        onClicked: tab.launch("resume", tab.d.last.project, tab.d.last.sessionId, "Abriendo: " + tab.d.last.text)
                    }
                }
            }

            // ======== Ritmo ========
            Card {
                width: parent.width - nowCard.width - 10; height: parent.height
                title: "Ritmo de uso"
                hint: tab.lim && tab.lim.model ? tab.lim.model : (tab.d && tab.d.model ? tab.d.model : "")
                Column {
                    width: parent.width; spacing: 6
                    PaceRow { width: parent.width; label: "Bloque de 5 h"; p: tab.p5 }
                    PaceRow { width: parent.width; label: "Semana"; p: tab.p7 }
                }
            }
        }

        Row {
            width: parent.width; height: parent.height - topRow.height - foot.height - 20
            spacing: 10

            // ======== Conversaciones ========
            Card {
                id: convCard
                width: (parent.width - 10) * 0.55; height: parent.height
                title: "Conversaciones"
                hint: "clic: retomarla tal cual"
                ListView {
                    id: convList
                    anchors.fill: parent
                    clip: true; spacing: 2
                    // La rueda y el panel táctil los lleva el WheelHandler (como en la bandeja): así se desplaza
                    // aunque el ratón esté encima de una fila, que tiene su propia zona de clic.
                    interactive: false
                    model: tab.d && tab.d.convs ? tab.d.convs : []
                    function scrollBy(dy) {
                        contentY = Math.max(originY, Math.min(originY + Math.max(0, contentHeight - height), contentY - dy))
                    }
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => convList.scrollBy(event.pixelDelta.y !== 0 ? event.pixelDelta.y : event.angleDelta.y * 0.6)
                    }
                    // barra siempre visible cuando hay más de las que caben (y se puede arrastrar)
                    QC.ScrollBar.vertical: QC.ScrollBar {
                        width: 6
                        policy: convList.contentHeight > convList.height ? QC.ScrollBar.AlwaysOn : QC.ScrollBar.AlwaysOff
                    }
                    delegate: Item {
                        id: conv
                        required property var modelData
                        readonly property color pc: tab.projColor(modelData.name)
                        width: ListView.view.width - 10; height: 48
                        Rectangle { anchors.fill: parent; radius: 12
                            color: cvma.containsMouse && !conv.modelData.live ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                            Behavior on color { ColorAnimation { duration: 110 } } }
                        // inicial del proyecto, con su color
                        Rectangle {
                            x: 6; anchors.verticalCenter: parent.verticalCenter
                            width: 32; height: 32; radius: 10
                            color: Qt.rgba(conv.pc.r, conv.pc.g, conv.pc.b, 0.2)
                            border.width: 1; border.color: Qt.rgba(conv.pc.r, conv.pc.g, conv.pc.b, 0.45)
                            Text { anchors.centerIn: parent; text: conv.modelData.name === "~" ? "~" : conv.modelData.name.charAt(0).toUpperCase()
                                color: conv.pc; font.pixelSize: 15; font.weight: Font.Bold }
                        }
                        Column {
                            x: 50; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 50 - tagBox.width - 12
                            spacing: 2
                            Text { width: parent.width; elide: Text.ElideRight; text: conv.modelData.first
                                color: "white"; font.pixelSize: 13 }
                            Text { width: parent.width; elide: Text.ElideRight
                                text: conv.modelData.name + "  ·  " + conv.modelData.count + (conv.modelData.count === 1 ? " mensaje" : " mensajes")
                                      + "  ·  " + tab.ago(conv.modelData.ts)
                                color: island.cDim; font.pixelSize: 11 }
                        }
                        Item {
                            id: tagBox
                            anchors.right: parent.right; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                            width: conv.modelData.live ? liveTag.width : 22; height: 22
                            Rectangle {
                                id: liveTag
                                visible: conv.modelData.live
                                height: 20; width: liveTxt.width + 16; radius: 10
                                color: Qt.rgba(island.cGreen.r, island.cGreen.g, island.cGreen.b, 0.18)
                                Text { id: liveTxt; anchors.centerIn: parent; text: "abierta"; color: island.cGreen; font.pixelSize: 10; font.weight: Font.DemiBold }
                            }
                            Kirigami.Icon {
                                visible: !conv.modelData.live && cvma.containsMouse
                                anchors.centerIn: parent; width: 16; height: 16; isMask: true; color: "white"
                                source: "media-playback-start-symbolic"
                            }
                        }
                        MouseArea {
                            id: cvma
                            anchors.fill: parent; hoverEnabled: true
                            cursorShape: conv.modelData.live ? Qt.ArrowCursor : Qt.PointingHandCursor
                            onClicked: {
                                if (conv.modelData.live) island.toast("Esa conversación ya está abierta")
                                else tab.launch("resume", conv.modelData.project, conv.modelData.sessionId, "Retomando: " + conv.modelData.first)
                            }
                            QC.ToolTip.visible: containsMouse && conv.modelData.text !== conv.modelData.first
                            QC.ToolTip.text: "Último mensaje: " + conv.modelData.text
                            QC.ToolTip.delay: 600
                        }
                    }
                    Text { visible: convList.count === 0; anchors.centerIn: parent
                        text: tab.d ? "Todavía no hay conversaciones" : "…"; color: island.cDim; font.pixelSize: 12 }
                }
            }

            Column {
                width: parent.width - convCard.width - 10; height: parent.height
                spacing: 10

                // ======== Actividad: días × horas ========
                Card {
                    id: heatCard
                    width: parent.width; height: Math.round((parent.height - 10) * 0.6)
                    title: "Actividad · 7 días"
                    hint: tab.heatInfo !== "" ? tab.heatInfo : tab.u ? "hoy " + island.fmtTok(tab.u.today.tokens) + " tokens" : ""
                    readonly property var heat: tab.u && tab.u.heat ? tab.u.heat : []
                    readonly property real maxV: heat.length ? Math.max(1, ...heat.map(r => Math.max(...r))) : 1
                    readonly property real labW: 16
                    readonly property real totW: 38
                    readonly property real gap: 2
                    readonly property real cellW: (content.width - labW - totW - 6 - 23 * gap) / 24
                    readonly property real cellH: Math.max(6, Math.min(18, (content.height - 16) / 7 - gap))
                    Column {
                        spacing: heatCard.gap
                        Repeater {
                            model: heatCard.heat.length
                            Row {
                                id: hrow
                                required property int index
                                readonly property var dayTs: tab.u && tab.u.days ? tab.u.days[index].ts : 0
                                readonly property bool today: index === heatCard.heat.length - 1
                                spacing: heatCard.gap
                                Text { width: heatCard.labW; height: heatCard.cellH; verticalAlignment: Text.AlignVCenter
                                    text: ["D", "L", "M", "X", "J", "V", "S"][new Date(hrow.dayTs * 1000).getDay()]
                                    color: hrow.today ? "white" : island.cDim; font.pixelSize: 10; font.weight: hrow.today ? Font.Bold : Font.Normal }
                                Repeater {
                                    model: 24
                                    Rectangle {
                                        id: cell
                                        required property int index
                                        readonly property real v: heatCard.heat[hrow.index][index]
                                        width: heatCard.cellW; height: heatCard.cellH; radius: 3
                                        color: v <= 0 ? Qt.rgba(1, 1, 1, 0.05)
                                             : Qt.rgba(island.accent.r, island.accent.g, island.accent.b, 0.2 + 0.8 * Math.sqrt(v / heatCard.maxV))
                                        border.width: hma.containsMouse ? 1 : 0; border.color: "white"
                                        MouseArea {
                                            id: hma; anchors.fill: parent; hoverEnabled: true
                                            onContainsMouseChanged: tab.heatInfo = containsMouse
                                                ? island.dayNames[new Date(hrow.dayTs * 1000).getDay()] + " " + cell.index + ":00 · "
                                                  + (cell.v > 0 ? island.fmtTok(cell.v) + " tokens" : "nada")
                                                : ""
                                        }
                                    }
                                }
                                Text { width: heatCard.totW; height: heatCard.cellH; horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                                    text: island.fmtTok(heatCard.heat[hrow.index].reduce((a, b) => a + b, 0))
                                    color: hrow.today ? "white" : island.cDim; font.pixelSize: 10 }
                            }
                        }
                        // horas
                        Item {
                            width: heatCard.content.width; height: 12
                            Repeater {
                                model: [0, 6, 12, 18]
                                Text {
                                    required property int modelData
                                    x: heatCard.labW + heatCard.gap + modelData * (heatCard.cellW + heatCard.gap)
                                    text: modelData + " h"; color: island.cDim; font.pixelSize: 9
                                }
                            }
                        }
                    }
                }

                // ======== Proyectos ========
                Card {
                    width: parent.width; height: parent.height - heatCard.height - 10
                    title: "Proyectos"
                    hint: "clic: continuar · derecho: nueva"
                    Flickable {
                        width: parent.width
                        height: Math.max(28, Math.floor((parent.height + 6) / 34) * 34 - 6)      // solo filas enteras
                        clip: true; contentHeight: chipFlow.height
                        boundsBehavior: Flickable.StopAtBounds
                        Flow {
                            id: chipFlow
                            width: parent.width; spacing: 6
                            Repeater {
                                model: tab.d ? tab.d.projects : []
                                Rectangle {
                                    id: chip
                                    required property var modelData
                                    readonly property color pc: tab.projColor(modelData.name)
                                    height: 28; radius: 14; width: chipIn.width + 22
                                    color: chma.containsMouse ? Qt.rgba(pc.r, pc.g, pc.b, 0.32) : Qt.rgba(pc.r, pc.g, pc.b, 0.16)
                                    border.width: 1; border.color: Qt.rgba(pc.r, pc.g, pc.b, 0.4)
                                    Behavior on color { ColorAnimation { duration: 110 } }
                                    Row { id: chipIn; anchors.centerIn: parent; spacing: 6
                                        Kirigami.Icon { width: 13; height: 13; isMask: true; color: "white"; anchors.verticalCenter: parent.verticalCenter
                                            source: chip.modelData.home ? "go-home-symbolic" : "folder-symbolic" }
                                        Text { text: chip.modelData.name; color: "white"; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter
                                            elide: Text.ElideRight; width: Math.min(implicitWidth, 150) } }
                                    MouseArea {
                                        id: chma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: mouse => mouse.button === Qt.RightButton
                                            ? tab.launch("new", chip.modelData.path, "", "Nueva sesión en " + chip.modelData.name)
                                            : tab.launch("continue", chip.modelData.path, "", "Continuando en " + chip.modelData.name)
                                        QC.ToolTip.visible: containsMouse; QC.ToolTip.delay: 600
                                        QC.ToolTip.text: tab.short(chip.modelData.path) + " · " + tab.ago(chip.modelData.ts)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // pie: si faltan los usos oficiales, dice por qué (y ofrece repararlo); si no, los datos del día
        Item {
            id: foot
            width: parent.width; height: 20
            readonly property string st: tab.d && tab.d.diag ? tab.d.diag.state : "ok"
            readonly property bool warn: st !== "ok"
            readonly property string msg: ({
                "nostatusline": "Usos oficiales: la statusline de Claude Code no está configurada.",
                "otherstatusline": "Usos oficiales: ya tienes otra statusline en Claude Code; no la he tocado (ver README).",
                "never": "Usos oficiales: Claude Code aún no ha ejecutado la statusline. Reinícialo y envía un mensaje.",
                "norate": "Usos oficiales: Claude Code no envía los límites. Inicia sesión con tu suscripción (/login) y envía un mensaje.",
                "unknown": "Usos oficiales: hay datos pero no los reconozco. Ejecuta ~/mi-escritorio/check.sh."
            })[st] || ""
            property bool fixed: false

            Text {
                visible: !foot.warn
                anchors.fill: parent; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter
                color: island.cDim; font.pixelSize: 11
                text: !tab.u ? "" : "Caché leída (7 d): " + island.fmtTok(tab.u.cacheReadWeek)
                      + (tab.d.topProject ? "   ·   Proyecto más activo de la semana: " + tab.d.topProject : "")
                      + "   ·   Modelo: " + (tab.lim && tab.lim.model ? tab.lim.model : tab.d.model || "—")
            }
            Text {
                visible: foot.warn
                anchors.left: parent.left; anchors.right: fixBtn.visible ? fixBtn.left : parent.right; anchors.rightMargin: 8
                height: parent.height; elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter
                color: island.cOrange; font.pixelSize: 11
                text: foot.fixed ? "Configurada. Reinicia Claude Code y envía un mensaje; en unos segundos saldrán los usos." : "⚠ " + foot.msg
            }
            Rectangle {
                id: fixBtn
                visible: foot.warn && foot.st === "nostatusline" && !foot.fixed
                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                height: 20; width: fixTxt.width + 20; radius: 10
                color: fma.containsMouse ? island.cOrange : "#7a4a00"
                Text { id: fixTxt; anchors.centerIn: parent; text: "Configurar"; color: "white"; font.pixelSize: 11; font.weight: Font.DemiBold }
                MouseArea { id: fma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: island.backend("fixstatusline", out => {
                        let r = {}; try { r = JSON.parse(out) } catch (e) {}
                        if (r.ok) { foot.fixed = true; island.toast("Statusline configurada") }
                        else island.toast(r.error === "other" ? "Ya hay otra statusline; no la toco" : "No pude escribir settings.json")
                    }) }
            }
        }
    }
}
