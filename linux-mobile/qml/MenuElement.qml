import QtQuick

// Actions sur une tâche ou un mémo (appui long, ou ⋮ dans la fiche).
Panneau {
    id: m
    property string elementId
    property bool dansFiche
    readonly property var e: { magasin.revision; return visible ? magasin.apercu(elementId) : ({}) }
    signal ouvrir(string id)
    function montrer(id) { elementId = id; open() }
    titre: e.titre || ""
    LigneMenu { visible: !!m.e.tache; icone: "coche"; texte: m.e.faite ? L.t("Remettre à faire") : L.t("Terminer la tâche"); onAppui: { m.close(); magasin.basculerFaite(m.elementId) } }
    LigneMenu { visible: !m.dansFiche; icone: "modifier"; texte: L.t("Ouvrir"); onAppui: { m.close(); m.ouvrir(m.elementId) } }
    LigneMenu { icone: "transformer"; texte: m.e.tache ? L.t("Transformer en mémo") : L.t("Transformer en tâche"); onAppui: { m.close(); magasin.transformer(m.elementId) } }
    LigneMenu { icone: "creerLie"; texte: m.e.tache ? L.t("Créer un mémo lié") : L.t("Créer une tâche liée"); onAppui: { m.close(); m.ouvrir(magasin.creerLie(m.elementId)) } }
    LigneMenu { icone: "supprimer"; danger: true; texte: L.t("Supprimer"); onAppui: { m.close(); magasin.supprimer(m.elementId) } }
}
