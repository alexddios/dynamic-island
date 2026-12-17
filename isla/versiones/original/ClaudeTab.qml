import QtQuick
import QtQuick.Controls.Basic as QC
import org.kde.kirigami as Kirigami

Item {
    id: tab
    property var island
    property var d: null
    readonly property var u: d ? d.usage : null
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
            width: parent.width; height: 96; spacing: 8
            UsageCard {
                width: (parent.width - 8) / 2; height: parent.height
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
            UsageCard {
                width: (parent.width - 8) / 2; height: parent.height
                title: "Uso · semanal (7 días)"
                big: tab.u ? island.fmtTok(tab.u.week.tokens) + " tokens" : "…"
                frac: tab.l7 ? tab.offFrac(tab.l7) : -1
                barFrac: frac
                sub: tab.l7 ? tab.offSub(tab.l7, tab.u ? tab.u.week.msgs + " msgs" : "")
                     : !tab.u ? "" : "estimado · " + tab.u.week.msgs + " msgs · sin % (falta el dato oficial)"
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
            width: parent.width; height: parent.height - 96 - 42 - 22 - 24; spacing: 8

            // sesiones
            Rectangle {
                width: parent.width * 0.42; height: parent.height; radius: 16; color: island.cCard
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
                    }
                    Text { visible: parent.count === 0; anchors.centerIn: parent; text: "Ninguna sesión abierta"
                        color: island.cDim; font.pixelSize: 12 }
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
                text: !tab.u ? "" : "Hoy " + island.fmtTok(tab.u.today.tokens) + " tokens · " + tab.u.today.msgs + " msgs"
                      + "  ·  Modelo: " + (tab.d.model || "—")
                      + (tab.d.topProject ? "  ·  Proyecto más activo: " + tab.d.topProject : "")
                      + "  ·  Caché leída (7 d): " + island.fmtTok(tab.u.cacheReadWeek)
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
