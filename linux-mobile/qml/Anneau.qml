import QtQuick

// Avancement d'une liste : part des tâches terminées.
Rectangle {
    id: a
    property real valeur
    width: 16
    height: 16
    radius: 8
    color: "transparent"
    border.width: 1.5
    border.color: Theme.pale
    Canvas {
        id: part
        anchors { fill: parent; margins: 3 }
        visible: a.valeur > 0
        property color encre: Theme.discret
        property real valeur: a.valeur
        onEncreChanged: requestPaint()
        onValeurChanged: requestPaint()
        onPaint: {
            const c = getContext("2d"), r = width / 2
            c.reset()
            c.fillStyle = encre
            c.beginPath()
            c.moveTo(r, r)
            c.arc(r, r, r, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * Math.min(1, valeur))
            c.closePath()
            c.fill()
        }
    }
}
