import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Templates as T

// Panneau qui monte du bas, par-dessus l'écran. Toucher à côté le ferme. Il
// passe en haut pendant une saisie si le clavier recouvre l'appli.
Popup {
    id: p
    property string titre
    default property alias contenu: colonne.data
    parent: T.Overlay.overlay
    x: 0
    width: parent ? parent.width : 0
    readonly property bool enHaut: clavier.recouvre && visible
    y: enHaut || !parent ? 0 : parent.height - height
    height: Math.min(defile.contentHeight + 28, parent ? parent.height * 0.88 : 0)
    padding: 0
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    T.Overlay.modal: Rectangle { color: "#66000000" }
    background: Rectangle {
        color: Theme.carte
        radius: 18
        Rectangle { y: p.enHaut ? 0 : parent.height - height; width: parent.width; height: 18; color: parent.color }
    }
    enter: Transition {
        NumberAnimation { property: "y"; from: p.parent ? p.parent.height : 0; duration: 180; easing.type: Easing.OutCubic }
    }
    exit: Transition {
        NumberAnimation { property: "y"; to: p.parent ? p.parent.height : 0; duration: 130; easing.type: Easing.InCubic }
    }
    contentItem: Flickable {
        id: defile
        clip: true
        contentWidth: width
        contentHeight: colonne.height + 20
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: colonne
            y: 14
            width: parent.width
            Text {
                visible: p.titre
                x: 20
                width: parent.width - 40
                bottomPadding: 8
                text: p.titre
                textFormat: Text.PlainText
                color: Theme.texte
                font.pixelSize: Theme.normal + 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
            }
        }
    }
}
