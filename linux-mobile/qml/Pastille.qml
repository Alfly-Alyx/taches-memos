import QtQuick

Rectangle {
    id: p
    property string icone
    property string texte
    property bool active
    property bool alerte
    signal appui()
    implicitWidth: ligne.width + 26
    implicitHeight: 38
    radius: height / 2
    color: zone.pressed ? Theme.tuileAppui : active ? (alerte ? Qt.alpha(Theme.danger, 0.1) : Theme.accentDoux) : "transparent"
    border.width: 1
    border.color: active ? Qt.alpha(alerte ? Theme.danger : Theme.accent, 0.35) : Theme.trait
    readonly property color encre: active ? (alerte ? Theme.danger : Theme.accent) : Theme.discret
    Accessible.role: Accessible.Button
    Accessible.name: texte
    Accessible.onPressAction: appui()

    Row {
        id: ligne
        anchors.centerIn: parent
        spacing: 7
        Icone { visible: p.icone; nom: p.icone; taille: 17; color: p.encre; anchors.verticalCenter: parent.verticalCenter }
        Text {
            text: p.texte
            color: p.encre
            font.pixelSize: Theme.petit + 1
            font.weight: p.active ? Font.DemiBold : Font.Medium
            elide: Text.ElideRight
            width: Math.min(implicitWidth, 220)
        }
    }
    MouseArea { id: zone; anchors.fill: parent; anchors.margins: -4; onClicked: p.appui() }
}
