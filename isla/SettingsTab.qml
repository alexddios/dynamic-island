import QtQuick

Item {
    id: tab
    property var island
    readonly property var c: island.cfg
    property int pt: 0               // código Qt del atajo de "atravesar clics"
    property int prevPt: 0
    property bool capturing: false
    readonly property int defaultPt: 0x0C000049   // Ctrl+Alt+I
    Component.onCompleted: {
        loadKey()
    }
    Component.onDestruction: { if (capturing) restoreKey() }
    function loadKey() { island.backend("keyget", out => { try { tab.pt = JSON.parse(out).key } catch (e) {} }) }
    function seqText(c) {
        if (!c) return "Sin asignar"
        const p = []
        if (c & 0x04000000) p.push("Ctrl")
        if (c & 0x08000000) p.push("Alt")
        if (c & 0x02000000) p.push("Shift")
        if (c & 0x10000000) p.push("Meta")
        const k = c & 0x01ffffff
        let n
        if ((k >= 0x41 && k <= 0x5a) || (k >= 0x30 && k <= 0x39)) n = String.fromCharCode(k)
        else if (k >= 0x01000030 && k <= 0x0100003b) n = "F" + (k - 0x01000030 + 1)
        else n = ({ 0x20: "Espacio", 0x01000004: "Intro", 0x01000005: "Intro", 0x01000001: "Tab", 0x01000003: "Retroceso",
                    0x01000010: "Inicio", 0x01000011: "Fin", 0x01000016: "Re Pág", 0x01000017: "Av Pág",
                    0x01000012: "←", 0x01000013: "↑", 0x01000014: "→", 0x01000015: "↓", 0x2c: ",", 0x2e: ".", 0x2d: "-" })[k] || ("#" + k.toString(16))
        p.push(n)
        return p.join("+")
    }
    function startCapture() {
        prevPt = pt; capturing = true; pt = 0
        island.backend("keyset 0")           // libera el atajo para poder pulsarlo sin que se dispare
        capture.forceActiveFocus()
    }
    function restoreKey() {
        capturing = false
        island.backend("keyset " + prevPt, out => { try { tab.pt = JSON.parse(out).key } catch (e) {} })
    }
    function applyKey(code) {
        capturing = false
        island.backend("keyset " + code, out => {
            let r; try { r = JSON.parse(out) } catch (e) { return }
            if (r.ok && (code === 0 || r.key === code)) { tab.pt = r.key; island.toast("Atajo: " + tab.seqText(r.key)) }
            else { island.toast("Esa combinación está en uso"); tab.pt = r.key || 0; if (!r.key) tab.restoreKey() }
        })
    }
    // captura de la combinación
    Item {
        id: capture
        focus: tab.capturing
        Keys.onPressed: event => {
            if (!tab.capturing) return
            event.accepted = true
            const k = event.key
            if (k === Qt.Key_Escape) { tab.restoreKey(); return }
            if (k === Qt.Key_Control || k === Qt.Key_Shift || k === Qt.Key_Alt || k === Qt.Key_Meta || k === Qt.Key_AltGr
                || k === Qt.Key_unknown) return
            const m = event.modifiers
            let mods = 0
            if (m & Qt.ControlModifier) mods |= 0x04000000
            if (m & Qt.AltModifier) mods |= 0x08000000
            if (m & Qt.ShiftModifier) mods |= 0x02000000
            if (m & Qt.MetaModifier) mods |= 0x10000000
            if (!(mods & (0x04000000 | 0x08000000 | 0x10000000))) { island.toast("Incluye Ctrl, Alt o Meta"); return }
            tab.applyKey(mods | k)
        }
    }

    // --- piezas ---
    component Line: Item {
        property string label
        property string hint
        default property alias content: holder.data
        width: parent ? parent.width : 100; height: 33
        Column { anchors.verticalCenter: parent.verticalCenter
            Text { text: label; color: "white"; font.pixelSize: 13 }
            Text { visible: hint !== ""; text: hint; color: island.cDim; font.pixelSize: 10 } }
        Item { id: holder; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; height: parent.height
            width: childrenRect.width }
    }
    component Toggle: Rectangle {
        property bool on
        signal flipped(bool v)
        width: 42; height: 24; radius: 12; color: on ? island.cGreen : island.cCard2
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Behavior on color { ColorAnimation { duration: 140 } }
        Rectangle { width: 20; height: 20; radius: 10; color: "white"; y: 2; x: parent.on ? 20 : 2
            Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } } }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.flipped(!parent.on) }
    }
    component Stepper: Row {
        property real value
        property real step: 1
        property real from: 0
        property real to: 100
        property string suffix: ""
        property string zeroText: ""
        signal changed(real v)
        spacing: 4
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        IconBtn { size: 12; glyph: "−"; onClicked: parent.changed(Math.max(parent.from, parent.value - parent.step)) }
        Text { width: 66; horizontalAlignment: Text.AlignHCenter; anchors.verticalCenter: parent.verticalCenter
            text: value === 0 && zeroText !== "" ? zeroText : value + suffix; color: "white"; font.pixelSize: 13 }
        IconBtn { size: 12; glyph: "+"; onClicked: parent.changed(Math.min(parent.to, parent.value + parent.step)) }
    }
    component Btn: Rectangle {
        property string text
        property color tint: island.cCard2
        signal clicked()
        height: 30; width: lbl.width + 26; radius: 15; color: ma.containsMouse ? Qt.lighter(tint, 1.3) : tint
        Text { id: lbl; anchors.centerIn: parent; text: parent.text; color: "white"; font.pixelSize: 12 }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }

    Row {
        anchors.fill: parent; spacing: 22

        Column {
            width: (parent.width - 22) / 2; spacing: 2
            Line { label: "Reloj de 24 horas"
                Toggle { on: c.hour24; onFlipped: v => island.setCfg("hour24", v) } }
            Line { label: "Mostrar segundos"
                Toggle { on: c.showSeconds; onFlipped: v => island.setCfg("showSeconds", v) } }
            Line { label: "Abrir al…"; hint: "despliegue"
                Row { spacing: 6; anchors.verticalCenter: parent.verticalCenter
                    Btn { text: "Hacer clic"; tint: c.expandOn === "click" ? island.accent : island.cCard2
                        onClicked: island.setCfg("expandOn", "click") }
                    Btn { text: "Pasar el ratón"; tint: c.expandOn === "hover" ? island.accent : island.cCard2
                        onClicked: island.setCfg("expandOn", "hover") } } }
            Line { label: "Cerrar al salir el ratón"; hint: "segundos de espera"
                Stepper { value: c.collapseDelay / 1000; from: 1; to: 10; suffix: " s"
                    onChanged: v => island.setCfg("collapseDelay", v * 1000) } }
            Line { label: "Ancho de la isla"; hint: "en reposo"
                Stepper { value: c.notchWidth; from: 160; to: 320; step: 10; suffix: " px"
                    onChanged: v => island.setCfg("notchWidth", v) } }
            Line { label: "Avisos en la isla"; hint: "notificaciones"
                Toggle { on: c.notifs; onFlipped: v => island.setCfg("notifs", v) } }
            Line { label: "Letras en Música"; hint: "frase actual; consulta lrclib.net"
                Toggle { on: c.lyrics !== false; onFlipped: v => island.setCfg("lyrics", v) } }
            Line { label: "Duración del aviso"
                Stepper { value: c.notifSeconds; from: 2; to: 20; suffix: " s"
                    onChanged: v => island.setCfg("notifSeconds", v) } }
        }

        Column {
            width: (parent.width - 22) / 2; spacing: 2
            Line { label: "Color de acento"
                Row { spacing: 7; anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: ["#ff9f0a", "#ff5d8f", "#bf5af2", "#0a84ff", "#64d2ff", "#30d158"]
                        Rectangle { width: 20; height: 20; radius: 10; color: modelData
                            border.width: c.accent === modelData ? 2 : 0; border.color: "white"
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: island.setCfg("accent", modelData) } } } } }
            Line { label: "Confeti al terminar"
                Toggle { on: c.confetti; onFlipped: v => island.setCfg("confetti", v) } }
            Line { label: "Luz verde durante"; hint: "tras acabar Claude"
                Stepper { value: c.doneSeconds; from: 3; to: 60; step: 3; suffix: " s"
                    onChanged: v => island.setCfg("doneSeconds", v) } }
            Line { label: "Atajo: atravesar clics"; hint: "alterna dejar pasar los clics"
                Row { spacing: 5; anchors.verticalCenter: parent.verticalCenter
                    Btn { text: tab.capturing ? "Pulsa las teclas… (Esc)" : tab.seqText(tab.pt)
                        tint: tab.capturing ? island.accent : island.cCard2
                        onClicked: tab.capturing ? tab.restoreKey() : tab.startCapture() }
                    Btn { text: "↺"; width: 30; onClicked: { if (tab.capturing) tab.capturing = false; tab.applyKey(tab.defaultPt) } } } }
            Line { label: "Atravesar clics: dura"; hint: "vuelve solo a ser clicable"
                Stepper { value: c.passthroughSeconds; from: 5; to: 300; step: 5; suffix: " s"
                    onChanged: v => island.setCfg("passthroughSeconds", v) } }
            Row { spacing: 8
                Btn { text: "Probar confeti"; onClicked: { island.closeIsland(); island.fireConfetti() } }
                Btn { text: "Cerrar la isla"; tint: "#5a1d1a"; // se para el servicio (si no, se reiniciaría sola); Qt.quit cubre el arranque sin servicio
                    onClicked: island.exec("systemctl --user stop dynamic-island.service", () => Qt.quit()) }
            }
        }
    }
}
