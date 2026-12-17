#!/usr/bin/env python3
"""claude-dash: recoge los límites de uso de Claude Code (5 h y semanal) para la Dynamic Island.

Uso (lo ejecuta Claude Code como `statusLine`, recibe JSON por stdin):
    claude-dash.py statusline

Escribe de forma atómica ~/.cache/claude-dash/limits.json:
    {"fiveHour":{"pct":42.0,"resetsAt":1795370400},"sevenDay":{...},"model":"Sonnet 5.5","ts":<epoch>}
y el JSON crudo de la última invocación en statusline-last.json (para depurar).
La app de escritorio no ejecuta la statusline, así que además:
    claude-dash.py refresh
pregunta los límites a la CLI (`claude -p /usage`, no gasta tokens), como mucho una vez por minuto.

Nunca debe fallar ni tardar: la statusline no puede romper Claude Code.
Variable CLAUDE_DASH_DIR cambia la carpeta (pruebas).
"""
import json
import os
import sys
import time

OUT = os.environ.get("CLAUDE_DASH_DIR") or os.path.join(os.path.expanduser("~"), ".cache", "claude-dash")

PCT_KEYS = ("used_percentage", "usedPercentage", "utilization", "percent", "used_percent", "pct")
RESET_KEYS = ("resets_at", "resetsAt", "reset_at", "resetAt", "resets", "reset")


def atomic_write(path, obj):
    tmp = path + ".tmp.%d" % os.getpid()
    with open(tmp, "w") as f:
        json.dump(obj, f, ensure_ascii=False)
    os.replace(tmp, path)


def to_epoch(v):
    """epoch en s, en ms, o ISO-8601 -> epoch en segundos (o None)."""
    if v is None or isinstance(v, bool):
        return None
    if isinstance(v, (int, float)):
        v = float(v)
        if v > 1e12:      # milisegundos
            v /= 1000.0
        return v if v > 1e8 else None
    if isinstance(v, str):
        s = v.strip()
        try:
            return to_epoch(float(s))
        except ValueError:
            pass
        try:
            from datetime import datetime
            return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()
        except Exception:
            return None
    return None


def parse_window(w):
    """dict de una ventana -> {"pct":float,"resetsAt":epoch|None} o None."""
    if not isinstance(w, dict):
        return None
    pct = None
    for k in PCT_KEYS:
        if k in w and isinstance(w[k], (int, float)) and not isinstance(w[k], bool):
            pct = float(w[k])
            if k == "utilization" and pct <= 1.0:   # puede venir en 0..1
                pct *= 100.0
            break
    if pct is None:
        return None
    reset = None
    for k in RESET_KEYS:
        if k in w:
            reset = to_epoch(w[k])
            if reset is not None:
                break
    return {"pct": round(max(0.0, min(pct, 100.0)), 1), "resetsAt": reset}


def find_window(rl, hints, exact):
    if not isinstance(rl, dict):
        return None
    for k in exact:
        if k in rl:
            r = parse_window(rl[k])
            if r:
                return r
    for k, v in rl.items():          # nombres alternativos
        kl = k.lower().replace("_", "").replace("-", "")
        if any(h in kl for h in hints):
            r = parse_window(v)
            if r:
                return r
    return None


def statusline():
    raw_text = sys.stdin.read()
    try:
        data = json.loads(raw_text) if raw_text.strip() else {}
    except Exception:
        data = {}
    if not isinstance(data, dict):
        data = {}
    os.makedirs(OUT, exist_ok=True)
    try:
        atomic_write(os.path.join(OUT, "statusline-last.json"), data)
    except Exception:
        pass

    model = ""
    m = data.get("model")
    if isinstance(m, dict):
        model = m.get("display_name") or m.get("id") or ""
    elif isinstance(m, str):
        model = m
    cwd = ""
    ws = data.get("workspace")
    if isinstance(ws, dict):
        cwd = ws.get("current_dir") or ws.get("project_dir") or ""
    cwd = cwd or data.get("cwd") or ""
    proj = os.path.basename(str(cwd).rstrip("/")) if cwd else ""

    # límites: conserva los anteriores si ahora no vienen
    lf = os.path.join(OUT, "limits.json")
    try:
        cur = json.load(open(lf))
        if not isinstance(cur, dict):
            cur = {}
    except Exception:
        cur = {}
    rl = data.get("rate_limits") or data.get("rateLimits")
    five = find_window(rl, ("five", "5h", "fivehour"), ("five_hour", "fiveHour", "5h"))
    seven = find_window(rl, ("seven", "7d", "week"), ("seven_day", "sevenDay", "7d", "weekly"))
    changed = False
    now = time.time()
    five, seven = (None if w and w["resetsAt"] and w["resetsAt"] < now else w for w in (five, seven))
    if five:
        cur["fiveHour"] = five; changed = True
    if seven:
        cur["sevenDay"] = seven; changed = True
    if model:
        cur["model"] = model
    cur["ts"] = int(time.time())
    if changed or not os.path.exists(lf) or model:
        try:
            atomic_write(lf, cur)
        except Exception:
            pass

    parts = ["✦ " + (model or cur.get("model") or "Claude")]
    if proj:
        parts.append(proj)
    f5, s7 = cur.get("fiveHour"), cur.get("sevenDay")
    if f5:
        parts.append("5h %d%%" % round(f5["pct"]))
    if s7:
        parts.append("7d %d%%" % round(s7["pct"]))
    print(" · ".join(parts))


MONTHS = ("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
REFRESH_EVERY = 60


def parse_reset(text, zone):
    """"Dec 8, 3:50pm" + "Europe/Madrid" -> epoch (o None)."""
    import re
    from datetime import datetime, timedelta
    from zoneinfo import ZoneInfo
    m = re.match(r"(?:([A-Za-z]{3}) (\d+)(?:, \d{4})?(?:,| at) )?(\d{1,2})(?::(\d\d))?(am|pm)$", text or "")
    if not m:
        return None
    month, day, hour, minute, ampm = m.groups()
    try:
        now = datetime.now(ZoneInfo(zone))
        t = now.replace(hour=int(hour) % 12 + (12 if ampm == "pm" else 0), minute=int(minute or 0),
                        second=0, microsecond=0)
        if month:
            t = t.replace(month=MONTHS.index(month.lower()) + 1, day=int(day))
            if t < now - timedelta(days=180):      # enero visto desde diciembre
                t = t.replace(year=t.year + 1)
        elif t < now:
            t += timedelta(days=1)
        return t.timestamp()
    except Exception:
        return None


def parse_usage(text):
    """Salida de `/usage` -> {"fiveHour":{...},"sevenDay":{...}} con lo que se reconozca."""
    import re
    res = {}
    for key, label in (("fiveHour", r"Current session"), ("sevenDay", r"Current week \(all models\)")):
        m = re.search(label + r": ([\d.]+)% used(?: · resets (.+?) \((.+?)\))?", text)
        if m:
            res[key] = {"pct": float(m.group(1)), "resetsAt": parse_reset(m.group(2), m.group(3))}
    return res


def refresh():
    import fcntl
    import subprocess
    os.makedirs(OUT, exist_ok=True)
    lock_path = os.path.join(OUT, "refresh.lock")
    fresh = os.path.exists(lock_path) and time.time() - os.path.getmtime(lock_path) < REFRESH_EVERY
    if fresh:
        return
    with open(lock_path, "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)      # ya hay otra consulta en marcha -> excepción
        os.utime(lock_path)
        env = {k: v for k, v in os.environ.items()
               if not (k.startswith(("CLAUDE_CODE_", "ANTHROPIC_")) or k == "CLAUDECODE")}
        # cwd=OUT: así backend.py reconoce esta sesión fugaz y no la pinta como "Claude trabajando"
        r = subprocess.run(["claude", "-p", "/usage", "--no-session-persistence"], cwd=OUT, env=env,
                           stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=45)
        new = parse_usage(r.stdout)
        if not new:
            return
        lf = os.path.join(OUT, "limits.json")
        try:
            cur = json.load(open(lf))
        except Exception:
            cur = {}
        cur.update(new)
        cur["ts"] = int(time.time())
        atomic_write(lf, cur)


if __name__ == "__main__":
    if sys.argv[1:] == ["refresh"]:
        try:
            refresh()
        except Exception:
            pass
        sys.exit(0)
    try:
        if len(sys.argv) > 1 and sys.argv[1] == "statusline":
            statusline()
        else:
            print("uso: claude-dash.py statusline  (lee JSON por stdin)")
    except Exception:
        print("✦ Claude")          # la statusline nunca debe romper Claude Code
    sys.exit(0)
