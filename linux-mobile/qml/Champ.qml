import QtQuick
import QtQuick.Controls.Basic

TextField {
    id: c
    property string etiquette
    implicitHeight: 46
    topInset: 0
    color: Theme.texte
    font.pixelSize: Theme.normal
    placeholderTextColor: Theme.pale
    selectionColor: Theme.accent
    selectedTextColor: Theme.surAccent
    leftPadding: 14
    rightPadding: 14
    Accessible.name: etiquette || placeholderText
    background: Rectangle {
        radius: 10
        color: Theme.tuile
        border.width: c.activeFocus ? 1.5 : 0
        border.color: Theme.accent
    }
}
