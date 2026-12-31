import QtQuick

// Bouton fait d'une seule icône.
Item {
    id: bi
    property string nom
    property color couleur: Theme.texte
    property alias rotationIcone: ic.rotation
    signal appui()
    width: 46
    height: 54
    Accessible.role: Accessible.Button
    Accessible.onPressAction: appui()
    Rectangle { anchors.centerIn: parent; width: 40; height: 40; radius: 20; color: Theme.tuileAppui; visible: z.pressed }
    Icone { id: ic; anchors.centerIn: parent; nom: bi.nom; taille: 24; color: bi.couleur }
    MouseArea { id: z; anchors.fill: parent; onClicked: bi.appui() }
}
