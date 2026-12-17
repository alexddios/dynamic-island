#!/usr/bin/env bash
# Cambia entre versiones de la isla y la reinicia. Los datos (notas, tareas, ajustes) no se tocan.
#   ./version.sh original   → la que tenías antes del 10 de diciembre
#   ./version.sh nueva      → la mejorada
#   ./version.sh            → dice cuál está puesta
set -e
cd "$(dirname "$0")"
actual() { for v in versiones/*/; do v=${v%/}; iguales=1; for f in "$v"/*; do diff -q "$f" "$(basename "$f")" >/dev/null 2>&1 || { iguales=0; break; }; done; if [ $iguales = 1 ]; then echo "${v#versiones/}"; return; fi; done; echo "otra (cambios sin guardar en versiones/)"; }
if [ -z "$1" ]; then echo "Puesta: $(actual)"; echo "Disponibles: $(ls versiones | tr '\n' ' ')"; exit 0; fi
[ -d "versiones/$1" ] || { echo "No existe la versión «$1». Disponibles: $(ls versiones | tr '\n' ' ')"; exit 1; }
cp -p "versiones/$1"/* .
systemctl --user restart dynamic-island.service
echo "Puesta la versión «$1» y reiniciada la isla."
