# Dynamic Island para KDE Plasma

Isla en el borde superior de la pantalla, con el estado y el uso de Claude Code, música, notas, calendario, apps, portapapeles, avisos, sistema y ajustes.

Hecha con QML (Qt 6) y Python. Probada en CachyOS con Plasma en Wayland.

## Instalar

    ./install.sh

## Contenido

- `isla/`: el código. `isla/version.sh` cambia entre las versiones guardadas en `isla/versiones/`.
- `dynamic-island.service`: arranque automático.
- `kwin-island-passthrough/`: atajo para atravesar la isla con el ratón.

Los datos personales (`data/`: notas, tareas, ajustes) no se guardan aquí.

## Licencia

[MIT](LICENSE) © 2026 Álex de Dios
