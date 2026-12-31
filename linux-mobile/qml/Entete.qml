import QtQuick

// Barre du haut : bouton à gauche, titre, actions à droite.
Rectangle {
    id: e
    property string titre
    property string icone: "retour"
    default property alias actions: droite.data
    signal gauche()
    width: parent ? parent.width : 0
    height: 56
    color: Theme.fond
    BoutonIcone { x: 4; nom: e.icone; couleur: Theme.discret; onAppui: e.gauche(); Accessible.name: e.icone === "menu" ? L.t("Menu") : L.t("Retour") }
    Text {
        anchors { left: parent.left; leftMargin: 72; right: droite.left; verticalCenter: parent.verticalCenter }
        text: e.titre
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.texte
        font.pixelSize: Theme.grand
        font.weight: Font.DemiBold
        font.letterSpacing: -0.2
    }
    Row { id: droite; anchors { right: parent.right } }
}
