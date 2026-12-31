import QtQuick

// Choix d'une échéance : lignes du menu déroulant, et calendrier.
Dialogue {
    id: d
    property var rappel
    function lignes(actuelle, aucune, f) {
        rappel = f
        const l = [[0, L.t("Aujourd'hui")], [1, L.t("Demain")], [-1, L.t("Lundi prochain")]]
            .map(x => ({ texte: x[1], action: () => f(magasin.dateDans(x[0])) }))
        l.push({ texte: L.t("Choisir une date…"), action: () => { calendrier.ouvrir(actuelle); d.open() } })
        if (aucune)
            l.push({ texte: L.t("Aucune"), action: () => f("") })
        return l
    }
    titre: L.t("Échéance")
    possible: !!calendrier.choisie
    onValide: { rappel(calendrier.choisie); close() }
    Calendrier { id: calendrier; onChoix: iso => choisie = iso }
}
