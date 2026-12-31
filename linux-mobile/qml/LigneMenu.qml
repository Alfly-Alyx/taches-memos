import QtQuick

// Ligne à toucher : icône (dans un carré teinté avec « carre »), texte,
// détail, flèche.
Rectangle {
    id: l
    property string icone
    property string texte
    property string detail
    property bool active
    property bool danger
    property bool carre
    property bool fleche
    signal appui()
    signal appuiLong()
    width: parent ? parent.width : 0
    height: Math.max(carre ? 66 : Theme.cible, textes.height + 20)
    color: zone.pressed ? Theme.tuileAppui : active ? Theme.accentDoux : "transparent"
    Accessible.role: Accessible.Button
    Accessible.name: texte
    Accessible.onPressAction: appui()
    Rectangle { visible: l.carre; x: 16; anchors.verticalCenter: parent.verticalCenter; width: 32; height: 32; radius: 8; color: l.danger ? Qt.alpha(Theme.danger, 0.08) : Theme.accentDoux }
    Icone {
        x: l.carre ? 16 : 18
        anchors.verticalCenter: parent.verticalCenter
        width: l.carre ? 32 : 22
        nom: l.icone
        taille: 18
        color: l.danger ? Theme.danger : l.active || l.carre ? Theme.accent : Theme.discret
    }
    Column {
        id: textes
        anchors.verticalCenter: parent.verticalCenter
        x: l.carre ? 64 : l.icone ? 52 : 18
        width: parent.width - x - (l.fleche ? 44 : 18)
        spacing: 2
        Text {
            width: parent.width
            text: l.texte
            textFormat: Text.PlainText
            color: l.danger ? Theme.danger : l.active ? Theme.accent : Theme.texte
            font.pixelSize: l.carre ? Theme.normal : Theme.moyen + 1
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            visible: text
            text: l.detail
            textFormat: Text.PlainText
            color: Theme.discret
            font.pixelSize: Theme.petit
            wrapMode: Text.Wrap
        }
    }
    Icone { visible: l.fleche; anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter } nom: "droite"; taille: 20 }
    MouseArea { id: zone; anchors.fill: parent; onClicked: l.appui(); onPressAndHold: l.appuiLong() }
}
