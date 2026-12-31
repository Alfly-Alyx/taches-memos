import QtQuick
import QtQuick.Controls.Basic

// Champ encadré. L'étiquette sert d'indication, puis monte sur le bord.
TextField {
    id: c
    property string etiquette
    property color fond: Theme.fond
    readonly property bool monte: etiquette && (activeFocus || length > 0 || preeditText)
    implicitHeight: 48
    topInset: 0
    color: Theme.texte
    font.pixelSize: Theme.normal
    placeholderText: monte ? "" : etiquette
    placeholderTextColor: Theme.pale
    selectionColor: Theme.accent
    selectedTextColor: Theme.surAccent
    leftPadding: 14
    rightPadding: 14
    Accessible.name: etiquette || placeholderText
    background: Rectangle {
        radius: 8
        color: c.fond
        border.width: c.activeFocus ? 1.5 : 1
        border.color: c.activeFocus ? Theme.accent : Theme.trait
        Rectangle {
            visible: c.monte
            x: 10
            y: -height / 2
            width: nom.width + 8
            height: nom.height
            color: c.fond
            Text { id: nom; x: 4; text: c.etiquette; color: c.activeFocus ? Theme.accent : Theme.discret; font.pixelSize: Theme.petit }
        }
    }
}
