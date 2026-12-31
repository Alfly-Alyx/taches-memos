import QtQuick

// Actions sur une tâche ou un mémo (⋮ de la barre de sélection et de la fiche).
MenuDeroulant {
    id: m
    property string elementId
    signal ouvrirElement(string id)
    signal lier(string id)
    function montrer(bouton, id, dansFiche) {
        elementId = id
        const t = !!magasin.apercu(id).tache
        const l = [{ groupe: L.t("Actions courantes") }]
        if (dansFiche)
            l.push({ icone: "supprimer", texte: L.t("Supprimer"), danger: true, action: () => magasin.supprimer(id) })
        else
            l.push({ icone: "ouvrir", texte: L.t("Ouvrir"), action: () => m.ouvrirElement(id) })
        l.push({ trait: true }, { groupe: L.t("Transformer") },
               { icone: "transformer", texte: t ? L.t("Transformer en mémo") : L.t("Transformer en tâche"), action: () => magasin.transformer(id) },
               { icone: "creerLie", texte: t ? L.t("Créer un mémo lié") : L.t("Créer une tâche liée"), action: () => m.ouvrirElement(magasin.creerLie(id)) },
               { icone: "lien", texte: t ? L.t("Lier à un mémo…") : L.t("Lier à une tâche…"), action: () => m.lier(id) })
        ouvrir(bouton, l)
    }
}
