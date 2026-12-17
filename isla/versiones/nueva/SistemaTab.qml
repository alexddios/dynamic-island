import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: tab
    property var island
    property var st: null
    property string armed: ""

    function load() { island.backend("stats", out => { try { tab.st = JSON.parse(out) } catch (e) {} }) }
    Component.onCompleted: { load(); load2.start() }
    Timer { id: load2; interval: 900; onTriggered: tab.load() }
    Timer { interval: 2000; running: true; repeat: true; onTriggered: tab.load() }
    Timer { id: disarm; interval: 3000; onTriggered: tab.armed = "" }

    function rate(b) { return b >= 1048576 ? (b / 1048576).toFixed(1) + " MB/s" : b >= 1024 ? Math.round(b / 1024) + " KB/s" : Math.round(b) + " B/s" }
    function pctColor(p) { return p > 90 ? island.cRed : p > 75 ? island.cOrange : island.cGreen }

    function toggleDnd() {
        island.exec("qdbus6 org.kde.kglobalaccel /component/plasmashell org.kde.kglobalaccel.Component.invokeShortcut 'toggle do not disturb'")
        island.dnd = !island.dnd
        island.dndHold = Date.now() + 4000
    }
    function toggleTheme() {
        const toDark = !(st ? st.dark : true)
        island.exec("plasma-apply-colorscheme " + (toDark ? "BreezeDark" : "BreezeLight"))
        if (st) { const s = Object.assign({}, st); s.dark = toDark; st = s }
    }
    function dangerous(id, cmd) {
        if (armed === id) { armed = ""; island.closeIsland(); island.exec(cmd) }
        else { armed = id; disarm.restart() }
    }

    component Tile: Rectangle {
        property string label
        property string value
        property real frac: -1
        property color fillColor: island.accent
        property string sub
        radius: 14; color: island.cCard
        Column { anchors.fill: parent; anchors.margins: 10; spacing: 3
            Text { text: label; color: island.cDim; font.pixelSize: 10; font.weight: Font.DemiBold }
            Text { text: value; color: "white"; font.pixelSize: 17; font.weight: Font.Bold }
            Bar { visible: frac >= 0; width: parent.width; height: 8; interactive: false; thickness: 5
                value: frac >= 0 ? frac : 0; fill: fillColor; track: island.cCard2 }
            Text { visible: sub !== ""; text: sub; color: island.cDim; font.pixelSize: 10; elide: Text.ElideRight; width: parent.width }
        }
    }
    component Action: Rectangle {
        property string icon
        property string label
        property bool on: false
        property bool armed: false
        signal clicked()
        radius: 14
        color: armed ? "#7a1f1a" : on ? island.accent : (ma.containsMouse ? island.cCard2 : island.cCard)
        Behavior on color { ColorAnimation { duration: 120 } }
        scale: ma.pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 80 } }
        Row { anchors.centerIn: parent; spacing: 9
            Kirigami.Icon { width: 18; height: 18; source: icon; isMask: true; color: on ? "black" : "white"; anchors.verticalCenter: parent.verticalCenter }
            Text { text: armed ? "¿Seguro?" : label; color: on ? "black" : "white"; font.pixelSize: 12; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter } }
        MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }

    Row {
        anchors.fill: parent; spacing: 10

        // ---- estadísticas ----
        Grid {
            width: parent.width * 0.52 - 5; height: parent.height
            columns: 2; spacing: 8
            readonly property real cw: (width - 8) / 2
            readonly property real ch: (height - 16) / 3
            Tile { width: parent.cw; height: parent.ch; label: "CPU"
                value: tab.st ? Math.round(tab.st.cpu) + "%" : "…"; frac: tab.st ? tab.st.cpu / 100 : -1
                fillColor: tab.st ? tab.pctColor(tab.st.cpu) : island.accent; sub: tab.st ? "carga " + tab.st.load.toFixed(2) : "" }
            Tile { width: parent.cw; height: parent.ch; label: "MEMORIA"
                value: tab.st ? Math.round(tab.st.memPercent) + "%" : "…"; frac: tab.st ? tab.st.memPercent / 100 : -1
                fillColor: tab.st ? tab.pctColor(tab.st.memPercent) : island.accent
                sub: tab.st ? tab.st.memUsedGB + " / " + tab.st.memTotalGB + " GB" : "" }
            Tile { width: parent.cw; height: parent.ch; label: "DISCO"
                value: tab.st ? Math.round(tab.st.diskPercent) + "%" : "…"; frac: tab.st ? tab.st.diskPercent / 100 : -1
                fillColor: tab.st ? tab.pctColor(tab.st.diskPercent) : island.accent
                sub: tab.st ? tab.st.diskFreeGB + " GB libres" : "" }
            Tile { width: parent.cw; height: parent.ch; label: "BATERÍA"
                value: tab.st && tab.st.battery ? tab.st.battery.percent + "%" : "—"
                frac: tab.st && tab.st.battery ? tab.st.battery.percent / 100 : -1
                fillColor: tab.st && tab.st.battery ? (tab.st.battery.percent < 20 ? island.cRed : tab.st.battery.percent < 40 ? island.cOrange : island.cGreen) : island.accent
                sub: tab.st && tab.st.battery ? (tab.st.battery.status === "Charging" ? "cargando" : tab.st.battery.status === "Full" ? "completa" : "en batería") : "sin batería" }
            Tile { width: parent.cw; height: parent.ch; label: "RED"
                value: tab.st ? "↓ " + tab.rate(tab.st.down) : "…"
                sub: tab.st ? "↑ " + tab.rate(tab.st.up) : "" }
            Tile { width: parent.cw; height: parent.ch; label: "TEMPERATURA"
                value: tab.st && tab.st.temp !== null ? Math.round(tab.st.temp) + " °C" : "No disponible"
                frac: tab.st && tab.st.temp !== null ? tab.st.temp / 100 : -1
                fillColor: tab.st && tab.st.temp !== null ? tab.pctColor(tab.st.temp) : island.accent
                sub: tab.st && tab.st.temp === null ? "este equipo no la expone" : "" }
        }

        // ---- accesos rápidos ----
        Grid {
            width: parent.width - parent.width * 0.52 - 5; height: parent.height
            columns: 2; spacing: 8
            readonly property real cw: (width - 8) / 2
            readonly property real ch: (height - 24) / 4
            Action { width: parent.cw; height: parent.ch; icon: "notifications-disabled-symbolic"; label: "No molestar"; on: island.dnd
                onClicked: tab.toggleDnd() }
            Action { width: parent.cw; height: parent.ch; icon: "weather-clear-night-symbolic"; label: tab.st && !tab.st.dark ? "Tema oscuro" : "Tema claro"
                onClicked: tab.toggleTheme() }
            Action { width: parent.cw; height: parent.ch; icon: "system-lock-screen-symbolic"; label: "Bloquear"
                onClicked: { island.closeIsland(); island.exec("loginctl lock-session") } }
            Action { width: parent.cw; height: parent.ch; icon: "camera-photo-symbolic"; label: "Captura"
                onClicked: { island.closeIsland(); island.exec("sleep 0.6; spectacle -r") } }
            Action { width: parent.cw; height: parent.ch; icon: "system-suspend-symbolic"; label: "Suspender"; armed: tab.armed === "sus"
                onClicked: tab.dangerous("sus", "systemctl suspend") }
            Action { width: parent.cw; height: parent.ch; icon: "system-reboot-symbolic"; label: "Reiniciar"; armed: tab.armed === "reb"
                onClicked: tab.dangerous("reb", "systemctl reboot") }
            Action { width: parent.cw; height: parent.ch; icon: "system-shutdown-symbolic"; label: "Apagar"; armed: tab.armed === "off"
                onClicked: tab.dangerous("off", "systemctl poweroff") }
            Action { width: parent.cw; height: parent.ch; icon: "system-log-out-symbolic"; label: "Cerrar sesión"; armed: tab.armed === "out"
                onClicked: tab.dangerous("out", "qdbus6 org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptLogout") }
        }
    }
}
