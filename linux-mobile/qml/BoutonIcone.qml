import QtQuick

// Bouton fait d'une seule icône.
Item {
    id: bi
    property string nom
    property int taille: 24
    property color couleur: Theme.texte
    property alias rotationIcone: ic.rotation
    signal appui()
    width: 48
    height: 56
    Accessible.role: Accessible.Button
    Accessible.onPressAction: appui()
    Rectangle { anchors.centerIn: parent; width: Math.min(40, bi.width, bi.height); height: width; radius: 8; color: Theme.tuileAppui; visible: z.pressed }
    Icone { id: ic; anchors.centerIn: parent; nom: bi.nom; taille: bi.taille; color: bi.couleur }
    MouseArea { id: z; anchors.fill: parent; onClicked: bi.appui() }
}
