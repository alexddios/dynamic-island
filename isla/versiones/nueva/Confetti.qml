import QtQuick

// Ráfaga de confeti desde (originX, originY). Llama a burst().
Item {
    id: root
    property real originX: width / 2
    property real originY: 0
    property int count: 80
    property var colors: ["#ff453a", "#ff9f0a", "#ffd60a", "#30d158", "#64d2ff", "#0a84ff", "#bf5af2", "#ff5d8f"]
    signal finished()

    function burst() {
        for (let i = 0; i < pieces.count; ++i) pieces.itemAt(i).go()
        doneTimer.restart()
    }
    Timer { id: doneTimer; interval: 2600; onTriggered: root.finished() }

    Repeater {
        id: pieces
        model: root.count
        Rectangle {
            id: p
            property real dx: 0
            property real dy: 0
            visible: false
            width: 5 + Math.random() * 5
            height: width * (0.5 + Math.random() * 0.8)
            color: root.colors[Math.floor(Math.random() * root.colors.length)]
            radius: Math.random() < 0.3 ? width / 2 : 1

            function go() {
                const a = Math.random() * Math.PI           // abanico hacia abajo
                const v = 90 + Math.random() * 190
                x = root.originX; y = root.originY; opacity = 1; rotation = 0
                visible = true
                const tx = root.originX + Math.cos(a) * v * (Math.random() < 0.5 ? -1 : 1)
                const peak = root.originY + 20 + Math.random() * 40
                const fall = root.originY + 120 + Math.random() * 130
                ax.to = tx; ax.duration = 1500 + Math.random() * 900
                ay1.to = peak; ay1.duration = 220 + Math.random() * 120
                ay2.to = fall; ay2.duration = 1300 + Math.random() * 800
                ar.to = (Math.random() < 0.5 ? -1 : 1) * (360 + Math.random() * 720); ar.duration = ax.duration
                fade.duration = ay1.duration + ay2.duration
                anim.restart()
            }
            ParallelAnimation {
                id: anim
                onFinished: p.visible = false
                NumberAnimation { id: ax; target: p; property: "x"; easing.type: Easing.OutQuad }
                SequentialAnimation {
                    NumberAnimation { id: ay1; target: p; property: "y"; easing.type: Easing.OutQuad }
                    NumberAnimation { id: ay2; target: p; property: "y"; easing.type: Easing.InQuad }
                }
                NumberAnimation { id: ar; target: p; property: "rotation" }
                SequentialAnimation {
                    PauseAnimation { duration: 900 }
                    NumberAnimation { id: fade; target: p; property: "opacity"; to: 0; duration: 1000 }
                }
            }
        }
    }
}
