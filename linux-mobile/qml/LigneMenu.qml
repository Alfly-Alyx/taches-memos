import QtQuick

Rectangle {
    id: l
    property string icone
    property string texte
    property string detail
    property bool active
    property bool danger
    signal appui()
    width: parent ? parent.width : 0
    height: Math.max(Theme.cible + 2, textes.height + 16)
    color: zone.pressed ? Theme.tuileAppui : active ? Theme.accentDoux : "transparent"
    Accessible.role: Accessible.Button
    Accessible.name: texte
    Accessible.onPressAction: appui()
    Icone {
        id: ic
        x: 20
        anchors.verticalCenter: parent.verticalCenter
        width: 22
        nom: l.icone
        color: l.danger ? Theme.danger : l.active ? Theme.accent : Theme.discret
    }
    Column {
        id: textes
        anchors.verticalCenter: parent.verticalCenter
        x: l.icone ? 56 : 20
        width: parent.width - x - (compte.visible ? compte.width + 28 : 20)
        Text {
            width: parent.width
            text: l.texte
            textFormat: Text.PlainText
            color: l.danger ? Theme.danger : l.active ? Theme.accent : Theme.texte
            font.pixelSize: Theme.normal
            font.weight: l.active ? Font.DemiBold : Font.Normal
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
    property int nombre: -1
    Text {
        id: compte
        visible: l.nombre >= 0
        anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
        text: l.nombre
        color: Theme.pale
        font.pixelSize: Theme.petit
    }
    // pressAndHold est à gérer par qui utilise la ligne.
    signal appuiLong()
    MouseArea { id: zone; anchors.fill: parent; onClicked: l.appui(); onPressAndHold: l.appuiLong() }
}
