import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import org.kde.plasma.plasma5support as P5
import org.kde.kirigami as Kirigami

Window {
    id: win
    visible: false              // se muestra cuando ya tiene pantalla asignada
    color: "transparent"
    flags: Qt.FramelessWindowHint | (passthrough ? Qt.WindowTransparentForInput : 0)

    // ---- pantalla: la del ratón; si aún no se sabe, la del portátil (eDP) o la primera ----
    property string cursorScreen: ""        // lo informa el script de KWin a través del demonio
    property string placedOn: ""
    readonly property var targetScreen: {
        const s = Qt.application.screens
        let laptop = s[0]
        for (let i = 0; i < s.length; i++) {
            if (s[i].name === cursorScreen) return s[i]
            if (s[i].name.indexOf("eDP") === 0) laptop = s[i]
        }
        return laptop
    }
    // no salta de monitor mientras está abierta o se arrastra algo
    readonly property bool canMove: !expanded && holdCount === 0
    // una superficie layer-shell no cambia de monitor en caliente: hay que ocultarla y volver a mostrarla
    function placeOnScreen() {
        if (!targetScreen || (visible && placedOn === targetScreen.name)) return
        visible = false
        screen = targetScreen
        placedOn = targetScreen.name
        visible = true
    }
    onTargetScreenChanged: if (canMove) placeOnScreen()
    onCanMoveChanged: if (canMove) placeOnScreen()

    // ================= configuración (persistente) =================
    readonly property var defaults: ({
        hour24: true, showSeconds: false, accent: "#ff9f0a", expandOn: "click",
        collapseDelay: 2500, confetti: true, doneSeconds: 12, notifs: true, notifSeconds: 6, passthroughSeconds: 30, lyrics: true,
        limit5h: 0, limitWeek: 0, notchWidth: 210, autoHide: true
    })
    property var cfg: defaults
    function setCfg(k, v) {
        const c = Object.assign({}, cfg); c[k] = v; cfg = c
        saveStore("settings", cfg)
    }

    // ================= estado global =================
    property bool expanded: false
    property bool typing: false
    property int tab: 0
    property string claudeState: "idle"        // idle | working | waiting | done
    property bool dnd: false
    property bool passthrough: false
    property bool moonlight: false             // transmitiendo con Moonlight: se muestra el atajo para salir
    property var players: []                   // todos los reproductores abiertos (primero los que suenan)
    property string mediaSel: ""               // el elegido a mano; "" = automático
    property var media: null                   // objeto del reproductor que se maneja o null
    property real mediaStamp: 0
    property real volume: -1
    property bool muted: false
    property bool volumeFlash: false
    property bool confettiOn: false
    property string toastText: ""
    property string clockText: ""
    property var prevBusy: null
    property int sessionCount: 0
    property var notifHistory: []
    property int notifUnread: 0
    property var notifQueue: []
    property var notif: null
    property real lastNotifId: 0
    readonly property bool bannerOn: notif !== null && !expanded

    readonly property color cBg: "#000000"
    readonly property color cCard: "#1c1c1e"
    readonly property color cCard2: "#2c2c2e"
    readonly property color cDim: "#8e8e93"
    readonly property color cRed: "#ff453a"
    readonly property color cOrange: "#ff9f0a"
    readonly property color cGreen: "#30d158"
    readonly property color accent: cfg.accent
    readonly property color cBlue: "#0a84ff"
    readonly property color stateColor: claudeState === "working" ? cOrange : claudeState === "waiting" ? cBlue : claudeState === "done" ? cGreen : cRed

    // lo que se enseña con la isla cerrada: el elegido si suena y, si no, cualquier otro que suene
    readonly property var liveMedia: media && media.status === "Playing" ? media
                                     : (players.find(p => p.status === "Playing") || null)
    readonly property bool playing: liveMedia !== null

    readonly property int leftCount: 4
    readonly property var tabs: [
        { icon: "multimedia-player-symbolic", file: "MusicTab.qml", tip: "Música" },
        { glyph: "✺", file: "ClaudeTab.qml", tip: "Claude" },
        { icon: "document-edit-symbolic", file: "NotesTab.qml", tip: "Notas y tareas" },
        { icon: "view-calendar-symbolic", file: "HoyTab.qml", tip: "Hoy: clima y calendario" },
        { icon: "applications-all-symbolic", file: "AppsTab.qml", tip: "Aplicaciones" },
        { icon: "edit-paste-symbolic", file: "ClipTab.qml", tip: "Portapapeles" },
        { icon: "notifications-symbolic", file: "NotifTab.qml", tip: "Notificaciones" },
        { glyph: "⚡", file: "SistemaTab.qml", tip: "Sistema y accesos rápidos" },
        { icon: "configure-symbolic", file: "SettingsTab.qml", tip: "Ajustes" }
    ]

    // ---- ocultarse cuando una ventana ocupa su sitio ----
    property string coveredScreens: ""         // pantallas tapadas, separadas por comas (lo informa KWin)
    property bool peek: false                  // asomada porque el ratón ha tocado el borde superior
    readonly property bool covered: cfg.autoHide && coveredScreens.split(",").indexOf(placedOn) >= 0
    // con avisos, volumen, confeti, Moonlight o abierta no se esconde
    readonly property bool tucked: covered && !peek && !expanded && !bannerOn && !volumeFlash && !confettiOn && !moonlight && holdCount === 0
    property real slide: tucked ? 1 : 0
    Behavior on slide { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    Timer { id: hideTimer; interval: 700; onTriggered: win.peek = false }

    // ================= geometría =================
    // ---- tamaño abierto: cada pestaña recuerda el suyo ----
    // Se cambia con el tirador de abajo a la derecha (doble clic: vuelve al de por defecto) y se guarda en cfg.tabSizes.
    readonly property var defaultSizes: ({ "ClaudeTab.qml": { w: 920, h: 580 } })
    readonly property var baseSize: ({ w: 640, h: 384 })
    readonly property var tabSize: (cfg.tabSizes && cfg.tabSizes[tabs[tab].file]) || defaultSizes[tabs[tab].file] || baseSize
    readonly property bool customSize: !!(cfg.tabSizes && cfg.tabSizes[tabs[tab].file])
    property bool resizing: false
    property real dragW: 0                     // tamaño mientras se arrastra el tirador (0 = no se arrastra)
    property real dragH: 0
    readonly property real expW: dragW > 0 ? dragW : clampW(tabSize.w)
    readonly property real expH: dragH > 0 ? dragH : clampH(tabSize.h)
    function clampW(w) { return Math.round(Math.max(520, Math.min(w, (screen ? screen.width : 1920) - 40))) }
    function clampH(h) { return Math.round(Math.max(300, Math.min(h, (screen ? screen.height : 1080) * 0.85))) }
    onExpWChanged: if (expanded) applyGeom()
    onExpHChanged: if (expanded) applyGeom()
    function setTabSize(w, h) {
        const t = Object.assign({}, cfg.tabSizes || {})
        t[tabs[tab].file] = { w: clampW(w), h: clampH(h) }
        setCfg("tabSizes", t)
    }
    function resetTabSize() {
        const t = Object.assign({}, cfg.tabSizes || {})
        delete t[tabs[tab].file]
        setCfg("tabSizes", t)
        toast("Tamaño por defecto")
    }
    readonly property real headH: 34
    readonly property real compactW: volumeFlash && !expanded ? 250 : cfg.notchWidth + (playing ? 125 : 0) + (moonlight ? 190 : 0)
    property real animW: compactW
    property real animH: headH
    Behavior on animW { enabled: !win.resizing; SpringAnimation { spring: 3.4; damping: 0.28; epsilon: 0.3 } }
    Behavior on animH { enabled: !win.resizing; SpringAnimation { spring: 3.4; damping: 0.28; epsilon: 0.3 } }
    property bool hovering: false               // ratón encima: la isla cerrada se ensancha un poco
    onHoveringChanged: applyGeom()
    function applyGeom() {
        animW = expanded ? expW : bannerOn ? 410 : compactW + (hovering ? 12 : 0)
        animH = expanded ? expH : bannerOn ? 82 : headH
    }
    onExpandedChanged: {
        applyGeom()
        if (expanded) openTab(tab)
        else if (media && media.status !== "Playing") { mediaSel = ""; pickMedia() }   // al cerrar, lo parado se suelta
    }
    onBannerOnChanged: applyGeom()
    onCompactWChanged: applyGeom()

    width: Math.max(animW, confettiOn ? 520 : 0)
    height: Math.max(2, animH * (1 - slide), confettiOn ? 280 : 0)

    LayerShell.Window.scope: "dynamic-island"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: expanded ? LayerShell.Window.KeyboardInteractivityOnDemand
                                                      : LayerShell.Window.KeyboardInteractivityNone

    // ================= backend / utilidades =================
    readonly property string dir: Qt.resolvedUrl(".").toString().replace("file://", "")
    property int _n: 0

    P5.DataSource {
        id: sh
        engine: "executable"
        connectedSources: []
        property var cbs: ({})
        onNewData: (source, data) => {
            disconnectSource(source)
            const cb = cbs[source]; delete cbs[source]
            if (cb) cb(data["stdout"] || "")
        }
    }
    function exec(cmd, cb) {
        const c = cmd + " #" + (++_n)
        if (cb) sh.cbs[c] = cb
        sh.connectSource(c)
    }
    function backend(args, cb) { exec("python3 " + dir + "backend.py " + args, cb) }
    function utf8b64(s) { return Qt.btoa(s) }   // Qt.btoa ya codifica en UTF-8
    function loadStore(name, cb) {
        backend("store get " + name, out => { let v = null; try { v = JSON.parse(out) } catch (e) {} cb(v) })
    }
    function saveStore(name, obj) { backend("store set " + name + " '" + utf8b64(JSON.stringify(obj)) + "'") }
    function toast(t) { toastText = t; toastTimer.restart() }
    function closeIsland() { if (holdCount > 0) return; expanded = false; typing = false }
    // mantiene la isla abierta mientras se arrastra algo (y la cierra después si el ratón ya no está encima)
    // Bloqueo por contador: mientras haya un arrastre en curso la isla NO se cierra (destruiría la bandeja
    // mientras el sistema aún usa el elemento arrastrado). Cada +1 debe tener su -1.
    property int holdCount: 0
    function holdOpen(on) {
        holdCount = Math.max(0, holdCount + (on ? 1 : -1))
        if (holdCount > 0) holdWatchdog.restart()
        else { holdWatchdog.stop(); if (expanded && !hh.hovered) collapseTimer.restart() }
    }
    function openClipTray() { tab = tabs.findIndex(t => t.file === "ClipTab.qml"); expanded = true }
    function fmtTok(n) { return n >= 1e6 ? (n / 1e6).toFixed(1) + "M" : n >= 1e3 ? Math.round(n / 1e3) + "k" : String(n) }
    function setVolume(v) {
        v = Math.max(0, Math.min(1.5, v)); volume = v
        exec("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + v.toFixed(2))
    }
    function toggleMute() { muted = !muted; exec("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle") }
    function player(cmd, id) {
        const p = id || (media ? media.player : "")
        if (p) exec("playerctl -p '" + p + "' " + cmd)
    }
    function pickMedia() {
        media = players.find(p => p.player === mediaSel) || players[0] || null
    }
    function selectPlayer(id) { mediaSel = id; pickMedia() }

    function openTab(i) {
        const dir = i > tab ? 1 : i < tab ? -1 : 0
        tab = i
        loader.setSource(tabs[i].file, { island: win })
        if (dir !== 0 && loader.item) {
            tabShift.x = 22 * dir
            tabFade.target = loader.item
            tabIn.restart()
        }
    }
    function pushNotif(n) {
        notifHistory = [n].concat(notifHistory).slice(0, 40)
        if (!cfg.notifs) return
        const onTab = expanded && tabs[tab].file === "NotifTab.qml"
        if (!onTab) notifUnread += 1
        if (expanded) { toast(n.summary || n.app); return }
        notifQueue = notifQueue.concat([n])
        if (notif === null && !gapTimer.running) showNextNotif()
    }
    function showNextNotif() {
        if (notifQueue.length === 0) { notif = null; return }
        notif = notifQueue[0]; notifQueue = notifQueue.slice(1)
        notifTimer.interval = (notif.urgency === 2 ? 2 : 1) * cfg.notifSeconds * 1000
        notifTimer.restart()
    }
    function dismissNotif() { notifTimer.stop(); notif = null; gapTimer.restart() }
    function notifIconSource(n) {
        const i = n.icon || n.desktop || (n.app || "").toLowerCase()
        return i.indexOf("/") === 0 ? "file://" + i : i
    }
    function setPassthrough(on) {
        if (on === passthrough) return
        passthrough = on
        if (on) { if (holdCount === 0) { expanded = false; typing = false }; ptTimer.interval = Math.max(3, cfg.passthroughSeconds) * 1000; ptTimer.restart() }
        else ptTimer.stop()
    }
    function fireConfetti() { confettiOn = true; burstTimer.restart() }

    Component.onCompleted: {
        placeOnScreen()
        loadStore("settings", v => { if (v) cfg = Object.assign({}, defaults, v) })
        lastNotifId = Date.now()
        exec("setsid -f python3 " + dir + "backend.py notifd >/dev/null 2>&1")
        exec("setsid -f python3 " + dir + "backend.py togglesvc >/dev/null 2>&1")
        exec("setsid -f python3 " + dir + "backend.py tickd >/dev/null 2>&1")
        backend("notifs", out => { try { notifHistory = JSON.parse(out) } catch (e) {} })
        clockTimer.start()      // el estado lo lee fileTimer (modo archivo); el respaldo lo arranca useFallback()
    }

    // ================= sondeos =================
    Timer { id: clockTimer; interval: 1000; repeat: true; triggeredOnStart: true
        onTriggered: {
            const now = new Date()
            const t = Qt.formatTime(now, win.cfg.hour24 ? (win.cfg.showSeconds ? "HH:mm:ss" : "HH:mm") : (win.cfg.showSeconds ? "h:mm:ss AP" : "h:mm AP"))
            if (t !== win.clockText) win.clockText = t
            // sin segundos: el siguiente despertar es justo al cambiar el minuto
            interval = win.cfg.showSeconds ? 1000 : Math.max(500, (60 - now.getSeconds()) * 1000 - now.getMilliseconds() + 30)
        } }

    // ---- estado (Claude, música, avisos…) ----
    // Se aplica igual venga del archivo que escribe el demonio (rápido, sin lanzar procesos) o del
    // sistema antiguo de consulta (respaldo).
    property real dndHold: 0                 // tras alternar "No molestar" a mano, ignora el valor del demonio unos segundos
    property real lastMediaTs: 0
    function applyTick(d) {
        win.sessionCount = d.status.count
        win.moonlight = !!d.moonlight
        for (const n of (d.notifs || [])) if (n.id > win.lastNotifId) { win.pushNotif(n); win.lastNotifId = Math.max(win.lastNotifId, n.id) }
        if (d.mediaTs !== win.lastMediaTs) {          // solo se reasigna cuando hay datos nuevos de la música
            win.lastMediaTs = d.mediaTs
            win.mediaStamp = d.mediaTs
            win.players = d.media.players
            // si el elegido se ha cerrado, vuelve a automático
            if (!win.players.some(p => p.player === win.mediaSel)) win.mediaSel = ""
            // en automático se queda fijo en el primero que se muestra, para que no salte solo mientras la usas
            if (win.expanded && win.mediaSel === "" && win.media && win.players.some(p => p.player === win.media.player))
                win.mediaSel = win.media.player
            win.pickMedia()
        }
        const busy = d.status.busy
        if (Date.now() > win.dndHold) win.dnd = d.dnd
        if (d.status.waiting) {
            if (win.claudeState !== "waiting") {
                win.claudeState = "waiting"; doneTimer.stop()
                win.pushNotif({ id: 0, ts: Date.now() / 1000, app: "Claude", icon: "dialog-question", desktop: "",
                    summary: "Claude te espera", urgency: 2,
                    body: d.status.waitingName + (d.status.waitingFor ? " · " + d.status.waitingFor : "") })
            }
            win.prevBusy = busy
            return
        }
        if (win.claudeState === "waiting") win.claudeState = busy ? "working" : "idle"
        if (win.prevBusy === null) win.claudeState = busy ? "working" : "idle"
        else if (busy && !win.prevBusy) { win.claudeState = "working"; doneTimer.stop() }
        else if (!busy && win.prevBusy) {
            win.claudeState = "done"
            doneTimer.interval = win.cfg.doneSeconds * 1000; doneTimer.restart()
            if (win.cfg.confetti) win.fireConfetti()
        }
        win.prevBusy = busy
    }
    function applyVol(v, mu) {
        if (win.volume >= 0 && (Math.abs(v - win.volume) > 0.004 || mu !== win.muted) && !win.expanded) {
            win.volumeFlash = true; flashTimer.restart()
        }
        win.volume = v; win.muted = mu
    }

    // ---- modo archivo: lee ~/.cache/dynamic-island/tick.json (lo escribe `backend.py tickd`) ----
    property bool fileMode: true
    property real fileOkAt: Date.now()      // última lectura válida del archivo
    readonly property string tickPath: "file://" + dir.replace(/\/\.local\/share\/dynamic-island\/$/, "/") + ".cache/dynamic-island/tick.json"
    function readTick() {
        const x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE) return
            let d = null
            if (x.responseText) { try { d = JSON.parse(x.responseText) } catch (e) {} }
            if (d && Date.now() / 1000 - d.ts < 8) {
                win.fileOkAt = Date.now()
                win.applyTick(d)
                win.setPassthrough(!!d.passthrough)
                win.cursorScreen = d.screen || ""
                win.coveredScreens = d.covered || ""
                if (d.volume) win.applyVol(d.volume.v, d.volume.muted)
            }
        }
        x.open("GET", win.tickPath)
        x.send()
    }
    Timer { id: fileTimer; interval: 450; repeat: true; triggeredOnStart: true; running: win.fileMode
        onTriggered: {
            win.readTick()
            // Si Qt bloquea la lectura (falta QML_XHR_ALLOW_FILE_READ=1) la petición ni siquiera termina:
            // se detecta por tiempo, no por error.
            if (Date.now() - win.fileOkAt > 3500) win.useFallback()
        } }

    // ---- respaldo: el sistema antiguo (un proceso por consulta) ----
    function useFallback() {
        if (!fileMode) return
        console.log("tick.json no disponible: uso el sistema de consulta antiguo")
        fileMode = false
        tickTimer.start(); volTimer.start(); retryTimer.restart()
    }
    Timer { id: retryTimer; interval: 60000      // pasado un minuto, vuelve a intentar el modo archivo
        onTriggered: { win.exec("setsid -f python3 " + win.dir + "backend.py tickd >/dev/null 2>&1")
                       tickTimer.stop(); volTimer.stop(); win.fileOkAt = Date.now(); win.fileMode = true } }
    Timer { id: tickTimer; repeat: true; triggeredOnStart: true
        interval: (win.expanded || win.playing || win.claudeState !== "idle" || win.notif !== null) ? 1000 : 2000
        onTriggered: win.backend("tick " + Math.round(win.lastNotifId), out => {
            let d; try { d = JSON.parse(out) } catch (e) { return }
            d.mediaTs = Date.now()
            win.applyTick(d)
        }) }
    // vuelve solo a ser clicable (por si te olvidas de alternarlo)
    Timer { id: ptTimer; onTriggered: win.exec("rm -f \"$HOME/.cache/dynamic-island/passthrough\"") }
    Timer { id: notifTimer; onTriggered: win.dismissNotif() }
    Timer { id: gapTimer; interval: 380; onTriggered: win.showNextNotif() }
    Timer { id: doneTimer; onTriggered: if (win.claudeState === "done") win.claudeState = "idle" }
    Timer { id: burstTimer; interval: 160; onTriggered: confetti.burst() }

    Timer { id: volTimer; interval: 500; repeat: true       // respaldo (el demonio ya trae volumen y "atravesar")
        onTriggered: win.exec("wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null; [ -e \"$HOME/.cache/dynamic-island/passthrough\" ] && echo PASSTHROUGH; true", out => {
            win.setPassthrough(out.indexOf("PASSTHROUGH") !== -1)
            const m = out.match(/Volume:\s*([0-9.]+)/); if (!m) return
            win.applyVol(parseFloat(m[1]), out.indexOf("MUTED") !== -1)
        }) }
    Timer { id: flashTimer; interval: 1700; onTriggered: win.volumeFlash = false }
    Timer { id: toastTimer; interval: 1800; onTriggered: win.toastText = "" }

    Timer { id: collapseTimer; interval: win.cfg.collapseDelay
        onTriggered: if (!win.typing && win.holdCount === 0) win.expanded = false }
    // seguridad: si un arrastre se pierde sin avisar, suelta el bloqueo a los 90 s
    Timer { id: holdWatchdog; interval: 90000; onTriggered: { win.holdCount = 0; if (win.expanded && !hh.hovered) collapseTimer.restart() } }
    Timer { id: expandTimer; interval: 140; onTriggered: win.expanded = true }

    // ================= UI =================
    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.closeIsland()
        HoverHandler {
            onHoveredChanged: {
                if (hovered) { hideTimer.stop(); win.peek = true }
                else hideTimer.restart()
            }
        }

        // ---- la isla ----
        Item {
            id: notch
            width: win.animW
            height: win.animH
            anchors.top: parent.top
            anchors.topMargin: -win.animH * win.slide
            anchors.horizontalCenter: parent.horizontalCenter

            opacity: win.passthrough ? 0.35 : 1
            Behavior on opacity { NumberAnimation { duration: 160 } }
            property real r: win.expanded ? 30 : 17
            Behavior on r { NumberAnimation { duration: 260 } }

            // sombra de color del estado (sutil)
            Rectangle {
                anchors.fill: parent; anchors.topMargin: -notch.r
                anchors.margins: -1
                radius: notch.r + 1
                color: "transparent"
                border.width: 1
                border.color: Qt.rgba(win.stateColor.r, win.stateColor.g, win.stateColor.b, 0.35)
                Behavior on border.color { ColorAnimation { duration: 400 } }
                opacity: 0.9
            }
            // fondo: esquinas redondeadas solo abajo (queda pegada al borde superior)
            Item {
                anchors.fill: parent
                clip: true
                Rectangle {
                    y: -notch.r; width: parent.width; height: parent.height + notch.r
                    radius: notch.r
                    // cerrada, negro puro (se funde con el borde de la pantalla); abierta, un degradado muy suave
                    gradient: Gradient {
                        GradientStop { position: 0; color: win.cBg }
                        GradientStop { position: 1; color: win.expanded ? "#101015" : win.cBg }
                    }
                }
            }

            // destello que recorre el borde de abajo mientras Claude trabaja.
            // Va a ráfagas (1,3 s de cada 3,2 s) para no tener la isla redibujándose sin parar.
            Item {
                id: sweep
                readonly property bool on: win.claudeState === "working" && !win.tucked
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.leftMargin: notch.r * 0.8; anchors.rightMargin: notch.r * 0.8
                height: 1.5
                clip: true
                visible: on
                Rectangle {
                    id: sweepLight
                    width: parent.width * 0.45; height: parent.height
                    x: -width
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 0.5; color: win.stateColor }
                        GradientStop { position: 1; color: "transparent" }
                    }
                }
                NumberAnimation { id: sweepRun; target: sweepLight; property: "x"
                    from: -sweepLight.width; to: sweep.width; duration: 1300; easing.type: Easing.InOutSine }
                Timer { running: sweep.on; interval: 3200; repeat: true; triggeredOnStart: true; onTriggered: sweepRun.restart() }
            }

            // al arrastrar algo hacia la isla cerrada, se abre sola en la bandeja
            DropArea {
                anchors.fill: parent
                onEntered: drag => { if (!win.expanded && (drag.hasUrls || drag.hasText)) win.openClipTray(); drag.accepted = false }
            }

            HoverHandler {
                id: hh
                onHoveredChanged: {
                    win.hovering = hovered
                    if (hovered) {
                        collapseTimer.stop()
                        if (win.cfg.expandOn === "hover" && !win.expanded) expandTimer.restart()
                    } else {
                        expandTimer.stop()
                        if (win.expanded) collapseTimer.restart()
                    }
                }
            }

            // ---- cabecera (siempre visible) ----
            Item {
                id: header
                width: parent.width; height: win.headH

                // reloj + luz de estado
                Item {
                    id: cluster
                    anchors.centerIn: parent
                    width: clockRow.width; height: parent.height
                    opacity: (win.volumeFlash && !win.expanded) || win.bannerOn ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                    Row {
                        id: clockRow
                        anchors.centerIn: parent
                        spacing: 9
                        Text {
                            visible: win.moonlight && !win.expanded
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Salir: Ctrl+Alt+Shift+Q"; color: win.accent
                            font.pixelSize: 12; font.weight: Font.DemiBold
                        }
                        Kirigami.Icon {
                            visible: win.dnd
                            anchors.verticalCenter: parent.verticalCenter
                            width: 13; height: 13; isMask: true; color: win.cDim
                            source: "notifications-disabled-symbolic"
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: win.clockText; color: "white"
                            font.pixelSize: 15; font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                        }
                        Item {
                            width: 14; height: 14
                            anchors.verticalCenter: parent.verticalCenter
                            Rectangle { // halo
                                id: halo
                                anchors.centerIn: parent
                                width: 14; height: 14; radius: 7
                                color: win.stateColor
                                // Pulso con temporizador: solo hay fotogramas durante ~0,4 s de cada 1,4 s
                                // (una animación infinita obliga a redibujar la isla a 60 fps sin parar).
                                property bool beat: false
                                readonly property bool active: win.claudeState === "working" || win.claudeState === "waiting"
                                scale: active && beat ? 1.9 : 1.0
                                opacity: active ? (beat ? 0.06 : 0.45) : 0.35
                                Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutQuad } }
                                Behavior on opacity { NumberAnimation { duration: 420 } }
                                Timer { running: halo.active; interval: 1400; repeat: true; onTriggered: halo.beat = !halo.beat }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 9; height: 9; radius: 4.5
                                color: win.stateColor
                                Behavior on color { ColorAnimation { duration: 350 } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -6
                        cursorShape: Qt.PointingHandCursor
                        onClicked: win.expanded = !win.expanded
                    }
                }

                // zona clicable del resto de la cabecera (compacta): expandir
                MouseArea {
                    anchors.fill: parent
                    z: -1
                    visible: !win.expanded
                    onClicked: win.expanded = true
                }

                // música en modo compacto
                Rectangle {
                    id: miniArt
                    visible: opacity > 0.01
                    opacity: win.playing && !win.expanded && !win.volumeFlash && !win.bannerOn ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                    x: 10; y: (header.height - height) / 2
                    width: 22; height: 22; radius: 6; color: win.cCard2; clip: true
                    Image { anchors.fill: parent; source: win.liveMedia ? win.liveMedia.art : ""
                        fillMode: Image.PreserveAspectCrop; asynchronous: true }
                }
                Row {
                    id: miniBars
                    visible: miniArt.visible
                    opacity: miniArt.opacity
                    spacing: 2.5
                    anchors.right: parent.right; anchors.rightMargin: 14
                    y: (header.height - 16) / 2
                    Repeater {
                        model: 4
                        Rectangle {
                            width: 3; radius: 1.5; color: win.accent
                            anchors.bottom: parent.bottom
                            property bool up: false
                            height: up ? 6 + (index * 5 + Math.floor(Math.random() * 6)) % 10 : 4
                            Behavior on height { NumberAnimation { duration: 140 } }
                            Timer { running: miniBars.visible && win.playing; interval: 520 + index * 90; repeat: true
                                onTriggered: parent.up = !parent.up }
                        }
                    }
                }

                // botón de silencio (compacto, junto a la música)
                IconBtn {
                    visible: miniArt.visible
                    opacity: miniArt.opacity
                    size: 14
                    round: true
                    anchors.right: miniBars.left; anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    icon: win.muted || win.volume <= 0 ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                    tint: win.muted ? win.cRed : "white"
                    active: win.muted
                    activeColor: "#33ff453a"
                    onClicked: win.toggleMute()
                }

                // volumen (compacto)
                Item {
                    anchors.fill: parent
                    visible: opacity > 0.01
                    opacity: win.volumeFlash && !win.expanded && !win.bannerOn ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    Kirigami.Icon {
                        x: 14; anchors.verticalCenter: parent.verticalCenter
                        width: 16; height: 16; isMask: true; color: "white"
                        source: win.muted || win.volume <= 0 ? "audio-volume-muted-symbolic"
                              : win.volume < 0.34 ? "audio-volume-low-symbolic"
                              : win.volume < 0.67 ? "audio-volume-medium-symbolic" : "audio-volume-high-symbolic"
                    }
                    Rectangle {
                        x: 40; width: parent.width - 40 - 56; height: 6; radius: 3
                        anchors.verticalCenter: parent.verticalCenter; color: "#33ffffff"
                        Rectangle { width: parent.width * Math.min(1, win.muted ? 0 : win.volume / 1.0)
                            height: parent.height; radius: 3; color: "white"
                            Behavior on width { NumberAnimation { duration: 120 } } }
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter
                        text: win.muted ? "off" : Math.round(win.volume * 100) + "%"
                        color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold
                    }
                }

                // pestañas (modo expandido)
                // la pestaña activa se marca con una píldora que se desliza con muelle de una a otra
                Rectangle {
                    id: tabPill
                    // depende de los count para recalcularse cuando los Repeater ya han creado sus botones
                    readonly property Item btn: leftRep.count > 0 && rightRep.count > 0
                        ? (win.tab < win.leftCount ? leftRep.itemAt(win.tab) : rightRep.itemAt(win.tab - win.leftCount))
                        : null
                    // mientras la isla se abre, la píldora sigue a su botón sin muelle (si no, se quedaría atrás)
                    readonly property bool settled: win.expanded && Math.abs(win.animW - win.expW) < 1
                    x: btn ? btn.parent.x + btn.x : 0
                    y: btn ? btn.parent.y + btn.y : 0
                    width: btn ? btn.width : 0
                    height: btn ? btn.height : 0
                    radius: 9
                    color: Qt.rgba(1, 1, 1, 0.13)
                    border.width: 1
                    border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.45)
                    opacity: win.expanded && btn ? 1 : 0; visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 220 } }
                    Behavior on x { enabled: tabPill.settled; SpringAnimation { spring: 4.2; damping: 0.34; epsilon: 0.25 } }
                    Behavior on width { enabled: tabPill.settled; SpringAnimation { spring: 4.2; damping: 0.34; epsilon: 0.25 } }
                }
                Row {
                    id: leftTabs
                    anchors.left: parent.left; anchors.leftMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    opacity: win.expanded ? 1 : 0; visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 220 } }
                    Repeater {
                        id: leftRep
                        model: win.leftCount
                        IconBtn {
                            required property int index
                            icon: win.tabs[index].icon || ""; glyph: win.tabs[index].glyph || ""
                            tint: win.tab === index ? "white" : win.cDim
                            active: win.tab === index
                            activeColor: "transparent"   // el fondo lo pone la píldora
                            onClicked: win.openTab(index)
                        }
                    }
                }
                Row {
                    id: rightTabs
                    anchors.right: parent.right; anchors.rightMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    opacity: win.expanded ? 1 : 0; visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 220 } }
                    Repeater {
                        id: rightRep
                        model: win.tabs.length - win.leftCount
                        IconBtn {
                            required property int index
                            badge: win.tabs[index + win.leftCount].file === "NotifTab.qml" && win.notifUnread > 0
                            icon: win.tabs[index + win.leftCount].icon || ""; glyph: win.tabs[index + win.leftCount].glyph || ""
                            tint: win.tab === index + win.leftCount ? "white" : win.cDim
                            active: win.tab === index + win.leftCount
                            activeColor: "transparent"   // el fondo lo pone la píldora
                            onClicked: win.openTab(index + win.leftCount)
                        }
                    }
                }
            }

            // ---- banner de notificación ----
            Item {
                id: banner
                anchors.fill: parent
                visible: opacity > 0.01
                opacity: win.bannerOn ? 1 : 0
                Behavior on opacity { SequentialAnimation { PauseAnimation { duration: win.bannerOn ? 120 : 0 }
                    NumberAnimation { duration: 180 } } }
                readonly property var n: win.notif || ({ app: "", summary: "", body: "", icon: "" })

                Rectangle {
                    x: 16; y: 14; width: 44; height: 44; radius: 12; color: win.cCard2
                    Kirigami.Icon { anchors.centerIn: parent; width: 30; height: 30
                        source: win.notif ? win.notifIconSource(banner.n) : ""
                        fallback: "preferences-desktop-notification" }
                }
                Column {
                    x: 72; y: 11; width: parent.width - 72 - 40; spacing: 1
                    Text { text: banner.n.app; color: win.cDim; font.pixelSize: 10; font.capitalization: Font.AllUppercase
                        elide: Text.ElideRight; width: parent.width }
                    Text { text: banner.n.summary; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold
                        elide: Text.ElideRight; width: parent.width }
                    Text { text: banner.n.body; color: "#c7c7cc"; font.pixelSize: 12; elide: Text.ElideRight
                        maximumLineCount: 2; wrapMode: Text.Wrap; width: parent.width }
                }
                Rectangle { visible: win.notifQueue.length > 0; anchors.right: parent.right; anchors.rightMargin: 14
                    y: 14; height: 18; width: moreTxt.width + 12; radius: 9; color: win.accent
                    Text { id: moreTxt; anchors.centerIn: parent; text: "+" + win.notifQueue.length
                        color: "black"; font.pixelSize: 10; font.bold: true } }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: { win.dismissNotif(); win.openTab(win.tabs.findIndex(t => t.file === "NotifTab.qml")); win.notifUnread = 0; win.expanded = true } }
            }

            // ---- contenido de la pestaña ----
            Loader {
                id: loader
                anchors.top: header.bottom
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.margins: 14; anchors.topMargin: 6
                active: win.expanded
                opacity: win.expanded ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { SequentialAnimation { PauseAnimation { duration: win.expanded ? 130 : 0 }
                    NumberAnimation { duration: 200 } } }
                // al abrir, el contenido crece un poco desde arriba
                transformOrigin: Item.Top
                scale: win.expanded ? 1 : 0.96
                Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                transform: Translate { id: tabShift }
                ParallelAnimation {
                    id: tabIn
                    NumberAnimation { target: tabShift; property: "x"; to: 0; duration: 280; easing.type: Easing.OutCubic }
                    NumberAnimation { id: tabFade; property: "opacity"; from: 0; to: 1; duration: 220 }
                }
            }

            // ---- tirador para cambiar el tamaño de la pestaña abierta ----
            // La isla está centrada, así que el ancho se calcula desde el centro: el borde sigue al ratón por los dos lados.
            Item {
                id: grip
                z: 20
                width: 26; height: 26
                anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.rightMargin: 4; anchors.bottomMargin: 4
                visible: opacity > 0.01
                opacity: win.expanded ? (gma.containsMouse || gma.pressed ? 1 : 0.35) : 0
                Behavior on opacity { NumberAnimation { duration: 160 } }
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        width: 2; height: 6 + index * 5; radius: 1
                        color: gma.pressed ? win.accent : "white"
                        rotation: 45
                        x: parent.width - 9 - index * 4.2; y: parent.height - height - 3 + index * 1.2
                        transformOrigin: Item.Bottom
                    }
                }
                MouseArea {
                    id: gma
                    anchors.fill: parent; anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.SizeFDiagCursor
                    property real offX: 0
                    property real offY: 0
                    onPressed: m => {
                        const p = mapToItem(win.contentItem, m.x, m.y)
                        offX = win.expW - 2 * (p.x - win.width / 2)
                        offY = win.expH - p.y
                        win.holdCount++
                        win.resizing = true
                        win.dragW = win.expW; win.dragH = win.expH
                    }
                    onPositionChanged: m => {
                        if (!pressed) return
                        const p = mapToItem(win.contentItem, m.x, m.y)
                        win.dragW = win.clampW(2 * (p.x - win.width / 2) + offX)
                        win.dragH = win.clampH(p.y + offY)
                    }
                    onReleased: {
                        win.setTabSize(win.dragW, win.dragH)
                        win.dragW = 0; win.dragH = 0
                        win.resizing = false
                        win.holdCount = Math.max(0, win.holdCount - 1)
                    }
                    onCanceled: { win.dragW = 0; win.dragH = 0; win.resizing = false; win.holdCount = Math.max(0, win.holdCount - 1) }
                    onDoubleClicked: win.resetTabSize()
                }
            }
            // pista junto al tirador (y el tamaño mientras se arrastra)
            Rectangle {
                z: 20
                visible: opacity > 0.01
                opacity: win.expanded && (gma.containsMouse || gma.pressed) ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }
                anchors.right: grip.left; anchors.rightMargin: 4
                anchors.verticalCenter: grip.verticalCenter
                height: 22; radius: 11; width: gripTxt.width + 18
                color: win.cCard2
                Text {
                    id: gripTxt
                    anchors.centerIn: parent
                    color: "white"; font.pixelSize: 11
                    text: gma.pressed ? Math.round(win.expW) + " × " + Math.round(win.expH)
                        : "Arrastra: tamaño de «" + win.tabs[win.tab].tip.split(":")[0] + "»" + (win.customSize ? " · doble clic: por defecto" : "")
                }
            }

            // aviso
            Rectangle {
                visible: win.toastText !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: 10
                height: 26; width: toastLbl.width + 24; radius: 13; color: win.cCard2
                Text { id: toastLbl; anchors.centerIn: parent; text: win.toastText; color: "white"; font.pixelSize: 12 }
            }
        }

        // ---- confeti (sobre toda la ventana) ----
        Confetti {
            id: confetti
            anchors.fill: parent
            originX: width / 2
            originY: win.animH
            onFinished: win.confettiOn = false
        }
    }
}
