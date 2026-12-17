import QtQuick
import QtQuick.Shapes
import QtQuick.Controls.Basic as QC
import org.kde.kirigami as Kirigami

Item {
    id: tab
    property var island
    property var d: null
    readonly property var u: d ? d.usage : null
    readonly property var days: u && u.days ? u.days : []
    property real now: Date.now() / 1000

    function load() { island.backend("claude", out => { try { tab.d = JSON.parse(out) } catch (e) {} }) }
    Component.onCompleted: load()
    Timer { interval: 6000; running: true; repeat: true; onTriggered: tab.load() }
    Timer { interval: 1000; running: true; repeat: true; onTriggered: tab.now = Date.now() / 1000 }

    function ago(sec) {
        const s = Math.max(0, tab.now - sec)
        if (s < 60) return "ahora"
        if (s < 3600) return Math.floor(s / 60) + " min"
        if (s < 86400) return Math.floor(s / 3600) + " h"
        return Math.floor(s / 86400) + " d"
    }
    function dur(sec) {
        sec = Math.max(0, sec)
        const h = Math.floor(sec / 3600), m = Math.floor(sec % 3600 / 60)
        return h >= 24 ? Math.floor(h / 24) + " d " + (h % 24) + " h" : (h > 0 ? h + " h " : "") + m + " min"
    }
    // abrir una conversación en una terminal (sin tener que abrir la consola a mano)
    function launch(mode, path, sid, label) {
        island.backend("launchclaude " + mode + " '" + island.utf8b64(path || "") + "' " + (sid || ""), out => {
            let r = {}; try { r = JSON.parse(out) } catch (e) {}
            island.toast(r.ok ? label : "No encuentro ninguna terminal")
        })
        island.closeIsland()
    }
    function pctColor(p) { return p >= 0.85 ? island.cRed : p > 0.7 ? island.cOrange : island.cGreen }
    // límites OFICIALES (statusline de Claude Code) si existen; si no, la estimación por tokens
    readonly property var lim: d ? d.limits : null
    readonly property var l5: lim && lim.fiveHour ? lim.fiveHour : null
    readonly property var l7: lim && lim.sevenDay ? lim.sevenDay : null
    function offFrac(w) {            // 0..1, o 0 si la ventana ya se reinició
        if (!w) return -1
        if (w.resetsAt && w.resetsAt < now) return 0
        return Math.max(0, Math.min(1, w.pct / 100))
    }
    function offSub(w, msgs) {
        const r = w.resetsAt ? (w.resetsAt < now ? "ventana reiniciada" : "reinicia en " + dur(w.resetsAt - now)) : ""
        return [msgs, r, "oficial"].filter(x => x).join(" · ")
    }

    // ---- medidor circular (se anima al cambiar) ----
    component Ring: Item {
        id: ring
        property real frac: -1          // 0..1; negativo = sin dato
        property color fill: island.accent
        property real thick: Math.max(6, width * 0.085)
        property real shown: Math.max(0, frac)
        Behavior on shown { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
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

    // ---- tarjeta de uso con medidor (las de arriba) ----
    component GaugeCard: Rectangle {
        id: gcard
        property string title
        property string big
        property real frac: -1          // porcentaje real (solo con límite)
        property real barFrac: -1       // relleno del medidor
        property string sub
        radius: 18; color: island.cCard
        Ring {
            id: gRing
            x: 12; anchors.verticalCenter: parent.verticalCenter
            width: gcard.height - 24; height: width
            frac: gcard.barFrac
            fill: gcard.frac >= 0 ? tab.pctColor(gcard.frac) : island.accent
            Text {
                anchors.centerIn: parent
                text: gcard.frac >= 0 ? Math.round(gcard.frac * 100) + "%" : "—"
                color: gcard.frac >= 0 ? tab.pctColor(gcard.frac) : island.cDim
                font.pixelSize: Math.max(15, gRing.width * 0.24); font.weight: Font.Bold
            }
        }
        Column {
            anchors.left: gRing.right; anchors.leftMargin: 14; anchors.right: parent.right; anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter; spacing: 4
            Text { text: gcard.title; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight; width: parent.width }
            Text { text: gcard.big; color: "white"; font.pixelSize: Math.max(16, gcard.height * 0.16); font.weight: Font.Bold
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 13; elide: Text.ElideRight; width: parent.width }
            Text { text: gcard.sub; color: island.cDim; font.pixelSize: 11; wrapMode: Text.Wrap; maximumLineCount: 3
                elide: Text.ElideRight; width: parent.width }
        }
    }

    // ---- tarjeta de uso ----
    component UsageCard: Rectangle {
        property string title
        property string big
        property real frac: -1          // porcentaje real (solo con límite)
        property real barFrac: -1       // relleno de la barra
        property string sub
        property string sub2
        radius: 16; color: island.cCard
        Column {
            anchors.fill: parent; anchors.margins: 12; spacing: 5
            Text { text: title; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
            Row {
                spacing: 8
                Text { visible: frac >= 0; text: Math.round(frac * 100) + "%"
                    color: tab.pctColor(frac); font.pixelSize: 26; font.weight: Font.Bold }
                Text { text: big; color: frac >= 0 ? island.cDim : "white"
                    font.pixelSize: frac >= 0 ? 13 : 20; font.weight: frac >= 0 ? Font.Normal : Font.Bold
                    anchors.baseline: undefined; anchors.verticalCenter: parent.verticalCenter }
            }
            Bar { width: parent.width; height: 8; interactive: false; thickness: 6
                value: barFrac >= 0 ? barFrac : 0; fill: frac >= 0 ? tab.pctColor(frac) : island.accent
                track: island.cCard2 }
            Text { text: sub; color: island.cDim; font.pixelSize: 11; elide: Text.ElideRight; width: parent.width }
        }
    }

    Column {
        anchors.fill: parent
        spacing: 8

        Row {
            id: topRow
            width: parent.width; height: Math.round(Math.max(96, Math.min(160, parent.height * 0.3))); spacing: 8
            GaugeCard {
                width: (parent.width - 16) * 0.36; height: parent.height
                title: "Uso · bloque de 5 h"
                big: tab.u ? island.fmtTok(tab.u.block.tokens) + " tokens" : "…"
                // Con datos oficiales: % real. Sin ellos NO se inventa un porcentaje (antes salían cifras absurdas
                // como 379 %): solo los tokens y una barra frente a tu bloque más alto.
                frac: tab.l5 ? tab.offFrac(tab.l5) : -1
                barFrac: tab.l5 ? frac : !tab.u ? -1 : tab.u.maxBlock > 0 ? Math.min(1, tab.u.block.tokens / tab.u.maxBlock) : -1
                sub: tab.l5 ? tab.offSub(tab.l5, tab.u ? tab.u.block.msgs + " msgs" : "")
                     : !tab.u ? "" : tab.u.block.end > 0
                     ? "estimado · " + tab.u.block.msgs + " msgs · reinicia en " + tab.dur(tab.u.block.end - tab.now)

                     : "Sin actividad en las últimas 5 h"
            }
            GaugeCard {
                width: (parent.width - 16) * 0.36; height: parent.height
                title: "Uso · semanal (7 días)"
                big: tab.u ? island.fmtTok(tab.u.week.tokens) + " tokens" : "…"
                frac: tab.l7 ? tab.offFrac(tab.l7) : -1
                barFrac: frac
                sub: tab.l7 ? tab.offSub(tab.l7, tab.u ? tab.u.week.msgs + " msgs" : "")
                     : !tab.u ? "" : "estimado · " + tab.u.week.msgs + " msgs · sin % (falta el dato oficial)"
            }
            // hoy: lo que antes iba apretado en el pie
            Rectangle {
                width: (parent.width - 16) * 0.28; height: parent.height
                radius: 18; color: island.cCard
                Column {
                    anchors.fill: parent; anchors.margins: 12; spacing: 3
                    Text { text: "Hoy"; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
                    Text { text: tab.u ? island.fmtTok(tab.u.today.tokens) : "…"; color: "white"
                        font.pixelSize: Math.max(18, topRow.height * 0.2); font.weight: Font.Bold }
                    Text { text: tab.u ? tab.u.today.msgs + " mensajes" : ""; color: island.cDim; font.pixelSize: 11 }
                    Text { text: "Modelo: " + (tab.d && tab.d.model ? tab.d.model : "—"); color: island.cDim; font.pixelSize: 11
                        elide: Text.ElideRight; width: parent.width; visible: topRow.height > 110 }
                    Text { text: tab.d && tab.d.topProject ? "Más activo: " + tab.d.topProject : ""; color: island.cDim; font.pixelSize: 11
                        elide: Text.ElideRight; width: parent.width; visible: topRow.height > 125 && text !== "" }
                }
            }
        }

        // ---- proyectos recientes + botones ----
        Row {
            id: strip
            width: parent.width; height: 42; spacing: 8

            Item {
                width: parent.width - btns.width - 8; height: parent.height
                Text { x: 2; y: 0; color: island.cDim; font.pixelSize: 10; font.weight: Font.DemiBold
                    text: "Proyectos recientes  ·  clic: continuar  ·  clic derecho: nueva sesión" }
                Flickable {
                    id: flick
                    y: 15; width: parent.width; height: 27
                    clip: true; contentWidth: chipRow.width; contentHeight: height
                    boundsBehavior: Flickable.StopAtBounds
                    WheelHandler { onWheel: event => flick.contentX = Math.max(0, Math.min(Math.max(0, flick.contentWidth - flick.width),
                        flick.contentX - (event.angleDelta.y + event.angleDelta.x))) }
                    Row {
                        id: chipRow; spacing: 6
                        Repeater {
                            model: tab.d ? tab.d.projects : []
                            Rectangle {
                                required property var modelData
                                height: 26; radius: 13; width: chipIn.width + 22
                                color: cma.containsMouse ? "#2f5a74" : "#244a60"
                                Behavior on color { ColorAnimation { duration: 100 } }
                                Row { id: chipIn; anchors.centerIn: parent; spacing: 5
                                    Kirigami.Icon { width: 13; height: 13; isMask: true; color: "white"; anchors.verticalCenter: parent.verticalCenter
                                        source: modelData.home ? "go-home-symbolic" : "folder-symbolic" }
                                    Text { text: modelData.name; color: "white"; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter
                                        elide: Text.ElideRight; width: Math.min(implicitWidth, 130) } }
                                MouseArea {
                                    id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onClicked: mouse => mouse.button === Qt.RightButton
                                        ? tab.launch("new", modelData.path, "", "Nueva sesión en " + modelData.name)
                                        : tab.launch("continue", modelData.path, "", "Continuando en " + modelData.name)
                                }
                            }
                        }
                        Text { visible: !tab.d || tab.d.projects.length === 0; text: "Sin proyectos todavía"; color: island.cDim; font.pixelSize: 12
                            anchors.verticalCenter: parent.verticalCenter }
                    }
                }
            }

            Row {
                id: btns
                spacing: 6; anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    id: bLast
                    height: 34; width: lastRow.width + 24; radius: 17
                    enabled: !!(tab.d && tab.d.last)
                    opacity: enabled ? 1 : 0.4
                    color: lma.containsMouse && enabled ? "#2f5a74" : "#244a60"
                    Row { id: lastRow; anchors.centerIn: parent; spacing: 6
                        Kirigami.Icon { width: 15; height: 15; isMask: true; color: "white"; source: "document-open-recent-symbolic"; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Última conversación"; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter } }
                    MouseArea { id: lma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: tab.launch("resume", tab.d.last.project, tab.d.last.sessionId, "Abriendo: " + tab.d.last.text) }
                    QC.ToolTip.visible: lma.containsMouse && enabled
                    QC.ToolTip.text: tab.d && tab.d.last ? tab.d.last.name + " · " + tab.d.last.text : ""
                    QC.ToolTip.delay: 400
                }
                Rectangle {
                    height: 34; width: newRow.width + 24; radius: 17
                    color: nma.containsMouse ? "#2f5a74" : "#244a60"
                    Row { id: newRow; anchors.centerIn: parent; spacing: 6
                        Kirigami.Icon { width: 15; height: 15; isMask: true; color: "white"; source: "list-add-symbolic"; anchors.verticalCenter: parent.verticalCenter }
                        Text { text: "Nueva sesión"; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter } }
                    MouseArea { id: nma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: tab.launch("new", "", "", "Nueva sesión de Claude") }
                }
            }
        }

        Row {
            width: parent.width; height: parent.height - topRow.height - 42 - 22 - 24; spacing: 8

            // sesiones, y debajo la gráfica de los últimos 7 días (solo si hay sitio)
            Column {
                id: leftCol
                width: parent.width * 0.42; height: parent.height; spacing: 8
                readonly property bool showChart: height >= 210 && tab.days.length > 0
                Rectangle {
                    width: parent.width; height: leftCol.showChart ? parent.height - chartCard.height - 8 : parent.height
                    radius: 16; color: island.cCard
                    Text { x: 12; y: 9; text: "Sesiones abiertas · " + (tab.d ? tab.d.sessions.length : 0)
                        color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
                    ListView {
                        anchors.fill: parent; anchors.topMargin: 30; anchors.margins: 8; anchors.bottomMargin: 6
                        clip: true; spacing: 2
                        model: tab.d ? tab.d.sessions : []
                        delegate: Item {
                            required property var modelData
                            width: ListView.view.width; height: 40
                            Rectangle { id: sd; x: 4; y: 15; width: 9; height: 9; radius: 4.5
                                color: modelData.waitingFor || modelData.status === "waiting" ? island.cBlue : modelData.status === "busy" ? island.cOrange : island.cGreen }
                            Column {
                                x: 22; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 22 - 44
                                Text { text: modelData.name; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold
                                    elide: Text.ElideRight; width: parent.width }
                                Text { text: (modelData.waitingFor || modelData.status === "waiting" ? "te espera" : modelData.status === "busy" ? "trabajando" : "en reposo") + " · " + modelData.cwd.replace(/^\/home\/[^/]+/, "~")
                                    color: island.cDim; font.pixelSize: 10; elide: Text.ElideRight; width: parent.width }
                            }
                            Text { anchors.right: parent.right; anchors.rightMargin: 4; anchors.verticalCenter: parent.verticalCenter
                                text: tab.ago(modelData.updatedAt / 1000); color: island.cDim; font.pixelSize: 10 }
                            Rectangle { anchors.fill: parent; z: -1; radius: 10; color: sma.containsMouse ? "#14ffffff" : "transparent" }
                            MouseArea {
                                id: sma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: tab.launch("continue", modelData.cwd, "", "Continuando en " + modelData.name)
                                QC.ToolTip.visible: containsMouse
                                QC.ToolTip.text: "Clic: continuar en " + modelData.cwd.replace(/^\/home\/[^/]+/, "~")
                                QC.ToolTip.delay: 500
                            }
                        }
                        Text { visible: parent.count === 0; anchors.centerIn: parent; text: "Ninguna sesión abierta"
                            color: island.cDim; font.pixelSize: 12 }
                    }
                }

                Rectangle {
                    id: chartCard
                    visible: leftCol.showChart
                    width: parent.width; height: Math.round(Math.min(170, leftCol.height * 0.45))
                    radius: 16; color: island.cCard
                    readonly property real maxT: Math.max(1, ...tab.days.map(x => x.tokens))
                    readonly property real avg: tab.days.reduce((acc, x) => acc + x.tokens, 0) / Math.max(1, tab.days.length)
                    Text { x: 12; y: 9; text: "Últimos 7 días"; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
                    Text { anchors.right: parent.right; anchors.rightMargin: 12; y: 10
                        text: "media " + island.fmtTok(Math.round(chartCard.avg)) + "/día"; color: island.cDim; font.pixelSize: 10 }
                    Row {
                        id: bars
                        anchors.fill: parent; anchors.margins: 12; anchors.topMargin: 30; anchors.bottomMargin: 8
                        spacing: 6
                        Repeater {
                            model: tab.days
                            Item {
                                id: dayCol
                                required property var modelData
                                required property int index
                                readonly property bool isToday: index === tab.days.length - 1
                                width: (bars.width - bars.spacing * 6) / 7; height: bars.height
                                Text { id: dayLbl; anchors.bottom: parent.bottom; anchors.horizontalCenter: parent.horizontalCenter
                                    text: ["D", "L", "M", "X", "J", "V", "S"][new Date(dayCol.modelData.ts * 1000).getDay()]
                                    color: dayCol.isToday ? "white" : island.cDim; font.pixelSize: 10
                                    font.weight: dayCol.isToday ? Font.Bold : Font.Normal }
                                Rectangle {
                                    id: bar
                                    anchors.bottom: dayLbl.top; anchors.bottomMargin: 3
                                    width: parent.width; radius: 4
                                    height: Math.max(3, (parent.height - dayLbl.height - 3 - 13) * dayCol.modelData.tokens / chartCard.maxT)
                                    color: dayCol.isToday ? island.accent : bma.containsMouse ? "#55555a" : "#3a3a3e"
                                    Behavior on height { NumberAnimation { duration: 600; easing.type: Easing.OutCubic } }
                                }
                                Text { anchors.bottom: bar.top; anchors.bottomMargin: 1; anchors.horizontalCenter: parent.horizontalCenter
                                    text: dayCol.modelData.tokens > 0 ? island.fmtTok(dayCol.modelData.tokens) : ""
                                    color: dayCol.isToday ? "white" : island.cDim; font.pixelSize: 9 }
                                MouseArea { id: bma; anchors.fill: parent; hoverEnabled: true
                                    QC.ToolTip.visible: containsMouse
                                    QC.ToolTip.text: new Date(dayCol.modelData.ts * 1000).toLocaleDateString(Qt.locale(), "dddd d") + ": "
                                        + island.fmtTok(dayCol.modelData.tokens) + " tokens"
                                    QC.ToolTip.delay: 300 }
                            }
                        }
                    }
                }
            }

            // historial
            Rectangle {
                width: parent.width - parent.width * 0.42 - 8; height: parent.height; radius: 16; color: island.cCard
                Text { x: 12; y: 9; text: "Historial reciente"; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
                ListView {
                    anchors.fill: parent; anchors.topMargin: 30; anchors.margins: 8; anchors.bottomMargin: 6
                    clip: true; spacing: 2
                    model: tab.d ? tab.d.history : []
                    QC.ScrollBar.vertical: QC.ScrollBar { width: 4 }
                    delegate: Item {
                        required property var modelData
                        width: ListView.view.width - 8; height: 38
                        Column {
                            anchors.verticalCenter: parent.verticalCenter; width: parent.width
                            Text { text: modelData.text; color: "white"; font.pixelSize: 12; elide: Text.ElideRight; width: parent.width }
                            Text { text: modelData.project + " · hace " + tab.ago(modelData.ts)
                                color: island.cDim; font.pixelSize: 10 }
                        }
                    }
                }
            }
        }

        // pie: si faltan los usos oficiales, dice por qué (y ofrece repararlo); si no, los datos extra
        Item {
            id: foot
            width: parent.width; height: 22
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
                      + (topRow.height <= 110 ? "  ·  Modelo: " + (tab.d.model || "—") : "")
                      + (topRow.height <= 125 && tab.d.topProject ? "  ·  Proyecto más activo: " + tab.d.topProject : "")
                      + "  ·  Clic en una sesión para continuarla"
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
