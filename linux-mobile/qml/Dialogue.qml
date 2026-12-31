import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Templates as T

// Boîte de dialogue au milieu de la place laissée par le clavier. « Annuler » et le bouton de validation en bas.
Popup {
    id: d
    property string titre
    property string valider: "OK"
    property bool possible: true
    property bool danger
    default property alias contenu: colonne.data
    signal valide()
    parent: T.Overlay.overlay
    width: parent ? Math.min(parent.width - 48, 420) : 300
    x: parent ? (parent.width - width) / 2 : 0
    y: !parent ? 0 : clavier.recouvre && visible ? Math.max(16, clavier.hauteur ? (parent.height - clavier.hauteur - height) / 2 : 0) : (parent.height - height) / 2
    height: Math.min(implicitContentHeight, parent ? parent.height - 32 : 600)
    padding: 0
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    T.Overlay.modal: Rectangle { color: "#66000000" }
    background: Rectangle { radius: 14; color: Theme.carte }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 130 } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 100 } }
    contentItem: Item {
        implicitHeight: colonne.height + 24 + 74
        Column {
            id: colonne
            y: 24
            width: parent.width
            spacing: 14
            Text {
                x: 24
                width: parent.width - 48
                text: d.titre
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: Theme.texte
                font.pixelSize: Theme.grand
                font.weight: Font.DemiBold
            }
        }
        Row {
            anchors { right: parent.right; rightMargin: 20; bottom: parent.bottom; bottomMargin: 16 }
            spacing: 8
            Bouton { flat: true; text: L.t("Annuler"); implicitHeight: 42; onClicked: d.close() }
            Bouton { visible: d.valider; plein: !d.danger; danger: d.danger; enabled: d.possible; text: d.valider; implicitHeight: 42; onClicked: d.valide() }
        }
    }
}
