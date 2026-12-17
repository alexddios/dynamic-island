#!/usr/bin/env python3
"""Backend de la Dynamic Island: reúne datos y devuelve JSON por stdout."""
import base64, fcntl, glob, json, os, re, subprocess, sys, time
import types


class _Lazy:
    """Módulo que solo se importa al usarlo: `tick` se ejecuta cada segundo y no necesita urllib ni html (~170 ms)."""
    def __init__(self, name):
        self._n, self._m = name, None

    def __getattr__(self, attr):
        if self._m is None:
            self._m = __import__(self._n, fromlist=["x"])
        return getattr(self._m, attr)


shutil = _Lazy("shutil")
html = _Lazy("html")
urllib = types.SimpleNamespace(parse=_Lazy("urllib.parse"), request=_Lazy("urllib.request"), error=_Lazy("urllib.error"))
from datetime import datetime, timezone

HOME = os.path.expanduser("~")
CLAUDE = os.path.join(HOME, ".claude")
DATA = os.path.join(HOME, ".local/share/dynamic-island/data")
CACHE = os.path.join(HOME, ".cache/dynamic-island")
os.makedirs(DATA, exist_ok=True)
os.makedirs(CACHE, exist_ok=True)


def out(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False))


def sh(cmd, timeout=3):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except Exception:
        return ""


# ------------------------------------------------------------ Claude
DASH = os.environ.get("CLAUDE_DASH_DIR") or os.path.join(HOME, ".cache", "claude-dash")


def refresh_limits():
    """Lanza en segundo plano la consulta de límites (claude-dash.py se encarga de no repetirla)."""
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "claude-dash.py")
    try:
        subprocess.Popen([sys.executable, script, "refresh"], start_new_session=True,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass


def live_sessions():
    res = []
    for f in glob.glob(os.path.join(CLAUDE, "sessions", "*.json")):
        try:
            s = json.load(open(f))
        except Exception:
            continue
        pid = s.get("pid")
        if not pid or not os.path.exists(f"/proc/{pid}") or s.get("cwd") == DASH:
            continue
        res.append({
            "pid": pid,
            "name": s.get("name") or os.path.basename(s.get("cwd", "")) or str(pid),
            "cwd": s.get("cwd", ""),
            "status": s.get("status", "idle"),
            "updatedAt": s.get("updatedAt", 0),
            "sessionId": s.get("sessionId", ""),
            "waitingFor": s.get("waitingFor") or "",
            "kind": s.get("kind", ""),
        })
    res.sort(key=lambda x: -x["updatedAt"])
    return res


def is_waiting(s):
    return s["status"] in ("waiting", "needs_user", "needs-confirm", "blocked") or bool(s.get("waitingFor"))


def status_data():
    ss = live_sessions()
    waiting = [s for s in ss if is_waiting(s)]
    busy = [s for s in ss if s["status"] == "busy" and not is_waiting(s)]
    return {"busy": len(busy) > 0, "busyCount": len(busy), "count": len(ss),
            "waiting": len(waiting) > 0,
            "waitingName": waiting[0]["name"] if waiting else "",
            "waitingFor": waiting[0]["waitingFor"] if waiting else ""}


def dnd_active():
    o = sh(["busctl", "--user", "get-property", "org.freedesktop.Notifications",
            "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Inhibited"])
    return o.strip().endswith("true")


def moonlight_streaming():
    """True mientras Moonlight transmite: tiene abiertos varios sockets UDP además del mDNS (5353),
    que es el único que usa cuando solo está buscando equipos."""
    pids = []
    for d in glob.glob("/proc/[0-9]*"):
        try:
            with open(d + "/comm") as f:
                if f.read().strip() in ("moonlight", "moonlight-qt"):
                    pids.append(d)
        except OSError:
            pass
    if not pids:
        return False
    udp = set()                                  # inodos de sockets UDP que no son mDNS
    for table in ("/proc/net/udp", "/proc/net/udp6"):
        try:
            with open(table) as f:
                for line in f.readlines()[1:]:
                    p = line.split()
                    if int(p[1].rsplit(":", 1)[1], 16) != 5353:
                        udp.add("socket:[%s]" % p[9])
        except OSError:
            pass
    for d in pids:
        n = 0
        for fd in glob.glob(d + "/fd/*"):
            try:
                n += os.readlink(fd) in udp
            except OSError:
                pass
        if n >= 2:
            return True
    return False


def cmd_status():
    out(status_data())


def cmd_tick(since="0"):
    out({"status": status_data(), "media": media_data(), "notifs": notifs_since(int(since or 0)),
         "dnd": dnd_active(), "moonlight": moonlight_streaming()})


def parse_ts(v):
    try:
        return datetime.fromisoformat(v.replace("Z", "+00:00")).timestamp()
    except Exception:
        return 0


def usage_events(now):
    """Lista de (ts, tokens, proyecto) deduplicada, de los últimos 8 días."""
    cache_f = os.path.join(CACHE, "usage.json")
    try:
        cache = json.load(open(cache_f))
    except Exception:
        cache = {"files": {}}
    files = {}
    for f in glob.glob(os.path.join(CLAUDE, "projects", "*", "*.jsonl")):
        try:
            st = os.stat(f)
        except OSError:
            continue
        if now - st.st_mtime > 8 * 86400:
            continue
        old = cache["files"].get(f)
        if old and old["mtime"] == st.st_mtime and old["size"] == st.st_size:
            files[f] = old
            continue
        ev = {}
        proj = os.path.basename(os.path.dirname(f))
        try:
            for line in open(f, errors="ignore"):
                if '"usage"' not in line or '"assistant"' not in line:
                    continue
                try:
                    o = json.loads(line)
                except Exception:
                    continue
                m = o.get("message") or {}
                u = m.get("usage")
                if o.get("type") != "assistant" or not u:
                    continue
                key = m.get("id") or o.get("requestId") or o.get("uuid")
                tok = (u.get("input_tokens", 0) + u.get("output_tokens", 0)
                       + u.get("cache_creation_input_tokens", 0))
                ev[key] = [parse_ts(o.get("timestamp", "")), tok, u.get("cache_read_input_tokens", 0)]
        except Exception:
            pass
        files[f] = {"mtime": st.st_mtime, "size": st.st_size, "proj": proj, "ev": ev}
    try:
        json.dump({"files": files}, open(cache_f, "w"))
    except Exception:
        pass
    events = {}
    for f, d in files.items():
        for k, (ts, tok, cr) in d["ev"].items():
            events[k] = (ts, tok, cr, d["proj"])
    return sorted(events.values())


def blocks(events):
    """Bloques de 5 h estilo ccusage: empiezan a la hora en punto del primer mensaje."""
    res = []
    cur = None
    for ts, tok, cr, proj in events:
        if cur is None or ts >= cur["end"] or ts - cur["last"] >= 5 * 3600:
            start = int(ts // 3600) * 3600
            cur = {"start": start, "end": start + 5 * 3600, "tokens": 0, "msgs": 0, "last": ts}
            res.append(cur)
        cur["tokens"] += tok
        cur["msgs"] += 1
        cur["last"] = ts
    return res


def read_limits():
    """Límites oficiales (5 h / semanal) que escribe claude-dash.py desde la statusline."""
    d = os.environ.get("CLAUDE_DASH_DIR") or os.path.join(HOME, ".cache", "claude-dash")
    try:
        return json.load(open(os.path.join(d, "limits.json")))
    except Exception:
        return None


def recent_convs(live, n=30):
    """Conversaciones recientes (una por sesión) para retomarlas: primer y último mensaje y cuántos hay."""
    try:
        lines = open(os.path.join(CLAUDE, "history.jsonl"), errors="ignore").readlines()[-1500:]
    except Exception:
        return []
    convs = {}
    for l in lines:
        try:
            o = json.loads(l)
        except Exception:
            continue
        proj, sid = o.get("project"), o.get("sessionId")
        if not proj or not sid:
            continue
        ts = float(o.get("timestamp", 0)) / 1000
        d = (o.get("display") or "").strip()
        c = convs.setdefault(sid, {"sessionId": sid, "project": proj, "ts": ts, "first": "", "text": "", "count": 0})
        c["ts"] = max(c["ts"], ts)
        if d and not d.startswith("/"):
            if not c["first"]:
                c["first"] = d[:140]
            c["text"] = d[:140]
            c["count"] += 1
    live_ids = {x["sessionId"] for x in live}
    out = []
    for c in sorted(convs.values(), key=lambda x: -x["ts"]):
        if not c["first"] or not os.path.isdir(c["project"]):
            continue
        c["name"] = "~" if c["project"] == HOME else os.path.basename(c["project"].rstrip("/")) or c["project"]
        c["live"] = c["sessionId"] in live_ids
        out.append(c)
        if len(out) >= n:
            break
    return out


def recent_projects(live):
    """Proyectos recientes (de history.jsonl) y la última conversación que no está abierta ahora."""
    sessions = {}
    try:
        lines = open(os.path.join(CLAUDE, "history.jsonl"), errors="ignore").readlines()[-1500:]
    except Exception:
        lines = []
    for l in lines:
        try:
            o = json.loads(l)
        except Exception:
            continue
        proj, sid = o.get("project"), o.get("sessionId")
        if not proj or not sid or not os.path.isdir(proj):
            continue
        ts = float(o.get("timestamp", 0)) / 1000
        d = (o.get("display") or "").strip()
        e = sessions.setdefault(sid, {"project": proj, "ts": ts, "text": ""})
        e["ts"] = max(e["ts"], ts)
        if d and not d.startswith("/"):
            e["text"] = d[:90]
    live_ids = {x["sessionId"] for x in live}
    projs = {}
    for sid, e in sessions.items():
        p = projs.setdefault(e["project"], {"path": e["project"], "ts": 0})
        p["ts"] = max(p["ts"], e["ts"])
    plist = sorted(projs.values(), key=lambda x: -x["ts"])[:8]
    for p in plist:
        p["name"] = "~" if p["path"] == HOME else os.path.basename(p["path"].rstrip("/")) or p["path"]
        p["home"] = p["path"] == HOME
    cand = [(e["ts"], sid, e) for sid, e in sessions.items() if sid not in live_ids and e["text"]]
    last = None
    if cand:
        ts, sid, e = max(cand)
        last = {"sessionId": sid, "project": e["project"], "ts": ts, "text": e["text"],
                "name": "~" if e["project"] == HOME else os.path.basename(e["project"].rstrip("/"))}
    return plist, last


def find_claude():
    for c in (os.path.join(HOME, ".local/bin/claude"), "/usr/local/bin/claude", "/usr/bin/claude"):
        if os.path.exists(c):
            return c
    return shutil.which("claude") or "claude"


def terminal_cmd(workdir, argv):
    """Línea de comandos para abrir una terminal en workdir ejecutando argv."""
    for t in ("konsole", "alacritty", "kitty", "foot", "gnome-terminal", "xterm"):
        if shutil.which(t):
            if t == "konsole": return ["konsole", "--workdir", workdir, "-e"] + argv
            if t == "alacritty": return ["alacritty", "--working-directory", workdir, "-e"] + argv
            if t == "kitty": return ["kitty", "-d", workdir] + argv
            if t == "foot": return ["foot", "-D", workdir] + argv
            if t == "gnome-terminal": return ["gnome-terminal", "--working-directory=" + workdir, "--"] + argv
            return ["xterm", "-e"] + argv
    return None


def cmd_launchclaude(mode, dir_b64, sid=""):
    """mode: continue | new | resume. Abre una terminal con claude en el proyecto."""
    workdir = base64.b64decode(dir_b64).decode("utf-8", "ignore") or HOME
    if not os.path.isdir(workdir):
        workdir = HOME
    claude = find_claude()
    argv = [claude] + (["--continue"] if mode == "continue" else ["--resume", sid] if mode == "resume" and sid else [])
    cmd = terminal_cmd(workdir, argv)
    if not cmd:
        out({"ok": False, "error": "noterminal"}); return
    # la sesión nueva no debe heredar marcas de otra sesión de Claude Code (si no, no guarda la conversación)
    env = {k: v for k, v in os.environ.items() if not (k.startswith("CLAUDE_CODE_") or k == "CLAUDECODE")}
    subprocess.Popen(cmd, cwd=workdir, env=env, start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
    out({"ok": True})


def claude_settings_path():
    return os.environ.get("CLAUDE_SETTINGS") or os.path.join(CLAUDE, "settings.json")


def claude_diag():
    """Por qué no hay (o sí hay) datos oficiales de uso. state: ok | nostatusline | otherstatusline | never | norate | unknown."""
    lim = read_limits()
    if lim and (lim.get("fiveHour") or lim.get("sevenDay")):
        return {"state": "ok"}
    try:
        st = json.load(open(claude_settings_path())).get("statusLine")
    except Exception:
        st = None
    if st and "claude-dash" not in json.dumps(st):
        return {"state": "otherstatusline"}
    if not st:
        return {"state": "nostatusline"}
    d = os.environ.get("CLAUDE_DASH_DIR") or os.path.join(HOME, ".cache", "claude-dash")
    last = os.path.join(d, "statusline-last.json")
    if not os.path.exists(last):
        return {"state": "never"}
    try:
        raw = json.load(open(last))
    except Exception:
        raw = {}
    if not (raw.get("rate_limits") or raw.get("rateLimits")):
        return {"state": "norate"}
    return {"state": "unknown"}


def cmd_fixstatusline():
    """Configura la statusline de Claude Code (fusiona en settings.json; no pisa otra distinta)."""
    p = claude_settings_path()
    cmd = "python3 %s/.local/share/dynamic-island/claude-dash.py statusline" % HOME
    try:
        s = json.load(open(p)) if os.path.exists(p) else {}
        if not isinstance(s, dict):
            raise ValueError("no es un objeto")
    except Exception:
        out({"ok": False, "error": "invalid"}); return
    cur = s.get("statusLine")
    if cur and "claude-dash" not in json.dumps(cur):
        out({"ok": False, "error": "other"}); return
    try:
        os.makedirs(os.path.dirname(p), exist_ok=True)
        if os.path.exists(p):
            import shutil as _sh
            _sh.copy2(p, p + ".bak-island")
        s["statusLine"] = {"type": "command", "command": cmd, "padding": 0}
        tmp = p + ".tmp"
        with open(tmp, "w") as f:
            json.dump(s, f, indent=2, ensure_ascii=False); f.write("\n")
        os.replace(tmp, p)
    except Exception as e:
        out({"ok": False, "error": str(e)[:60]}); return
    out({"ok": True})


def cmd_claude():
    refresh_limits()
    now = time.time()
    ev = usage_events(now)
    bl = blocks(ev)
    cur = bl[-1] if bl and bl[-1]["end"] > now else None
    week = [e for e in ev if now - e[0] <= 7 * 86400]
    today0 = datetime.now().replace(hour=0, minute=0, second=0, microsecond=0).timestamp()
    today = [e for e in ev if e[0] >= today0]
    # tokens por día natural, de hace 6 días a hoy (para la gráfica de la pestaña de Claude)
    from datetime import timedelta
    base = datetime.now().replace(hour=0, minute=0, second=0, microsecond=0)
    days = []
    for k in range(6, -1, -1):
        d0 = (base - timedelta(days=k)).timestamp()
        d1 = (base - timedelta(days=k - 1)).timestamp()
        days.append({"ts": d0, "tokens": sum(e[1] for e in ev if d0 <= e[0] < d1)})
    # tokens por día y hora (7 × 24), para el mapa de actividad
    heat = [[0] * 24 for _ in range(7)]
    for e in ev:
        t = datetime.fromtimestamp(e[0])
        k = 6 - (base.date() - t.date()).days
        if 0 <= k < 7:
            heat[k][t.hour] += e[1]
    projs = {}
    for e in week:
        projs[e[3]] = projs.get(e[3], 0) + e[1]
    top = sorted(projs.items(), key=lambda x: -x[1])[:1]
    maxblock = max([b["tokens"] for b in bl if now - b["start"] <= 7 * 86400] or [0])
    hist = []
    try:
        lines = open(os.path.join(CLAUDE, "history.jsonl"), errors="ignore").readlines()[-80:]
        for l in reversed(lines):
            try:
                o = json.loads(l)
            except Exception:
                continue
            d = (o.get("display") or "").strip()
            if not d or d.startswith("/"):
                continue
            hist.append({"text": d[:140], "project": os.path.basename(o.get("project", "")),
                         "ts": o.get("timestamp", 0) / 1000})
            if len(hist) >= 12:
                break
    except Exception:
        pass
    try:
        settings = json.load(open(os.path.join(CLAUDE, "settings.json")))
    except Exception:
        settings = {}
    live = live_sessions()
    plist, last = recent_projects(live)
    out({
        "limits": read_limits(),
        "diag": claude_diag(),
        "projects": plist,
        "last": last,
        "sessions": live,
        "convs": recent_convs(live),
        "history": hist,
        "usage": {
            "block": {"tokens": cur["tokens"] if cur else 0, "msgs": cur["msgs"] if cur else 0,
                      "start": cur["start"] if cur else 0, "end": cur["end"] if cur else 0},
            "maxBlock": maxblock,
            "week": {"tokens": sum(e[1] for e in week), "msgs": len(week),
                     "resetIn": (week[0][0] + 7 * 86400 - now) if week else 0},
            "today": {"tokens": sum(e[1] for e in today), "msgs": len(today)},
            "days": days,
            "heat": heat,
            "cacheReadWeek": sum(e[2] for e in week),
        },
        "model": settings.get("model", ""),
        "topProject": (top[0][0].replace("-home-alexddp", "~").replace("-", "/") if top else ""),
    })


# ------------------------------------------------------------ Notificaciones
NLOG = os.path.join(CACHE, "notifs.jsonl")


def read_notifs():
    res = []
    try:
        for line in open(NLOG, errors="ignore"):
            try:
                res.append(json.loads(line))
            except Exception:
                pass
    except Exception:
        pass
    return res


def notifs_since(since):
    return [n for n in read_notifs() if n["id"] > since][-8:]


def cmd_notifs():
    out(list(reversed(read_notifs()[-40:])))


def cmd_notifclear():
    open(NLOG, "w").close()


def clean(t):
    return html.unescape(re.sub(r"<[^>]+>", "", t or "")).strip()


def cmd_notifd():
    """Escucha las llamadas Notify del bus de sesión y las guarda en un registro."""
    lock = open(os.path.join(CACHE, "notifd.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return  # ya hay uno corriendo
    last_id = int(time.time() * 1000)
    while True:
        p = subprocess.Popen(
            ["busctl", "--user", "monitor", "--json=short", "--match",
             "type='method_call',interface='org.freedesktop.Notifications',member='Notify'"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        for line in p.stdout:
            try:
                m = json.loads(line)
                if m.get("member") != "Notify":
                    continue
                d = m["payload"]["data"]
                hints = d[6] if len(d) > 6 and isinstance(d[6], dict) else {}
                icon = d[2] or (hints.get("image-path") or {}).get("data", "") or ""
                last_id = max(last_id + 1, int(m.get("timestamp-realtime", 0) / 1000))
                n = {"id": last_id, "ts": time.time(), "app": d[0], "icon": icon,
                     "desktop": (hints.get("desktop-entry") or {}).get("data", ""),
                     "summary": clean(d[3])[:200], "body": clean(d[4])[:500],
                     "urgency": (hints.get("urgency") or {}).get("data", 1)}
                if not n["summary"] and not n["body"]:
                    continue
                with open(NLOG, "a") as f:
                    f.write(json.dumps(n, ensure_ascii=False) + "\n")
                lines = open(NLOG).readlines()
                if len(lines) > 200:
                    open(NLOG, "w").writelines(lines[-100:])
            except Exception:
                continue
        time.sleep(2)


# ------------------------------------------------------------ Música
BROWSERS = ("brave", "chromium", "chrome", "firefox", "vivaldi", "opera", "edge", "msedge")
PBI = "plasma-browser-integration"


def media_label(name, url):
    """Nombre legible de lo que suena: la web si se conoce y, si no, el programa."""
    host = re.sub(r"^https?://(www\.)?", "", url).split("/")[0] if url.startswith("http") else ""
    if host == "music.youtube.com":
        return "YouTube Music"
    if host in ("youtube.com", "m.youtube.com", "youtu.be"):
        return "YouTube"
    if host == "open.spotify.com":
        return "Spotify"
    if name == PBI:
        return host or "Navegador"
    return name[:1].upper() + name[1:]


def media_data():
    fmt = ("{{playerName}}\x1f{{status}}\x1f{{artist}}\x1f{{title}}\x1f{{mpris:artUrl}}"
           "\x1f{{position}}\x1f{{mpris:length}}\x1f{{album}}\x1f{{playerInstance}}\x1f{{xesam:url}}")
    raw = sh(["playerctl", "-a", "metadata", "--format", fmt])
    ps = []
    for line in raw.splitlines():
        p = line.split("\x1f")
        if len(p) < 10:
            continue
        ps.append({"player": p[8] or p[0], "name": p[0], "label": media_label(p[0], p[9]),
                   "status": p[1], "artist": p[2], "title": p[3], "art": p[4],
                   "position": float(p[5] or 0), "length": float(p[6] or 0), "album": p[7]})
    # el navegador se anuncia dos veces (él mismo y la integración de Plasma): se queda la de Plasma
    web = {x["title"] for x in ps if x["name"] == PBI}
    ps = [x for x in ps if not (x["name"] in BROWSERS and x["title"] in web)]
    ps.sort(key=lambda x: 0 if x["status"] == "Playing" else 1)
    return {"players": ps, "current": ps[0] if ps else None}


def cmd_media():
    out(media_data())


# ------------------------------------------------------------ Apps
def cmd_apps():
    cache_f = os.path.join(CACHE, "apps.json")
    dirs = ["/usr/share/applications", os.path.join(HOME, ".local/share/applications"),
            "/var/lib/flatpak/exports/share/applications",
            os.path.join(HOME, ".local/share/flatpak/exports/share/applications")]
    sig = []
    for d in dirs:
        try:
            sig.append(os.stat(d).st_mtime)
        except OSError:
            sig.append(0)
    try:
        c = json.load(open(cache_f))
        if c.get("sig") == sig:
            out(c["apps"])
            return
    except Exception:
        pass
    apps = {}
    for d in dirs:
        for f in glob.glob(os.path.join(d, "*.desktop")):
            name = icon = ""
            nodisplay = False
            in_main = False
            for line in open(f, errors="ignore"):
                line = line.strip()
                if line.startswith("["):
                    in_main = line == "[Desktop Entry]"
                    continue
                if not in_main:
                    continue
                if line.startswith("Name=") and not name:
                    name = line[5:]
                elif line.startswith("Icon=") and not icon:
                    icon = line[5:]
                elif line in ("NoDisplay=true", "Hidden=true"):
                    nodisplay = True
                elif line.startswith("Type=") and line != "Type=Application":
                    nodisplay = True
            if name and not nodisplay:
                apps[os.path.basename(f)] = {"id": os.path.basename(f), "path": f, "name": name, "icon": icon}
    lst = sorted(apps.values(), key=lambda a: a["name"].lower())
    try:
        json.dump({"sig": sig, "apps": lst}, open(cache_f, "w"))
    except Exception:
        pass
    out(lst)


def cmd_launch(path):
    subprocess.Popen(["gio", "launch", path], start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ------------------------------------------------------------ Portapapeles (Klipper)
def cmd_clip():
    raw = sh(["qdbus6", "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.getClipboardHistoryMenu"])
    items = [l for l in raw.split("\n") if l.strip()]
    out([{"text": t[:4000]} for t in items[:40]])


def cmd_clipset(b64):
    text = base64.b64decode(b64).decode("utf-8", "ignore")
    subprocess.run(["qdbus6", "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.setClipboardContents", text])


def cmd_clipclear():
    subprocess.run(["qdbus6", "org.kde.klipper", "/klipper", "org.kde.klipper.klipper.clearClipboardHistory"])


# ------------------------------------------------------------ Sistema
def cmd_stats():
    st_f = os.path.join(CACHE, "stats.json")
    try:
        prev = json.load(open(st_f))
    except Exception:
        prev = {}
    now = time.time()
    f = open("/proc/stat").readline().split()[1:]
    vals = list(map(int, f))
    idle = vals[3] + vals[4]
    total = sum(vals)
    cpu = 0.0
    if "cpu" in prev and total > prev["cpu"][1]:
        cpu = 100.0 * (1 - (idle - prev["cpu"][0]) / (total - prev["cpu"][1]))
    mi = {}
    for line in open("/proc/meminfo"):
        k, v = line.split(":")
        mi[k] = int(v.split()[0])
    mem_total, mem_av = mi["MemTotal"], mi["MemAvailable"]
    rx = tx = 0
    for line in open("/proc/net/dev").readlines()[2:]:
        name, data = line.split(":")
        if name.strip() == "lo":
            continue
        d = data.split()
        rx += int(d[0]); tx += int(d[8])
    down = up = 0.0
    if "net" in prev and now > prev["net"][2]:
        dt = now - prev["net"][2]
        down = max(0, (rx - prev["net"][0]) / dt); up = max(0, (tx - prev["net"][1]) / dt)
    try:
        json.dump({"cpu": [idle, total], "net": [rx, tx, now]}, open(st_f, "w"))
    except Exception:
        pass
    temp = None
    for z in glob.glob("/sys/class/thermal/thermal_zone*"):
        try:
            t = int(open(z + "/temp").read()) / 1000
            if temp is None or t > temp:
                temp = t
        except Exception:
            pass
    bat = None
    b = glob.glob("/sys/class/power_supply/BAT*")
    if b:
        try:
            bat = {"percent": int(open(b[0] + "/capacity").read()),
                   "status": open(b[0] + "/status").read().strip()}
        except Exception:
            pass
    du = shutil.disk_usage("/")
    dark = True
    try:
        sec = ""
        for line in open(os.path.join(HOME, ".config/kdeglobals")):
            line = line.strip()
            if line.startswith("["):
                sec = line
            elif sec == "[Colors:Window]" and line.startswith("BackgroundNormal="):
                r, g, bl = [int(x) for x in line.split("=", 1)[1].split(",")[:3]]
                dark = (0.299 * r + 0.587 * g + 0.114 * bl) < 128
    except Exception:
        pass
    out({"cpu": round(cpu, 1), "memPercent": round(100 * (1 - mem_av / mem_total), 1),
         "memUsedGB": round((mem_total - mem_av) / 1048576, 1), "memTotalGB": round(mem_total / 1048576, 1),
         "temp": temp, "down": down, "up": up, "battery": bat,
         "diskPercent": round(100 * du.used / du.total, 1), "diskFreeGB": round(du.free / 1e9),
         "dark": dark, "load": os.getloadavg()[0]})


# ------------------------------------------------------------ Clima (Open-Meteo)
def http_json(url, timeout=6):
    req = urllib.request.Request(url, headers={"User-Agent": "dynamic-island"})
    return json.loads(urllib.request.urlopen(req, timeout=timeout).read().decode())


def cmd_weather(city_b64):
    city = base64.b64decode(city_b64).decode("utf-8", "ignore").strip()
    if not city:
        out({"error": "nocity"}); return
    cf = os.path.join(CACHE, "weather.json")
    try:
        c = json.load(open(cf))
        if c.get("city") == city and time.time() - c["ts"] < 1200:
            out(c["data"]); return
    except Exception:
        pass
    try:
        g = http_json("https://geocoding-api.open-meteo.com/v1/search?count=1&language=es&name="
                      + urllib.parse.quote(city))
        if not g.get("results"):
            out({"error": "notfound"}); return
        r = g["results"][0]
        w = http_json("https://api.open-meteo.com/v1/forecast?latitude=%s&longitude=%s&timezone=auto&forecast_days=5"
                      "&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,relative_humidity_2m"
                      "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"
                      % (r["latitude"], r["longitude"]))
        cur, d = w["current"], w["daily"]
        data = {"name": r.get("name", city), "country": r.get("country", ""),
                "temp": cur["temperature_2m"], "feels": cur["apparent_temperature"], "code": cur["weather_code"],
                "wind": cur["wind_speed_10m"], "hum": cur["relative_humidity_2m"],
                "days": [{"date": d["time"][i], "max": d["temperature_2m_max"][i], "min": d["temperature_2m_min"][i],
                          "code": d["weather_code"][i], "rain": d["precipitation_probability_max"][i]}
                         for i in range(len(d["time"]))]}
        json.dump({"city": city, "ts": time.time(), "data": data}, open(cf, "w"))
        out(data)
    except Exception as e:
        out({"error": "network", "detail": str(e)[:80]})


# ------------------------------------------------------------ Calendario (.ics)
def ics_load(src):
    cf = os.path.join(CACHE, "calendar.ics")
    if src.startswith(("http://", "https://", "webcal://")):
        url = src.replace("webcal://", "https://", 1)
        if os.path.exists(cf) and time.time() - os.path.getmtime(cf) < 600 and \
                open(cf + ".src").read() == url:
            return open(cf, errors="ignore").read()
        req = urllib.request.Request(url, headers={"User-Agent": "dynamic-island"})
        txt = urllib.request.urlopen(req, timeout=8).read().decode("utf-8", "ignore")
        open(cf, "w").write(txt); open(cf + ".src", "w").write(url)
        return txt
    return open(os.path.expanduser(src), errors="ignore").read()


def ics_dt(val, params):
    """Devuelve (timestamp, allDay)."""
    from datetime import datetime, timezone
    val = val.strip()
    if len(val) == 8:
        return datetime(int(val[:4]), int(val[4:6]), int(val[6:8])).timestamp(), True
    z = val.endswith("Z")
    dt = datetime.strptime(val.rstrip("Z")[:15], "%Y%m%dT%H%M%S")
    if z:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.timestamp(), False


def cmd_cal(src_b64, days="35", start=""):
    src = base64.b64decode(src_b64).decode("utf-8", "ignore").strip()
    if not src:
        out({"error": "nosrc"}); return
    try:
        txt = ics_load(src)
    except Exception as e:
        out({"error": "load", "detail": str(e)[:80]}); return
    from datetime import datetime, timedelta
    txt = re.sub(r"\r?\n[ \t]", "", txt)
    now = time.time()
    lo = float(start) if start else datetime.now().replace(hour=0, minute=0, second=0, microsecond=0).timestamp()
    hi = lo + int(days) * 86400
    evs = []
    for blk in re.findall(r"BEGIN:VEVENT(.*?)END:VEVENT", txt, re.S):
        props = {}
        exd = []
        for line in blk.strip().splitlines():
            if ":" not in line:
                continue
            k, v = line.split(":", 1)
            name, *pp = k.split(";")
            if name == "EXDATE":
                exd += [x for x in v.split(",")]
            else:
                props[name] = (v, pp)
        if "DTSTART" not in props:
            continue
        try:
            start, allday = ics_dt(*props["DTSTART"])
            end = ics_dt(*props["DTEND"])[0] if "DTEND" in props else start + (86400 if allday else 3600)
        except Exception:
            continue
        dur = max(0, end - start)
        summ = html.unescape(props.get("SUMMARY", ("(sin título)", []))[0]).replace("\\,", ",").replace("\\n", " ")
        loc = props.get("LOCATION", ("", []))[0].replace("\\,", ",")
        starts = [start]
        rr = props.get("RRULE", (None,))[0]
        if rr:
            r = dict(x.split("=", 1) for x in rr.split(";") if "=" in x)
            freq, interval = r.get("FREQ"), int(r.get("INTERVAL", 1))
            count = int(r.get("COUNT", 0)) or 10000
            until = None
            if "UNTIL" in r:
                try:
                    until = ics_dt(r["UNTIL"], [])[0] + 86399
                except Exception:
                    pass
            base = datetime.fromtimestamp(start)
            byday = [ {"MO":0,"TU":1,"WE":2,"TH":3,"FR":4,"SA":5,"SU":6}[x[-2:]] for x in r.get("BYDAY","").split(",") if x ]
            starts = []
            n = 0
            cur = base
            for _ in range(4000):
                cands = []
                if freq == "WEEKLY" and byday:
                    wk0 = cur - timedelta(days=cur.weekday())
                    cands = [wk0 + timedelta(days=d) for d in sorted(byday)]
                    cands = [c.replace(hour=base.hour, minute=base.minute, second=base.second) for c in cands]
                else:
                    cands = [cur]
                for c in cands:
                    if c < base:
                        continue
                    t = c.timestamp()
                    if until and t > until:
                        n = count; break
                    if n >= count:
                        break
                    n += 1
                    starts.append(t)
                if n >= count or (starts and starts[-1] > hi):
                    break
                if freq == "DAILY": cur += timedelta(days=interval)
                elif freq == "WEEKLY": cur += timedelta(weeks=interval)
                elif freq == "MONTHLY":
                    m = cur.month - 1 + interval
                    y, mo = cur.year + m // 12, m % 12 + 1
                    try: cur = cur.replace(year=y, month=mo)
                    except ValueError: cur = cur.replace(year=y, month=mo, day=28)
                elif freq == "YEARLY":
                    try: cur = cur.replace(year=cur.year + interval)
                    except ValueError: cur = cur.replace(year=cur.year + interval, day=28)
                else:
                    break
        ex = set()
        for x in exd:
            try: ex.add(ics_dt(x, [])[0])
            except Exception: pass
        for t in starts:
            if t in ex:
                continue
            if t + dur >= lo and t < hi:
                evs.append({"start": t, "end": t + dur, "allDay": allday, "summary": summ, "location": loc})
    evs.sort(key=lambda e: e["start"])
    out({"events": evs[:120]})


# ------------------------------------------------------------ Atravesar clics: servicio y atajo
PT_FILE = os.path.join(CACHE, "passthrough")
SCREEN_FILE = os.path.join(CACHE, "screen")      # pantalla en la que está el ratón


def pt_set(on):
    if on:
        open(PT_FILE, "w").close()
    elif os.path.exists(PT_FILE):
        os.remove(PT_FILE)


def read_screen():
    try:
        with open(SCREEN_FILE) as f:
            return f.read().strip()
    except OSError:
        return ""


COVERED_FILE = os.path.join(CACHE, "covered")    # pantallas donde una ventana ocupa el sitio de la isla


def read_covered():
    try:
        with open(COVERED_FILE) as f:
            return f.read().strip()
    except OSError:
        return ""


def cmd_togglesvc():
    """Servicio D-Bus local.dynamicisland (Toggle/Set/Screen/Covered). Lo llama el script de KWin."""
    lock = open(os.path.join(CACHE, "togglesvc.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib
    node = Gio.DBusNodeInfo.new_for_xml(
        '<node><interface name="local.dynamicisland"><method name="Toggle"/>'
        '<method name="Set"><arg type="b" direction="in" name="on"/></method>'
        '<method name="Screen"><arg type="s" direction="in" name="name"/></method>'
        '<method name="Covered"><arg type="s" direction="in" name="names"/></method></interface></node>')

    def on_call(conn, sender, path, iface, method, params, inv):
        if method == "Toggle":
            pt_set(not os.path.exists(PT_FILE))
        elif method == "Set":
            pt_set(bool(params.unpack()[0]))
        elif method == "Screen":
            name = params.unpack()[0]
            if name != read_screen():
                with open(SCREEN_FILE, "w") as f:
                    f.write(name)
        elif method == "Covered":
            with open(COVERED_FILE, "w") as f:
                f.write(params.unpack()[0])
        inv.return_value(None)

    def on_bus(conn, name):
        conn.register_object("/local/dynamicisland", node.interfaces[0], on_call, None, None)

    Gio.bus_own_name(Gio.BusType.SESSION, "local.dynamicisland", Gio.BusNameOwnerFlags.NONE, on_bus, None, None)
    GLib.MainLoop().run()


KG = ["busctl", "--user", "call", "org.kde.kglobalaccel", "/kglobalaccel", "org.kde.KGlobalAccel"]
KID = ["4", "kwin", "IslandPassthrough", "KWin", "Isla: atravesar clics"]


def key_get():
    o = sh(KG + ["shortcut", "as"] + KID).split()
    return int(o[2]) if len(o) >= 3 and o[0] == "ai" and o[1] != "0" else 0


def cmd_keyget():
    out({"key": key_get()})


def cmd_keyset(code):
    code = int(code)
    cur = key_get()
    if code and code != cur:
        av = sh(KG + ["isGlobalShortcutAvailable", "is", str(code), "kwin"]).strip()
        if av.endswith("false"):
            out({"ok": False, "error": "busy", "key": cur})
            return
    subprocess.run(KG + ["setForeignShortcut", "asai"] + KID + (["1", str(code)] if code else ["0"]),
                   capture_output=True, timeout=3)
    out({"ok": True, "key": key_get()})


# ------------------------------------------------------------ Letras (LRCLIB: https://lrclib.net, gratis y sin clave)
LDIR = os.path.join(CACHE, "lyrics")


def lrc_parse(text):
    out = []
    for line in (text or "").splitlines():
        stamps = re.findall(r"\[(\d+):(\d+(?:\.\d+)?)\]", line)
        if not stamps:
            continue
        txt = re.sub(r"\[[^\]]*\]", "", line).strip()
        for m, sec in stamps:
            out.append({"t": int(m) * 60 + float(sec), "text": txt})
    out.sort(key=lambda x: x["t"])
    return out


def clean_title(t):
    t = re.sub(r"\s*[\(\[][^\)\]]*(feat|ft\.|with|remaster|live|version|edit|mix|bonus)[^\)\]]*[\)\]]", "", t, flags=re.I)
    t = re.sub(r"\s+-\s+(remaster(ed)?|live|.*\bversion|\d{4}\b.*)$", "", t, flags=re.I)
    return t.strip()


def lrclib(path, params):
    url = "https://lrclib.net/api/" + path + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"User-Agent": "dynamic-island/1.0 (lyrics)"})
    try:
        return json.loads(urllib.request.urlopen(req, timeout=6).read().decode())
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise


def lyrics_result(rec):
    if not rec:
        return {"status": "none"}
    if rec.get("instrumental"):
        return {"status": "ok", "instrumental": True, "synced": [], "plain": []}
    synced = lrc_parse(rec.get("syncedLyrics") or "")
    plain = [l.strip() for l in (rec.get("plainLyrics") or "").splitlines()]
    if not synced and not any(plain):
        return {"status": "none"}
    return {"status": "ok", "instrumental": False, "synced": synced, "plain": plain}


def cmd_lyrics(b64):
    try:
        q = json.loads(base64.b64decode(b64).decode("utf-8", "ignore"))
    except Exception:
        out({"status": "none"}); return
    artist, title, album = (q.get("artist") or "").strip(), (q.get("title") or "").strip(), (q.get("album") or "").strip()
    dur = int(round(float(q.get("length") or 0)))
    if not title:
        out({"status": "none"}); return
    import hashlib
    os.makedirs(LDIR, exist_ok=True)
    key = hashlib.sha1(("%s|%s|%s|%d" % (artist, title, album, dur)).encode()).hexdigest()
    cf = os.path.join(LDIR, key + ".json")
    try:
        c = json.load(open(cf))
        if c.get("status") == "ok" or time.time() - c.get("ts", 0) < 6 * 3600:   # las búsquedas fallidas se repiten pasadas 6 h
            out(c); return
    except Exception:
        pass
    first_artist = re.split(r"\s*(?:,|&| feat\.? | ft\.? )\s*", artist)[0] if artist else ""
    ct = clean_title(title)
    try:
        rec = None
        for t_, a_ in ((title, artist), (ct, artist), (ct, first_artist)):
            if rec or not t_:
                continue
            p = {"track_name": t_, "artist_name": a_}
            if album:
                p["album_name"] = album
            if dur:
                p["duration"] = dur
            rec = lrclib("get", p)
        if not rec:                              # búsqueda más flexible; elige la de duración más parecida
            res = lrclib("search", {"track_name": ct or title, "artist_name": first_artist or artist}) or []
            res = [r for r in res if r.get("syncedLyrics") or r.get("plainLyrics") or r.get("instrumental")]
            if res:
                res.sort(key=lambda r: (abs((r.get("duration") or 0) - dur) if dur else 0, 0 if r.get("syncedLyrics") else 1))
                best = res[0]
                if not dur or abs((best.get("duration") or 0) - dur) <= 8:
                    rec = best
        result = lyrics_result(rec)
    except Exception as e:
        out({"status": "error", "detail": str(e)[:80]}); return    # sin red: no se guarda en la caché
    result["ts"] = time.time()
    try:
        json.dump(result, open(cf, "w"), ensure_ascii=False)
    except Exception:
        pass
    out(result)


# ------------------------------------------------------------ Bandeja de archivos
def cmd_trayinfo(b64):
    """Para cada ruta de la bandeja: si existe, si es carpeta y su tamaño."""
    try:
        paths = json.loads(base64.b64decode(b64).decode("utf-8", "ignore"))
    except Exception:
        paths = []
    res = {}
    for p in paths[:100]:
        try:
            st = os.stat(p)
            res[p] = {"exists": True, "dir": os.path.isdir(p), "size": 0 if os.path.isdir(p) else st.st_size}
        except Exception:
            res[p] = {"exists": False, "dir": False, "size": 0}
    out(res)


# ------------------------------------------------------------ Demonio de estado (tickd)
TICK_FILE = os.path.join(CACHE, "tick.json")


def read_volume():
    o = sh(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"])
    m = re.search(r"Volume:\s*([0-9.]+)", o)
    return {"v": float(m.group(1)), "muted": "MUTED" in o} if m else None


def cmd_tickd():
    """Un único proceso residente que escribe ~/.cache/dynamic-island/tick.json.

    La isla lo lee sin lanzar procesos. Lo barato (sesiones de Claude, notificaciones, "atravesar clics") se
    comprueba siempre; lo caro (playerctl, wpctl) solo cuando un vigilante de eventos avisa de un cambio.
    """
    lock = open(os.path.join(CACHE, "tickd.lock"), "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return                                   # ya hay uno corriendo
    import threading
    ev = threading.Event()
    dirty = {"media": True, "vol": True}

    def follow(cmd, key, want):
        while True:
            try:
                p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
                for line in p.stdout:
                    if want(line):
                        dirty[key] = True
                        ev.set()
            except Exception:
                pass
            time.sleep(5)                        # si el vigilante termina, se relanza

    threading.Thread(target=follow, daemon=True, args=(
        ["playerctl", "-a", "-F", "metadata", "--format", "{{playerName}} {{status}}"], "media", lambda l: True)).start()
    threading.Thread(target=follow, daemon=True, args=(
        ["pactl", "subscribe"], "vol", lambda l: " sink #" in l or "server" in l)).start()

    media, media_ts, last_media = {"players": [], "current": None}, 0, 0.0
    vol, last_vol = None, 0.0
    dnd, last_dnd = False, 0.0
    notifs, notif_sig = [], None
    moon, last_moon = False, 0.0
    last_payload, last_write = None, 0.0
    while True:
        now = time.time()
        cur = media.get("current")
        playing = bool(cur and cur.get("status") == "Playing")
        # medios: por evento; y cada 5 s si suena algo (corrige la posición), cada 20 s si no
        if dirty["media"] or now - last_media > (5 if playing else 20):
            dirty["media"] = False
            try:
                media = media_data()
            except Exception:
                pass
            last_media, media_ts = now, int(now * 1000)
        if dirty["vol"] or now - last_vol > 30:
            dirty["vol"] = False
            v = read_volume()
            if v:
                vol = v
            last_vol = now
        if now - last_dnd > 2:
            dnd, last_dnd = dnd_active(), now
        if now - last_moon > 1:
            moon, last_moon = moonlight_streaming(), now
        try:
            st = os.stat(NLOG)
            sig = (st.st_mtime_ns, st.st_size)
        except OSError:
            sig = None
        if sig != notif_sig:
            notif_sig, notifs = sig, read_notifs()[-10:]
        payload = {"status": status_data(), "media": media, "mediaTs": media_ts, "notifs": notifs,
                   "dnd": dnd, "volume": vol, "passthrough": os.path.exists(PT_FILE),
                   "screen": read_screen(), "covered": read_covered(), "moonlight": moon}
        if payload != last_payload or now - last_write > 2:       # latido cada 2 s aunque no cambie nada
            tmp = TICK_FILE + ".tmp"
            try:
                with open(tmp, "w") as f:
                    json.dump(dict(payload, ts=now), f, ensure_ascii=False)
                os.replace(tmp, TICK_FILE)
            except Exception:
                pass
            last_payload, last_write = payload, now
        ev.wait(0.4)
        ev.clear()


# ------------------------------------------------------------ Almacén
def cmd_store(action, name, b64=None):
    safe = "".join(c for c in name if c.isalnum() or c in "-_")
    f = os.path.join(DATA, safe + ".json")
    if action == "get":
        try:
            sys.stdout.write(open(f).read())
        except Exception:
            sys.stdout.write("null")
    else:
        tmp = f + ".tmp"
        open(tmp, "w").write(base64.b64decode(b64).decode("utf-8"))
        os.replace(tmp, f)


if __name__ == "__main__":
    a = sys.argv[1:]
    try:
        {"status": cmd_status, "claude": cmd_claude, "media": cmd_media, "apps": cmd_apps,
         "clip": cmd_clip, "clipclear": cmd_clipclear}.get(a[0], lambda: None)() if a[0] in (
            "status", "claude", "media", "apps", "clip", "clipclear") else None
        if a[0] == "tick":
            cmd_tick(a[1] if len(a) > 1 else "0")
        elif a[0] == "launchclaude":
            cmd_launchclaude(a[1], a[2] if len(a) > 2 else "", a[3] if len(a) > 3 else "")
        elif a[0] == "fixstatusline":
            cmd_fixstatusline()
        elif a[0] == "tickd":
            cmd_tickd()
        elif a[0] == "lyrics":
            cmd_lyrics(a[1] if len(a) > 1 else "")
        elif a[0] == "trayinfo":
            cmd_trayinfo(a[1] if len(a) > 1 else "")
        elif a[0] == "togglesvc":
            cmd_togglesvc()
        elif a[0] == "keyget":
            cmd_keyget()
        elif a[0] == "keyset":
            cmd_keyset(a[1] if len(a) > 1 else "0")
        elif a[0] == "stats":
            cmd_stats()
        elif a[0] == "weather":
            cmd_weather(a[1] if len(a) > 1 else "")
        elif a[0] == "cal":
            cmd_cal(a[1] if len(a) > 1 else "", a[2] if len(a) > 2 else "35", a[3] if len(a) > 3 else "")
        elif a[0] == "notifs":
            cmd_notifs()
        elif a[0] == "notifclear":
            cmd_notifclear()
        elif a[0] == "notifd":
            cmd_notifd()
        elif a[0] == "launch":
            cmd_launch(a[1])
        elif a[0] == "clipset":
            cmd_clipset(a[1])
        elif a[0] == "store":
            cmd_store(a[1], a[2], a[3] if len(a) > 3 else None)
    except Exception as e:
        sys.stderr.write(str(e))
