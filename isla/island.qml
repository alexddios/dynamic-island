import QtQuick
import QtQuick.Window
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Controls.Basic as QC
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

    // ---- paleta: fondo negro, tarjetas de cristal (translúcidas) y los colores del sistema ----
    readonly property color cBg: "#000000"
    readonly property color cCard: Qt.rgba(1, 1, 1, 0.065)
    readonly property color cCard2: Qt.rgba(1, 1, 1, 0.11)
    readonly property color cSolid: "#16161a"           // tarjeta opaca, para lo que tapa otra cosa
    readonly property color cLine: Qt.rgba(1, 1, 1, 0.09)
    readonly property color cDim: "#8e8e93"
    readonly property color cRed: "#ff453a"
    readonly property color cOrange: "#ff9f0a"
    readonly property color cGreen: "#30d158"
    readonly property color accent: cfg.accent
    readonly property color cBlue: "#0a84ff"
    readonly property color stateColor: claudeState === "working" ? cOrange : claudeState === "waiting" ? cBlue : claudeState === "done" ? cGreen : cRed
    readonly property bool claudeAct: claudeState !== "idle"
    readonly property string stateText: claudeState === "working" ? "Trabajando" : claudeState === "waiting" ? "Te espera"
                                      : claudeState === "done" ? "Listo" : sessionCount > 0 ? "En reposo" : "Sin sesiones"
    // luz ambiental de la isla abierta: el acento arriba y el estado de Claude abajo (cambia de color con suavidad)
    property color glowA: accent
    property color glowB: claudeAct ? stateColor : "#5e5ce6"
    Behavior on glowA { ColorAnimation { duration: 600 } }
    Behavior on glowB { ColorAnimation { duration: 600 } }

    // lo que se enseña con la isla cerrada: el elegido si suena y, si no, cualquier otro que suene
    readonly property var liveMedia: media && media.status === "Playing" ? media
                                     : (players.find(p => p.status === "Playing") || null)
    readonly property bool playing: liveMedia !== null

    readonly property var tabs: [
        { icon: "go-home-symbolic", file: "HomeTab.qml", label: "Inicio" },
        { glyph: "✺", file: "ClaudeTab.qml", label: "Claude" },
        { icon: "multimedia-player-symbolic", file: "MusicTab.qml", label: "Música" },
        { icon: "document-edit-symbolic", file: "NotesTab.qml", label: "Notas" },
        { icon: "view-calendar-symbolic", file: "HoyTab.qml", label: "Hoy" },
        { icon: "applications-all-symbolic", file: "AppsTab.qml", label: "Apps" },
        { icon: "edit-paste-symbolic", file: "ClipTab.qml", label: "Portapapeles" },
        { icon: "notifications-symbolic", file: "NotifTab.qml", label: "Avisos" },
        { glyph: "⚡", file: "SistemaTab.qml", label: "Sistema" },
        { icon: "configure-symbolic", file: "SettingsTab.qml", label: "Ajustes" }
    ]
    function tabIndex(file) { return tabs.findIndex(t => t.file === file) }

    // fecha larga para la cabecera
    property string dateText: ""
    readonly property var dayNames: ["domingo", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado"]
    readonly property var monthNames: ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto",
                                       "septiembre", "octubre", "noviembre", "diciembre"]
    function fmtDate(d) {
        const n = dayNames[d.getDay()]
        return n.charAt(0).toUpperCase() + n.slice(1) + ", " + d.getDate() + " de " + monthNames[d.getMonth()]
    }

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
    // Tirador abajo a la derecha (doble clic: tamaño por defecto). Se guarda en cfg.tabSizes2: otra clave que la
    // versión anterior, porque aquí hay barra lateral y los tamaños no valen igual.
    readonly property var defaultSizes: ({
        "HomeTab.qml": { w: 980, h: 560 },
        "ClaudeTab.qml": { w: 1100, h: 640 },
        "MusicTab.qml": { w: 880, h: 480 },
        "HoyTab.qml": { w: 1000, h: 560 }
    })
    readonly property var baseSize: ({ w: 860, h: 480 })
    readonly property var sizes: cfg.tabSizes2 || ({})
    readonly property var tabSize: sizes[tabs[tab].file] || defaultSizes[tabs[tab].file] || baseSize
    readonly property bool customSize: !!sizes[tabs[tab].file]
    property bool resizing: false
    property real dragW: 0                     // tamaño mientras se arrastra el tirador (0 = no se arrastra)
    property real dragH: 0
    readonly property real expW: dragW > 0 ? dragW : clampW(tabSize.w)
    readonly property real expH: dragH > 0 ? dragH : clampH(tabSize.h)
    function clampW(w) { return Math.round(Math.max(700, Math.min(w, (screen ? screen.width : 1920) - 90))) }
    function clampH(h) { return Math.round(Math.max(440, Math.min(h, (screen ? screen.height : 1080) * 0.85))) }
    onExpWChanged: if (expanded) applyGeom()
    onExpHChanged: if (expanded) applyGeom()
    function setTabSize(w, h) {
        const t = Object.assign({}, sizes)
        t[tabs[tab].file] = { w: clampW(w), h: clampH(h) }
        setCfg("tabSizes2", t)
    }
    function resetTabSize() {
        const t = Object.assign({}, sizes)
        delete t[tabs[tab].file]
        setCfg("tabSizes2", t)
        toast("Tamaño por defecto")
    }
    readonly property real headH: 34           // alto de la isla cerrada
    readonly property real topH: 56            // cabecera de la isla abierta
    readonly property real sideW: animW >= 780 ? 156 : 56      // barra lateral: con nombres, o solo iconos si es estrecha

    // ---- actividades en directo (isla cerrada) ----
    // Si Claude está haciendo algo y además suena música, la música se separa en una burbuja a la derecha.
    readonly property bool bubbleOn: playing && claudeAct && !moonlight && !expanded && !bannerOn && !tucked
    readonly property real bubbleSize: 30
    readonly property real compactW: volumeFlash && !expanded ? 260
        : cfg.notchWidth + (claudeAct ? 150 : 0) + (playing && !claudeAct ? 125 : 0) + (moonlight ? 190 : 0)
    property real animW: compactW
    property real animH: headH
    Behavior on animW { enabled: !win.resizing; SpringAnimation { spring: 3.4; damping: 0.28; epsilon: 0.3 } }
    Behavior on animH { enabled: !win.resizing; SpringAnimation { spring: 3.4; damping: 0.28; epsilon: 0.3 } }
    property bool hovering: false               // ratón encima: la isla cerrada se ensancha un poco
    onHoveringChanged: applyGeom()
    function applyGeom() {
        animW = expanded ? expW : bannerOn ? 440 : compactW + (hovering ? 12 : 0)
        animH = expanded ? expH : bannerOn ? 86 : headH
    }
    onExpandedChanged: {
        applyGeom()
        if (expanded) { openTab(tab); root.forceActiveFocus() }
        else if (media && media.status !== "Playing") { mediaSel = ""; pickMedia() }   // al cerrar, lo parado se suelta
    }
    onBannerOnChanged: applyGeom()
    onCompactWChanged: applyGeom()

    // cuánto lleva Claude trabajando (se ve en la isla cerrada; esperar tu respuesta no lo pone a cero)
    property real workSince: 0
    property real nowSec: Date.now() / 1000
    onClaudeStateChanged: {
        if (claudeState === "working" && workSince === 0) workSince = Date.now() / 1000
        else if (claudeState === "idle" || claudeState === "done") workSince = 0
        nowSec = Date.now() / 1000
    }
    readonly property string elapsedText: {
        const t = Math.max(0, Math.floor(nowSec - workSince))
        const h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), s = String(t % 60).padStart(2, "0")
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + s : m + ":" + s
    }
    function elapsed() { return elapsedText }
    // Avanza cada segundo mientras se vea: con la isla abierta o cerrada (no escondida), y también mientras te espera.
    // (Antes solo corría con la isla cerrada: abierta se quedaba parado.)
    Timer { running: (win.claudeState === "working" || win.claudeState === "waiting") && win.workSince > 0 && (win.expanded || !win.tucked)
        interval: 1000; repeat: true; triggeredOnStart: true
        onTriggered: win.nowSec = Date.now() / 1000 }

    // margen alrededor para la sombra (solo con la isla grande) y sitio para la burbuja de música
    readonly property real padS: animH > 120 ? 40 : 0
    readonly property real bubbleRoom: bubbleOn ? 2 * (bubbleSize + 10) : 0

    width: Math.max(animW + 2 * padS + bubbleRoom, confettiOn ? 520 : 0)
    height: Math.max(2, animH * (1 - slide) + padS, confettiOn ? 280 : 0)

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
    function openClipTray() { tab = tabIndex("ClipTab.qml"); expanded = true }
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
        if (loader.item) {                         // entra desde el lado de la barra donde está la pestaña nueva
            tabShift.y = 16 * dir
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
            const dt = win.fmtDate(now)
            if (dt !== win.dateText) win.dateText = dt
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

    // ---- chip de la cabecera (estado de Claude, música, volumen…) ----
    component Chip: Rectangle {
        id: chip
        property string icon: ""
        property string glyph: ""
        property string art: ""
        property string label: ""
        property color tint: "white"
        property real maxLabelW: 220
        signal clicked()
        signal wheel(real dy)
        height: 30; radius: 15
        width: chipRow.width + 22
        color: cma.containsMouse ? win.cCard2 : win.cCard
        border.width: 1; border.color: win.cLine
        Behavior on color { ColorAnimation { duration: 120 } }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 7
            Rectangle {
                visible: chip.art !== ""
                width: 18; height: 18; radius: 5; clip: true; color: win.cCard2
                anchors.verticalCenter: parent.verticalCenter
                Image { anchors.fill: parent; source: chip.art; fillMode: Image.PreserveAspectCrop; asynchronous: true }
            }
            Kirigami.Icon {
                visible: chip.icon !== ""
                width: 15; height: 15; isMask: true; color: chip.tint; source: chip.icon
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: chip.glyph !== ""
                text: chip.glyph; color: chip.tint; font.pixelSize: 14; font.weight: Font.Bold
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: chip.label; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold
                width: Math.min(implicitWidth, chip.maxLabelW); elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        MouseArea {
            id: cma
            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: chip.clicked()
            onWheel: w => chip.wheel(w.angleDelta.y)
        }
    }

    Item {
        id: root
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: win.closeIsland()
        // con la isla abierta: 1…9 y 0 eligen pestaña; Ctrl+Tab y Ctrl+Mayús+Tab, la siguiente y la anterior
        Keys.onPressed: e => {
            if (!win.expanded || win.typing) return
            const ctrl = (e.modifiers & Qt.ControlModifier) !== 0
            if (!ctrl && e.key >= Qt.Key_1 && e.key <= Qt.Key_9 && e.key - Qt.Key_1 < win.tabs.length) {
                win.openTab(e.key - Qt.Key_1); e.accepted = true
            } else if (!ctrl && e.key === Qt.Key_0 && win.tabs.length >= 10) {
                win.openTab(9); e.accepted = true
            } else if (ctrl && e.key === Qt.Key_Tab) {
                win.openTab((win.tab + 1) % win.tabs.length); e.accepted = true
            } else if (ctrl && e.key === Qt.Key_Backtab) {
                win.openTab((win.tab + win.tabs.length - 1) % win.tabs.length); e.accepted = true
            }
        }
        HoverHandler {
            onHoveredChanged: {
                if (hovered) { hideTimer.stop(); win.peek = true }
                else hideTimer.restart()
            }
        }

        // ---- sombra: con la isla abierta, flota sobre las ventanas ----
        Rectangle {
            id: shadowSrc
            visible: false
            x: notch.x; y: -notch.r
            width: notch.width; height: notch.height + notch.r
            radius: notch.r; color: "black"
        }
        MultiEffect {
            source: shadowSrc
            anchors.fill: shadowSrc
            visible: win.padS > 0 && !win.passthrough
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: 0.8
            shadowBlur: 1.0
            blurMax: 40
            shadowVerticalOffset: 12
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
            property real r: win.expanded ? 28 : 17
            Behavior on r { NumberAnimation { duration: 260 } }
            readonly property bool big: win.animH > 120

            // fondo: esquinas redondeadas solo abajo (queda pegada al borde superior)
            Item {
                id: bg
                anchors.fill: parent
                clip: true
                Rectangle {
                    y: -notch.r; width: parent.width; height: parent.height + notch.r
                    radius: notch.r; color: win.cBg
                }
                // luz ambiental: dos focos de color muy difuminados. Son estáticos (solo cambian de color),
                // así que no obligan a redibujar la isla.
                Shape {
                    anchors.fill: parent
                    visible: opacity > 0.01
                    opacity: win.expanded ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 450 } }
                    ShapePath {
                        strokeWidth: -1; strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: bg.width * 0.08; centerY: -bg.height * 0.1
                            centerRadius: Math.max(bg.width, bg.height) * 0.62
                            focalX: centerX; focalY: centerY
                            GradientStop { position: 0; color: Qt.rgba(win.glowA.r, win.glowA.g, win.glowA.b, 0.30) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        startX: 0; startY: 0
                        PathLine { x: bg.width; y: 0 }
                        PathLine { x: bg.width; y: bg.height }
                        PathLine { x: 0; y: bg.height }
                        PathLine { x: 0; y: 0 }
                    }
                    ShapePath {
                        strokeWidth: -1; strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: bg.width * 0.95; centerY: bg.height * 1.08
                            centerRadius: Math.max(bg.width, bg.height) * 0.6
                            focalX: centerX; focalY: centerY
                            GradientStop { position: 0; color: Qt.rgba(win.glowB.r, win.glowB.g, win.glowB.b, 0.26) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        startX: 0; startY: 0
                        PathLine { x: bg.width; y: 0 }
                        PathLine { x: bg.width; y: bg.height }
                        PathLine { x: 0; y: bg.height }
                        PathLine { x: 0; y: 0 }
                    }
                }
                // borde fino: cerrada, del color del estado de Claude; abierta, una línea de cristal
                Rectangle {
                    y: -notch.r; width: parent.width; height: parent.height + notch.r
                    radius: notch.r; color: "transparent"
                    border.width: 1
                    border.color: notch.big ? win.cLine
                        : Qt.rgba(win.stateColor.r, win.stateColor.g, win.stateColor.b, win.claudeAct ? 0.5 : 0.28)
                    Behavior on border.color { ColorAnimation { duration: 400 } }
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

            // ======================= CERRADA =======================
            Item {
                id: compact
                width: parent.width; height: win.headH
                opacity: win.expanded || win.bannerOn ? 0 : 1
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: 150 } }

                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: win.expanded = true }

                // ---- actividad de Claude (a la izquierda): icono que gira a ráfagas, estado y tiempo ----
                Row {
                    id: activity
                    x: 15; anchors.verticalCenter: parent.verticalCenter
                    spacing: 7
                    opacity: win.claudeAct && !win.volumeFlash ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { NumberAnimation { duration: 220 } }
                    Text {
                        id: spark
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.claudeState === "done" ? "✓" : "✺"
                        color: win.stateColor; font.pixelSize: 16; font.weight: Font.Bold
                        Behavior on color { ColorAnimation { duration: 350 } }
                        property bool beat: false
                        scale: win.claudeState === "waiting" && beat ? 1.3 : 1
                        Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.OutBack } }
                        RotationAnimation on rotation { id: spin; running: false; from: 0; to: 360; duration: 900; easing.type: Easing.InOutCubic }
                        Timer { running: activity.visible && !win.tucked && (win.claudeState === "working" || win.claudeState === "waiting")
                            interval: win.claudeState === "working" ? 2400 : 1200; repeat: true; triggeredOnStart: true
                            onTriggered: { if (win.claudeState === "working") spin.restart(); else spark.beat = !spark.beat } }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.stateText; color: "white"; font.pixelSize: 13; font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: win.claudeState !== "done" && win.workSince > 0
                        text: win.elapsed(); color: win.stateColor
                        font.pixelSize: 13; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
                    }
                }

                // ---- reloj (en el centro; a la derecha si hay actividad de Claude) ----
                Row {
                    id: cluster
                    anchors.verticalCenter: parent.verticalCenter
                    x: win.claudeAct ? parent.width - width - 16 : (parent.width - width) / 2
                    Behavior on x { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    spacing: 9
                    opacity: win.volumeFlash ? 0 : 1
                    Behavior on opacity { NumberAnimation { duration: 150 } }
                    Text {
                        visible: win.moonlight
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
                    Item {              // luz de estado (sin actividad: con actividad ya se ve a la izquierda)
                        visible: !win.claudeAct
                        width: 14; height: 14
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle { anchors.centerIn: parent; width: 14; height: 14; radius: 7; color: win.stateColor; opacity: 0.3 }
                        Rectangle { anchors.centerIn: parent; width: 9; height: 9; radius: 4.5; color: win.stateColor
                            Behavior on color { ColorAnimation { duration: 350 } } }
                    }
                }

                // ---- música dentro de la isla (cuando no hay actividad de Claude) ----
                Rectangle {
                    id: miniArt
                    visible: opacity > 0.01
                    opacity: win.playing && !win.claudeAct && !win.volumeFlash ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 200 } }
                    x: 10; y: (parent.height - height) / 2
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
                    y: (parent.height - 16) / 2
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            width: 3; radius: 1.5; color: win.accent
                            anchors.bottom: parent.bottom
                            property bool up: false
                            height: up ? 6 + (index * 5 + Math.floor(Math.random() * 6)) % 10 : 4
                            Behavior on height { NumberAnimation { duration: 140 } }
                            Timer { running: miniBars.visible && win.playing && !win.tucked; interval: 520 + index * 90; repeat: true
                                onTriggered: parent.up = !parent.up }
                        }
                    }
                }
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

                // ---- volumen ----
                Item {
                    anchors.fill: parent
                    visible: opacity > 0.01
                    opacity: win.volumeFlash ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    Kirigami.Icon {
                        x: 15; anchors.verticalCenter: parent.verticalCenter
                        width: 16; height: 16; isMask: true; color: "white"
                        source: win.muted || win.volume <= 0 ? "audio-volume-muted-symbolic"
                              : win.volume < 0.34 ? "audio-volume-low-symbolic"
                              : win.volume < 0.67 ? "audio-volume-medium-symbolic" : "audio-volume-high-symbolic"
                    }
                    Rectangle {
                        x: 42; width: parent.width - 42 - 58; height: 6; radius: 3
                        anchors.verticalCenter: parent.verticalCenter; color: "#33ffffff"
                        Rectangle { width: parent.width * Math.min(1, win.muted ? 0 : win.volume)
                            height: parent.height; radius: 3; color: win.muted ? win.cDim : win.accent
                            Behavior on width { NumberAnimation { duration: 120 } } }
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: 15; anchors.verticalCenter: parent.verticalCenter
                        text: win.muted ? "off" : Math.round(win.volume * 100) + "%"
                        color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold; font.features: { "tnum": 1 }
                    }
                }
            }

            // ======================= AVISO =======================
            Item {
                id: banner
                anchors.fill: parent
                visible: opacity > 0.01
                opacity: win.bannerOn ? 1 : 0
                Behavior on opacity { SequentialAnimation { PauseAnimation { duration: win.bannerOn ? 120 : 0 }
                    NumberAnimation { duration: 180 } } }
                readonly property var n: win.notif || ({ app: "", summary: "", body: "", icon: "", urgency: 1 })

                Rectangle {
                    x: 16; y: 14; width: 46; height: 46; radius: 13; color: win.cCard2
                    Kirigami.Icon { anchors.centerIn: parent; width: 30; height: 30
                        source: win.notif ? win.notifIconSource(banner.n) : ""
                        fallback: "preferences-desktop-notification" }
                }
                Column {
                    x: 74; y: 12; width: parent.width - 74 - 44; spacing: 1
                    Text { text: banner.n.app; color: win.cDim; font.pixelSize: 10; font.capitalization: Font.AllUppercase
                        font.letterSpacing: 0.6; elide: Text.ElideRight; width: parent.width }
                    Text { text: banner.n.summary; color: "white"; font.pixelSize: 14; font.weight: Font.DemiBold
                        elide: Text.ElideRight; width: parent.width }
                    Text { text: banner.n.body; color: "#c7c7cc"; font.pixelSize: 12; elide: Text.ElideRight
                        maximumLineCount: 2; wrapMode: Text.Wrap; width: parent.width }
                }
                Rectangle { visible: win.notifQueue.length > 0; anchors.right: parent.right; anchors.rightMargin: 14
                    y: 14; height: 18; width: moreTxt.width + 12; radius: 9; color: win.accent
                    Text { id: moreTxt; anchors.centerIn: parent; text: "+" + win.notifQueue.length
                        color: "black"; font.pixelSize: 10; font.bold: true } }
                // lo que le queda al aviso en pantalla
                Rectangle {
                    id: notifLeft
                    property real frac: 1
                    x: 22; anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                    width: (parent.width - 44) * frac; height: 2; radius: 1
                    color: banner.n.urgency === 2 ? win.cRed : win.accent; opacity: 0.7
                    NumberAnimation { id: notifLeftAnim; target: notifLeft; property: "frac"; from: 1; to: 0 }
                    Connections {
                        target: win
                        function onNotifChanged() {
                            if (!win.notif) return
                            notifLeftAnim.duration = (win.notif.urgency === 2 ? 2 : 1) * win.cfg.notifSeconds * 1000
                            notifLeftAnim.restart()
                        }
                    }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: { win.dismissNotif(); win.notifUnread = 0; win.tab = win.tabIndex("NotifTab.qml"); win.expanded = true } }
            }

            // ======================= ABIERTA =======================
            Item {
                id: full
                anchors.fill: parent
                clip: true
                opacity: win.expanded ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { SequentialAnimation { PauseAnimation { duration: win.expanded ? 90 : 0 }
                    NumberAnimation { duration: 200 } } }

                // ---- cabecera: hora, fecha y chips en directo ----
                Item {
                    id: topBar
                    width: parent.width; height: win.topH
                    Text {
                        id: bigClock
                        x: 24; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 1
                        text: win.clockText; color: "white"
                        font.pixelSize: 26; font.weight: Font.Bold; font.features: { "tnum": 1 }
                    }
                    Text {
                        anchors.left: bigClock.right; anchors.leftMargin: 12
                        anchors.baseline: bigClock.baseline
                        text: win.dateText; color: win.cDim; font.pixelSize: 13
                        visible: x + implicitWidth + 16 < chips.x
                    }
                    Row {
                        id: chips
                        anchors.right: parent.right; anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Chip {
                            glyph: "✺"; tint: win.stateColor
                            label: win.stateText + (win.claudeState === "working" && win.workSince > 0 ? " · " + win.elapsed() : "")
                                   + (win.sessionCount > 1 ? " · " + win.sessionCount + " sesiones" : "")
                            onClicked: win.openTab(win.tabIndex("ClaudeTab.qml"))
                        }
                        Chip {
                            visible: win.playing
                            art: win.liveMedia ? win.liveMedia.art : ""
                            label: win.liveMedia ? win.liveMedia.title : ""
                            maxLabelW: 170
                            onClicked: win.openTab(win.tabIndex("MusicTab.qml"))
                        }
                        Chip {
                            visible: win.dnd
                            icon: "notifications-disabled-symbolic"; tint: win.cDim
                            label: "No molestar"
                            onClicked: win.openTab(win.tabIndex("SistemaTab.qml"))
                        }
                        Chip {
                            icon: win.muted || win.volume <= 0 ? "audio-volume-muted-symbolic"
                                : win.volume < 0.34 ? "audio-volume-low-symbolic"
                                : win.volume < 0.67 ? "audio-volume-medium-symbolic" : "audio-volume-high-symbolic"
                            tint: win.muted ? win.cRed : "white"
                            label: win.volume < 0 ? "—" : win.muted ? "Silencio" : Math.round(win.volume * 100) + "%"
                            onClicked: win.toggleMute()
                            onWheel: dy => win.setVolume(win.volume + (dy > 0 ? 0.05 : -0.05))
                        }
                        IconBtn {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 16; round: true
                            icon: "go-up-symbolic"; tint: win.cDim
                            onClicked: win.closeIsland()
                        }
                    }
                }

                // ---- barra lateral: las pestañas con su nombre ----
                Item {
                    id: side
                    x: 10; y: win.topH
                    width: win.sideW; height: parent.height - win.topH - 14
                    readonly property bool wide: win.sideW > 60
                    readonly property real gap: 3
                    readonly property real itemH: Math.min(36, (height - (win.tabs.length - 1) * gap) / win.tabs.length)

                    // la pestaña activa: una píldora del color de acento que se desliza con muelle
                    Rectangle {
                        id: sidePill
                        width: parent.width; height: side.itemH
                        y: win.tab * (side.itemH + side.gap)
                        Behavior on y { SpringAnimation { spring: 4.6; damping: 0.36; epsilon: 0.25 } }
                        radius: 11
                        color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.17)
                        border.width: 1; border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.38)
                        Rectangle {
                            x: 1; anchors.verticalCenter: parent.verticalCenter
                            width: 3; height: parent.height * 0.46; radius: 1.5; color: win.accent
                        }
                    }
                    Column {
                        spacing: side.gap
                        Repeater {
                            model: win.tabs.length
                            Item {
                                id: sItem
                                required property int index
                                readonly property var t: win.tabs[index]
                                readonly property bool sel: win.tab === index
                                width: side.width; height: side.itemH
                                Rectangle {
                                    anchors.fill: parent; radius: 11
                                    color: sma.containsMouse && !sItem.sel ? Qt.rgba(1, 1, 1, 0.06) : "transparent"
                                    Behavior on color { ColorAnimation { duration: 120 } }
                                }
                                Item {
                                    id: sIcon
                                    x: side.wide ? 13 : (parent.width - width) / 2
                                    width: 18; height: 18
                                    anchors.verticalCenter: parent.verticalCenter
                                    Kirigami.Icon {
                                        anchors.fill: parent
                                        visible: !!sItem.t.icon
                                        source: sItem.t.icon || ""; isMask: true
                                        color: sItem.sel ? "white" : win.cDim
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        visible: !sItem.t.icon
                                        text: sItem.t.glyph || ""
                                        color: sItem.t.file === "ClaudeTab.qml" && win.claudeAct ? win.stateColor : sItem.sel ? "white" : win.cDim
                                        font.pixelSize: 15; font.weight: Font.Bold
                                    }
                                }
                                Text {
                                    visible: side.wide
                                    anchors.left: sIcon.right; anchors.leftMargin: 11
                                    anchors.right: parent.right; anchors.rightMargin: 30
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: sItem.t.label; elide: Text.ElideRight
                                    color: sItem.sel ? "white" : "#c7c7cc"
                                    font.pixelSize: 13; font.weight: sItem.sel ? Font.DemiBold : Font.Normal
                                }
                                // avisos sin leer
                                Rectangle {
                                    visible: sItem.t.file === "NotifTab.qml" && win.notifUnread > 0
                                    width: side.wide ? Math.max(18, badgeTxt.implicitWidth + 10) : 8
                                    height: side.wide ? 18 : 8; radius: height / 2
                                    color: win.cRed
                                    x: side.wide ? parent.width - width - 9 : sIcon.x + sIcon.width - 3
                                    y: side.wide ? (parent.height - height) / 2 : sIcon.y - 2
                                    Text { id: badgeTxt; visible: side.wide; anchors.centerIn: parent
                                        text: win.notifUnread; color: "white"; font.pixelSize: 10; font.bold: true }
                                }
                                // Claude trabajando o esperándote
                                Rectangle {
                                    visible: sItem.t.file === "ClaudeTab.qml" && win.claudeAct
                                    width: 7; height: 7; radius: 3.5; color: win.stateColor
                                    x: side.wide ? parent.width - 17 : sIcon.x + sIcon.width - 2
                                    y: side.wide ? (parent.height - height) / 2 : sIcon.y - 1
                                }
                                MouseArea {
                                    id: sma
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: win.openTab(sItem.index)
                                    QC.ToolTip.visible: containsMouse && !side.wide
                                    QC.ToolTip.text: sItem.t.label + "  ·  " + (sItem.index < 9 ? sItem.index + 1 : 0)
                                    QC.ToolTip.delay: 350
                                }
                            }
                        }
                    }
                }
                // separador entre la barra y el contenido
                Rectangle {
                    x: side.x + side.width + 9; y: win.topH + 4
                    width: 1; height: side.height - 8
                    color: win.cLine
                }

                // ---- contenido de la pestaña ----
                Loader {
                    id: loader
                    x: side.x + side.width + 20
                    y: win.topH
                    width: parent.width - x - 16
                    height: parent.height - y - 16
                    active: win.expanded
                    transform: Translate { id: tabShift }
                    ParallelAnimation {
                        id: tabIn
                        NumberAnimation { target: tabShift; property: "y"; to: 0; duration: 300; easing.type: Easing.OutCubic }
                        NumberAnimation { id: tabFade; property: "opacity"; from: 0; to: 1; duration: 220 }
                    }
                }
            }

            // ---- tirador para cambiar el tamaño de la pestaña abierta ----
            // La isla está centrada, así que el ancho se calcula desde el centro: el borde sigue al ratón por los dos lados.
            Item {
                id: grip
                z: 20
                width: 26; height: 26
                anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.rightMargin: 5; anchors.bottomMargin: 5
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
                height: 24; radius: 12; width: gripTxt.width + 20
                color: win.cSolid; border.width: 1; border.color: win.cLine
                Text {
                    id: gripTxt
                    anchors.centerIn: parent
                    color: "white"; font.pixelSize: 11
                    text: gma.pressed ? Math.round(win.expW) + " × " + Math.round(win.expH)
                        : "Arrastra: tamaño de «" + win.tabs[win.tab].label + "»" + (win.customSize ? " · doble clic: por defecto" : "")
                }
            }

            // aviso breve
            Rectangle {
                z: 21
                visible: win.toastText !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom; anchors.bottomMargin: 12
                height: 30; width: toastLbl.width + 28; radius: 15
                color: win.cSolid; border.width: 1; border.color: win.cLine
                Text { id: toastLbl; anchors.centerIn: parent; text: win.toastText; color: "white"; font.pixelSize: 12; font.weight: Font.DemiBold }
            }
        }

        // ---- burbuja de música: se separa de la isla cuando Claude está activo ----
        Rectangle {
            id: bubble
            readonly property real gap: 10
            width: win.bubbleSize; height: win.bubbleSize; radius: width / 2
            y: (win.headH - height) / 2
            // sale de dentro de la isla hacia la derecha
            x: win.bubbleOn ? notch.x + notch.width + gap : notch.x + notch.width - width
            Behavior on x { SpringAnimation { spring: 3.2; damping: 0.3; epsilon: 0.3 } }
            scale: win.bubbleOn ? 1 : 0.4
            Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }
            opacity: win.bubbleOn ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            visible: opacity > 0.01
            color: win.cBg
            border.width: 1; border.color: Qt.rgba(win.accent.r, win.accent.g, win.accent.b, 0.55)
            // carátula redonda: imagen con máscara (como en la pestaña de Música; se actualiza al cambiar de canción)
            Rectangle { id: bubMask; anchors.fill: bubArt; radius: width / 2; visible: false; layer.enabled: true }
            Rectangle { anchors.fill: bubArt; radius: width / 2; color: win.cCard2 }
            Image {
                id: bubArt
                anchors.fill: parent; anchors.margins: 4
                source: win.liveMedia ? win.liveMedia.art : ""
                sourceSize: Qt.size(96, 96)
                fillMode: Image.PreserveAspectCrop; asynchronous: true
                layer.enabled: true
                layer.effect: MultiEffect { maskEnabled: true; maskSource: bubMask }
            }
            MouseArea {
                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                onClicked: { win.tab = win.tabIndex("MusicTab.qml"); win.expanded = true }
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
