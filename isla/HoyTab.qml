import QtQuick
import QtQuick.Controls.Basic as QC
import org.kde.kirigami as Kirigami

Item {
    id: tab
    property var island
    property var weather: null
    property var cal: null
    property date today: new Date()
    readonly property string city: island.cfg.city || ""
    readonly property string ics: island.cfg.ics || ""
    property bool editCity: false
    property bool editIcs: false

    readonly property var days: ["lun", "mar", "mié", "jue", "vie", "sáb", "dom"]
    readonly property var months: ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre"]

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
    function loadWeather() {
        if (city === "") { weather = null; return }
        island.backend("weather '" + island.utf8b64(city) + "'", out => { try { tab.weather = JSON.parse(out) } catch (e) {} })
    }
    function loadCal() {
        if (ics === "") { cal = null; return }
        island.backend("cal '" + island.utf8b64(ics) + "' 35", out => { try { tab.cal = JSON.parse(out) } catch (e) {} })
    }
    Component.onCompleted: { loadWeather(); loadCal(); loadMonth() }
    onCityChanged: loadWeather()
    onIcsChanged: { loadCal(); loadMonth() }
    Timer { interval: 60000; running: true; repeat: true; onTriggered: tab.today = new Date() }
    Timer { interval: 600000; running: true; repeat: true; onTriggered: { tab.loadWeather(); tab.loadCal() } }
    Component.onDestruction: island.typing = false
    readonly property bool focusedNow: cityIn.activeFocus || icsIn.activeFocus
    onFocusedNowChanged: island.typing = focusedNow

    function sameDay(a, b) { return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate() }
    function dayLabel(ts) {
        const d = new Date(ts * 1000), t = new Date(); t.setHours(0, 0, 0, 0)
        const diff = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - t) / 86400000)
        if (diff === 0) return "Hoy"
        if (diff === 1) return "Mañana"
        return days[(d.getDay() + 6) % 7] + " " + d.getDate() + " " + months[d.getMonth()].slice(0, 3)
    }
    // ---- mes que se enseña en el calendario (0 = el actual) ----
    property int shift: 0
    property int lastShift: 0
    readonly property date shown: new Date(today.getFullYear(), today.getMonth() + shift, 1)
    property var monthEv: null                 // eventos del mes que se ve (se piden al cambiar de mes)
    property real monthWanted: 0
    function loadMonth() {
        if (ics === "") { monthEv = null; return }
        const lo = Math.round(new Date(shown.getFullYear(), shown.getMonth(), 1).getTime() / 1000)
        monthWanted = lo
        island.backend("cal '" + island.utf8b64(ics) + "' 42 " + lo, out => {
            let r = null; try { r = JSON.parse(out) } catch (e) {}
            if (r && r.events && lo === tab.monthWanted) tab.monthEv = r       // descarta respuestas de un mes ya dejado atrás
        })
    }
    Timer { id: monthT; interval: 250; onTriggered: tab.loadMonth() }   // espera a que dejes de cambiar de mes
    onShiftChanged: {
        monthEv = null
        monthT.restart()
        monthSlide.from = shift > lastShift ? 28 : -28
        lastShift = shift
        monthIn.restart()
    }
    function hasEvent(y, m, d) {
        const src = monthEv && monthEv.events ? monthEv : cal
        if (!src || !src.events) return false
        const a = new Date(y, m, d).getTime() / 1000, b = a + 86400
        return src.events.some(e => e.start < b && e.end > a && !(e.allDay && e.end <= a))
    }

    component Card: Rectangle { radius: 16; color: island.cCard }
    component Field: Rectangle {
        property alias input: ti
        property string hint
        signal accepted(string t)
        height: 30; radius: 10; color: island.cCard2
        QC.TextField { id: ti; anchors.fill: parent; anchors.leftMargin: 6; color: "white"; font.pixelSize: 12
            background: null; placeholderText: hint; placeholderTextColor: island.cDim; selectionColor: island.accent
            onAccepted: parent.accepted(text) }
    }

    Row {
        anchors.fill: parent; spacing: 10

        // ============ columna izquierda: clima + mes ============
        Column {
            width: parent.width * 0.6 - 5; height: parent.height; spacing: 8

            Card {
                width: parent.width; height: 146
                // sin ciudad / editando
                Column {
                    visible: tab.city === "" || tab.editCity
                    anchors.centerIn: parent; width: parent.width - 28; spacing: 8
                    Text { text: "¿De qué ciudad quieres el tiempo?"; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold
                        anchors.horizontalCenter: parent.horizontalCenter }
                    Field { id: cityIn; width: parent.width; hint: "Ej.: Valencia"
                        onAccepted: t => { island.setCfg("city", t.trim()); tab.editCity = false } }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                        text: "Solo se envía el nombre de la ciudad a Open-Meteo"; color: island.cDim; font.pixelSize: 10 }
                }
                // datos
                Item {
                    visible: tab.city !== "" && !tab.editCity
                    anchors.fill: parent
                    Text { visible: !tab.weather; anchors.centerIn: parent; text: "Cargando…"; color: island.cDim; font.pixelSize: 12 }
                    Text { visible: !!tab.weather && !!tab.weather.error; anchors.centerIn: parent; color: island.cDim; font.pixelSize: 12
                        text: tab.weather && tab.weather.error === "notfound" ? "No encuentro esa ciudad" : "Sin conexión" }
                    Item {
                        visible: !!tab.weather && !tab.weather.error
                        anchors.fill: parent
                        Kirigami.Icon { x: 12; y: 10; width: 46; height: 46
                            source: tab.weather && !tab.weather.error ? tab.wIcon(tab.weather.code) : "weather-clouds" }
                        Column { x: 66; y: 10
                            Text { text: tab.weather && !tab.weather.error ? Math.round(tab.weather.temp) + "°" : ""
                                color: "white"; font.pixelSize: 30; font.weight: Font.Bold }
                        }
                        Column { anchors.right: parent.right; anchors.rightMargin: 12; y: 12; spacing: 1
                            Text { anchors.right: parent.right; text: tab.weather && !tab.weather.error ? tab.weather.name : ""
                                color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold }
                            Text { anchors.right: parent.right; text: tab.weather && !tab.weather.error ? tab.wText(tab.weather.code) : ""
                                color: island.cDim; font.pixelSize: 11 }
                            Text { anchors.right: parent.right; color: island.cDim; font.pixelSize: 10
                                text: tab.weather && !tab.weather.error ? "Sens. " + Math.round(tab.weather.feels) + "° · " + tab.weather.hum + "% · " + Math.round(tab.weather.wind) + " km/h" : "" }
                        }
                        Row {
                            x: 8; y: 74; width: parent.width - 16; height: 62
                            Repeater {
                                model: tab.weather && !tab.weather.error ? tab.weather.days.slice(1, 5) : []
                                Column {
                                    width: (parent.width) / 4; spacing: 1
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; color: island.cDim; font.pixelSize: 10
                                        text: tab.days[(new Date(modelData.date + "T12:00").getDay() + 6) % 7] }
                                    Kirigami.Icon { anchors.horizontalCenter: parent.horizontalCenter; width: 22; height: 22; source: tab.wIcon(modelData.code) }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; color: "white"; font.pixelSize: 11
                                        text: Math.round(modelData.max) + "° " + Math.round(modelData.min) + "°" }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; color: "#64d2ff"; font.pixelSize: 9
                                        text: modelData.rain > 0 ? modelData.rain + "%" : " " }
                                }
                            }
                        }
                    }
                }
                IconBtn { anchors.right: parent.right; anchors.bottom: parent.bottom; size: 10; icon: "document-edit-symbolic"
                    tint: island.cDim; visible: tab.city !== "" && !tab.editCity
                    onClicked: { tab.editCity = true; cityIn.input.text = tab.city; cityIn.input.forceActiveFocus() } }
            }

            // mini calendario del mes
            Card {
                id: monthCard
                width: parent.width; height: parent.height - 146 - 8
                readonly property int weeks: Math.ceil((offset + nDays) / 7)
                readonly property real cellW: (width - 20) / 7
                readonly property real cellH: Math.max(15, (height - 34 - 22 - 8) / weeks)
                readonly property real dot: Math.min(cellW, cellH) - 6
                readonly property int y0: tab.shown.getFullYear()
                readonly property int m0: tab.shown.getMonth()
                // rueda: un mes por cada «clic» de la rueda (en el panel táctil se acumula hasta completar uno)
                property real wheelAcc: 0
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        monthCard.wheelAcc += event.angleDelta.y
                        if (Math.abs(monthCard.wheelAcc) >= 120) {
                            tab.shift += monthCard.wheelAcc > 0 ? -1 : 1
                            monthCard.wheelAcc = 0
                        }
                    }
                }
                readonly property int offset: (new Date(y0, m0, 1).getDay() + 6) % 7
                readonly property int nDays: new Date(y0, m0 + 1, 0).getDate()
                Text { x: 14; y: 10; text: tab.months[parent.m0] + " " + parent.y0; color: "white"; font.pixelSize: 15; font.weight: Font.Bold
                    font.capitalization: Font.Capitalize }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: 8; y: 6
                    spacing: 4
                    Rectangle {
                        visible: tab.shift !== 0
                        anchors.verticalCenter: parent.verticalCenter
                        height: 24; width: hoyTxt.width + 20; radius: 12
                        color: hoyMa.containsMouse ? Qt.rgba(island.accent.r, island.accent.g, island.accent.b, 0.35)
                                                   : Qt.rgba(island.accent.r, island.accent.g, island.accent.b, 0.2)
                        Text { id: hoyTxt; anchors.centerIn: parent; text: "Hoy"; color: "white"; font.pixelSize: 11; font.weight: Font.DemiBold }
                        MouseArea { id: hoyMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tab.shift = 0 }
                    }
                    IconBtn { size: 15; round: true; icon: "go-previous-symbolic"; onClicked: tab.shift -= 1 }
                    IconBtn { size: 15; round: true; icon: "go-next-symbolic"; onClicked: tab.shift += 1 }
                }
                Grid {
                    id: monthGrid
                    x: 10; y: 34; columns: 7
                    transform: Translate { id: monthMove }
                    ParallelAnimation {
                        id: monthIn
                        NumberAnimation { id: monthSlide; target: monthMove; property: "x"; to: 0; duration: 260; easing.type: Easing.OutCubic }
                        NumberAnimation { target: monthGrid; property: "opacity"; from: 0.2; to: 1; duration: 220 }
                    }
                    Repeater {
                        model: ["L", "M", "X", "J", "V", "S", "D"]
                        Text { width: monthCard.cellW; height: 22; horizontalAlignment: Text.AlignHCenter; text: modelData
                            color: island.cDim; font.pixelSize: 11; font.weight: Font.DemiBold }
                    }
                    Repeater {
                        model: monthCard.weeks * 7
                        Item {
                            required property int index
                            readonly property int dn: index - monthCard.offset + 1
                            readonly property bool valid: dn >= 1 && dn <= monthCard.nDays
                            readonly property bool isToday: valid && dn === tab.today.getDate()
                                && monthCard.m0 === tab.today.getMonth() && monthCard.y0 === tab.today.getFullYear()
                            readonly property bool weekend: index % 7 >= 5
                            width: monthCard.cellW; height: monthCard.cellH
                            Rectangle { visible: parent.isToday; anchors.centerIn: parent
                                width: monthCard.dot; height: width; radius: width / 2; color: island.accent }
                            Text { visible: parent.valid; anchors.centerIn: parent; text: parent.dn
                                font.pixelSize: Math.max(11, Math.min(18, monthCard.cellH * 0.42))
                                font.weight: parent.isToday ? Font.Bold : Font.Normal
                                color: parent.isToday ? "white" : parent.weekend ? island.cDim : "white" }
                            Rectangle { visible: parent.valid && !parent.isToday && tab.hasEvent(monthCard.y0, monthCard.m0, parent.dn)
                                anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                                width: 5; height: 5; radius: 2.5; color: island.accent }
                        }
                    }
                }
            }
        }

        // ============ columna derecha: eventos ============
        Card {
            width: parent.width - parent.width * 0.6 - 5; height: parent.height
            Text { x: 14; y: 10; text: "Próximos eventos"; color: island.cDim; font.pixelSize: 12; font.weight: Font.DemiBold }
            IconBtn { anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 2; size: 11; icon: "document-edit-symbolic"
                tint: island.cDim; visible: tab.ics !== "" && !tab.editIcs
                onClicked: { tab.editIcs = true; icsIn.input.text = tab.ics; icsIn.input.forceActiveFocus() } }

            Column {
                visible: tab.ics === "" || tab.editIcs
                anchors.centerIn: parent; width: parent.width - 28; spacing: 8
                Text { text: "Conecta tu calendario"; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold
                    anchors.horizontalCenter: parent.horizontalCenter }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: island.cDim; font.pixelSize: 11
                    text: "Pega la dirección .ics de tu calendario (en Google Calendar: Configuración › Dirección secreta en formato iCal) o la ruta de un archivo .ics" }
                Field { id: icsIn; width: parent.width; hint: "https://…/basic.ics  o  /ruta/archivo.ics"
                    onAccepted: t => { island.setCfg("ics", t.trim()); tab.editIcs = false } }
                Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; color: island.cDim; font.pixelSize: 10
                    text: "Pulsa Enter. Se guarda en tu equipo; para borrarlo deja el campo vacío." }
            }

            ListView {
                visible: tab.ics !== "" && !tab.editIcs
                anchors.fill: parent; anchors.topMargin: 32; anchors.margins: 10; anchors.bottomMargin: 8
                clip: true; spacing: 2
                QC.ScrollBar.vertical: QC.ScrollBar { width: 4 }
                model: {
                    if (!tab.cal || !tab.cal.events) return []
                    const out = []; let last = ""
                    for (const e of tab.cal.events) {
                        if (e.end < Date.now() / 1000 && !e.allDay) continue
                        const l = tab.dayLabel(e.start)
                        if (l !== last) { out.push({ header: l }); last = l }
                        out.push(e)
                    }
                    return out
                }
                delegate: Item {
                    required property var modelData
                    width: ListView.view.width - 8
                    height: modelData.header !== undefined ? 24 : 38
                    Text { visible: modelData.header !== undefined; anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                        text: modelData.header || ""; color: island.accent; font.pixelSize: 11; font.weight: Font.Bold }
                    Row {
                        visible: modelData.header === undefined; anchors.fill: parent; spacing: 8
                        Rectangle { width: 3; height: parent.height - 8; anchors.verticalCenter: parent.verticalCenter; radius: 1.5; color: island.accent }
                        Column { anchors.verticalCenter: parent.verticalCenter; width: parent.width - 14
                            Text { width: parent.width; elide: Text.ElideRight; text: modelData.summary || ""; color: "white"; font.pixelSize: 12 }
                            Text { width: parent.width; elide: Text.ElideRight; color: island.cDim; font.pixelSize: 10
                                text: modelData.header !== undefined ? "" :
                                      (modelData.allDay ? "Todo el día" : Qt.formatTime(new Date(modelData.start * 1000), "HH:mm") + " – " + Qt.formatTime(new Date(modelData.end * 1000), "HH:mm"))
                                      + (modelData.location ? " · " + modelData.location : "") }
                        }
                    }
                }
                Text { visible: parent.count === 0 && !!tab.cal && !tab.cal.error; anchors.centerIn: parent; text: "Sin eventos próximos"; color: island.cDim; font.pixelSize: 12 }
                Text { visible: !!tab.cal && !!tab.cal.error; anchors.centerIn: parent; width: parent.width - 20; wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter; color: island.cDim; font.pixelSize: 11
                    text: "No se pudo leer el calendario. Revisa la dirección (lápiz arriba)." }
            }
        }
    }
}
