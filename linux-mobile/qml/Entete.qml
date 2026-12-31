import QtQuick

// Barre du haut : bouton à gauche, titre, actions à droite.
Rectangle {
    id: e
    property string titre
    property string icone: "retour"
    default property alias actions: droite.data
    signal gauche()
    width: parent ? parent.width : 0
    height: 54
    color: Theme.fond
    BoutonIcone { id: g; x: 4; nom: e.icone; onAppui: e.gauche(); Accessible.name: e.icone === "menu" ? L.t("Menu") : L.t("Retour") }
    Text {
        anchors { left: g.right; leftMargin: 6; right: droite.left; verticalCenter: parent.verticalCenter }
        text: e.titre
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.texte
        font.pixelSize: Theme.grand
        font.weight: Font.DemiBold
    }
    Row { id: droite; anchors { right: parent.right; rightMargin: 4 } }
}
