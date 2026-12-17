#!/usr/bin/env bash
# Instala la Dynamic Island (Arch/CachyOS con KDE Plasma en Wayland). No toca tus notas, tareas ni ajustes.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ISL="$HOME/.local/share/dynamic-island"

sudo pacman -S --needed qt6-declarative qt6-base qt6-tools layer-shell-qt kirigami plasma5support \
  plasma-workspace playerctl wireplumber spectacle python python-gobject libnotify

mkdir -p "$ISL" "$HOME/.config/systemd/user" "$HOME/.local/share/kwin/scripts"
cp -a "$HERE/isla/." "$ISL/"
cp "$HERE/dynamic-island.service" "$HOME/.config/systemd/user/"

# atajo para atravesar la isla con el ratón
rm -rf "$HOME/.local/share/kwin/scripts/island-passthrough"
cp -a "$HERE/kwin-island-passthrough" "$HOME/.local/share/kwin/scripts/island-passthrough"
kwriteconfig6 --file kwinrc --group Plugins --key island-passthroughEnabled true
qdbus6 org.kde.KWin /KWin reconfigure || true

# statusline de Claude Code (de ahí salen los límites de uso); no pisa otra que ya tengas
python3 "$ISL/backend.py" fixstatusline; echo

systemctl --user daemon-reload
systemctl --user enable dynamic-island.service
systemctl --user restart dynamic-island.service
python3 "$ISL/backend.py" keyset "$(cat "$HERE/passthrough-shortcut.txt")" >/dev/null || true
echo "Isla instalada."
