import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Templates as T

// Volet des listes, ouvert par le bouton ou en glissant depuis la gauche.
Drawer {
    id: v
    signal parametres()
    signal nommer(string id, string nom)
    signal supprimer(string id, string nom)
    width: Math.min(parent ? parent.width * 0.82 : 300, 320)
    height: parent ? parent.height : 0
    dragMargin: 24
    padding: 0
    focus: true
    background: Rectangle { color: Theme.volet }
    T.Overlay.modal: Rectangle { color: "#66000000" }
    contentItem: Item {
        Flickable {
            anchors { top: parent.top; bottom: pied.top; left: parent.left; right: parent.right }
            contentHeight: col.height
            clip: true
            Column {
                id: col
                width: parent.width
                topPadding: 16
                Text { x: 20; bottomPadding: 14; text: L.t("Tâches et mémos"); color: Theme.texte; font.pixelSize: Theme.grand; font.weight: Font.DemiBold }
                LigneMenu { icone: "tout"; texte: L.t("Toutes les listes"); nombre: magasin.nbTout; active: !magasin.planifie && !magasin.listeId; onAppui: { magasin.listeId = ""; v.close() } }
                LigneMenu { icone: "planifie"; texte: L.t("Planifié"); nombre: magasin.nbPlanifie; active: magasin.planifie; onAppui: { magasin.choisirPlanifie(); v.close() } }
                Text { x: 20; topPadding: 18; bottomPadding: 6; text: L.t("LISTES"); color: Theme.pale; font.pixelSize: Theme.petit - 1; font.weight: Font.DemiBold }
                Repeater {
                    model: magasin.listes
                    LigneMenu {
                        required property var modelData
                        icone: "liste"
                        texte: modelData.nom
                        nombre: modelData.nombre
                        active: magasin.listeId === modelData.id
                        onAppui: { magasin.listeId = modelData.id; v.close() }
                        onAppuiLong: { menuListe.liste = modelData; menuListe.open() }
                    }
                }
                LigneMenu { icone: "plus"; texte: L.t("Nouvelle liste"); onAppui: v.nommer("", "") }
            }
        }
        Column {
            id: pied
            anchors.bottom: parent.bottom
            width: parent.width
            Rectangle { width: parent.width; height: 1; color: Theme.trait }
            LigneMenu { icone: "reglages"; texte: L.t("Paramètres"); onAppui: { v.close(); v.parametres() } }
        }
    }
    Panneau {
        id: menuListe
        property var liste: ({})
        titre: liste.nom || ""
        LigneMenu { icone: "modifier"; texte: L.t("Renommer"); onAppui: { menuListe.close(); v.nommer(menuListe.liste.id, menuListe.liste.nom) } }
        LigneMenu { icone: "supprimer"; danger: true; texte: L.t("Supprimer"); onAppui: { menuListe.close(); v.supprimer(menuListe.liste.id, menuListe.liste.nom) } }
    }
}
