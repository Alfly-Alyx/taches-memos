import QtQuick
import QtQuick.Controls.Basic

// Choix d'une tâche ou d'un mémo, avec recherche.
Dialogue {
    id: s
    property string elementId
    property bool attente
    property string vide
    signal choix(string id, string titre)
    function montrer(id, pourAttente) { elementId = id; attente = pourAttente; recherche.clear(); open() }
    readonly property bool tache: { magasin.revision; return !!magasin.apercu(elementId).tache }
    titre: attente ? L.t("Cette tâche attend…") : tache ? L.t("Lier un mémo") : L.t("Lier une tâche")
    valider: ""
    Champ { id: recherche; x: 16; width: parent.width - 32; fond: Theme.carte; placeholderText: L.t("Rechercher") }
    ListView {
        width: parent.width
        height: s.parent ? Math.min(320, s.parent.height * (clavier.recouvre ? 0.24 : 0.42)) : 200
        clip: true
        model: s.visible ? magasin.candidats(s.elementId, s.attente, recherche.text) : []
        delegate: LigneMenu {
            required property var modelData
            icone: s.attente || !s.tache ? "rond" : "note"
            texte: modelData.titre
            onAppui: { s.close(); s.choix(modelData.id, modelData.titre) }
        }
        Text { anchors.centerIn: parent; visible: parent.count === 0; text: L.t("Aucun résultat"); color: Theme.discret }
        ScrollIndicator.vertical: ScrollIndicator {}
    }
}
