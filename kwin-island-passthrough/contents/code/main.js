// Atajo global: alterna el modo "atravesar clics" de la Dynamic Island.
registerShortcut("IslandPassthrough", "Isla: atravesar clics", "Ctrl+Alt+I", function () {
    callDBus("local.dynamicisland", "/local/dynamicisland", "local.dynamicisland", "Toggle");
});

// La isla sigue al ratón: en Wayland solo KWin sabe dónde está el cursor, así que se lo cuenta él.
var lastScreen = "";
var lastSent = 0;
workspace.cursorPosChanged.connect(function () {
    var p = workspace.cursorPos;
    var screens = workspace.screens;
    for (var i = 0; i < screens.length; i++) {
        var g = screens[i].geometry;
        if (p.x < g.x || p.x >= g.x + g.width || p.y < g.y || p.y >= g.y + g.height) continue;
        // se avisa al cambiar de pantalla; y se repite cada 2 s por si la isla aún no estaba arrancada
        var now = Date.now();
        if (screens[i].name !== lastScreen || now - lastSent > 2000) {
            lastScreen = screens[i].name;
            lastSent = now;
            callDBus("local.dynamicisland", "/local/dynamicisland", "local.dynamicisland", "Screen", lastScreen);
        }
        return;
    }
});

// La isla se esconde si una ventana ocupa su sitio (franja central de arriba).
var lastCovered = null;
var coveredSent = 0;
function reportCovered() {
    var names = [];
    var screens = workspace.screens;
    var windows = workspace.stackingOrder;
    for (var i = 0; i < screens.length; i++) {
        var g = screens[i].geometry;
        var center = g.x + g.width / 2;
        for (var j = 0; j < windows.length; j++) {
            var w = windows[j];
            if (!(w.normalWindow || w.dialog) || w.minimized) continue;
            if (w.desktops.length > 0 && w.desktops.indexOf(workspace.currentDesktop) < 0) continue;
            var f = w.frameGeometry;
            if (f.y < g.y + 34 && f.y + f.height > g.y && f.x < center + 105 && f.x + f.width > center - 105) {
                names.push(screens[i].name);
                break;
            }
        }
    }
    var value = names.join(",");
    var now = Date.now();
    if (value !== lastCovered || now - coveredSent > 2000) {
        lastCovered = value;
        coveredSent = now;
        callDBus("local.dynamicisland", "/local/dynamicisland", "local.dynamicisland", "Covered", value);
    }
}
function watchWindow(w) {
    w.frameGeometryChanged.connect(reportCovered);
    w.minimizedChanged.connect(reportCovered);
    w.desktopsChanged.connect(reportCovered);
}
workspace.stackingOrder.forEach(watchWindow);
workspace.windowAdded.connect(function (w) { watchWindow(w); reportCovered(); });
workspace.windowRemoved.connect(reportCovered);
workspace.windowActivated.connect(reportCovered);
workspace.currentDesktopChanged.connect(reportCovered);
workspace.cursorPosChanged.connect(reportCovered);
reportCovered();
