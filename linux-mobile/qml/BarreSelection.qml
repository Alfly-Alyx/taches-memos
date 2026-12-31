import QtQuick
import QtQuick.Controls.Basic

// Barre par-dessus la liste quand des éléments sont choisis (appui long).
// Les modifications attendent « Valider » ; Retour ou Échap ferme sans rien
// changer.
Rectangle {
    id: b
    property bool memos
    property var ids: []
    property var attente: ({})
    signal ouvrir(string id)
    signal fermer()
    readonly property int n: ids.length
    visible: n > 0
    onNChanged: if (!n) attente = {}
    height: flux.height + 16
    radius: 12
    color: Theme.accentDoux
    function noter(cle, valeur) { const a = Object.assign({}, attente); a[cle] = valeur; attente = a }
    function valider() {
        const a = attente
        for (const id of ids) {
            if (a.importance !== undefined) magasin.changer(id, "importance", a.importance)
            if (a.echeance !== undefined) magasin.changer(id, "due_date", a.echeance)
            if (a.liste !== undefined) magasin.changer(id, "list_id", a.liste.id)
            for (const e of a.etapes || []) magasin.ajouterEtape(id, e)
            for (const l of a.liens || []) magasin.lier(id, l)
        }
        fermer()
    }
    component Action: Rectangle {
        id: a
        property string icone
        property string texte
        property color encre: Theme.accent
        property bool attend
        signal appui()
        width: r.width + 20
        height: 40
        radius: 8
        color: z.pressed ? Qt.alpha(Theme.accent, 0.12) : "transparent"
        Accessible.role: Accessible.Button
        Accessible.name: texte
        Accessible.onPressAction: appui()
        Row {
            id: r
            anchors.centerIn: parent
            spacing: 6
            Icone { nom: a.icone; taille: 18; color: a.encre; anchors.verticalCenter: parent.verticalCenter }
            Text { text: a.texte; textFormat: Text.PlainText; width: Math.min(implicitWidth, 240); elide: Text.ElideRight; color: a.encre; font.pixelSize: Theme.moyen + 1; font.weight: a.attend ? Font.DemiBold : Font.Normal; anchors.verticalCenter: parent.verticalCenter }
        }
        MouseArea { id: z; anchors.fill: parent; onClicked: a.appui() }
    }
    Rectangle { z: -1; anchors { fill: parent; margins: -2; topMargin: 0; bottomMargin: -4 } radius: 14; color: "#14000000" }
    // Un appui entre deux boutons ne touche pas la liste dessous.
    MouseArea { anchors.fill: parent }
    Flow {
        id: flux
        x: 8
        y: 8
        width: parent.width - 16
        spacing: 2
        Column {
            width: parent.width
            leftPadding: 6
            topPadding: 4
            bottomPadding: 2
            spacing: 2
            Text { text: b.n === 1 ? L.t("1 sélectionné") : L.t("%1 sélectionnés").arg(b.n); color: Theme.texte; font.pixelSize: Theme.moyen + 1; font.weight: Font.DemiBold }
            Text { visible: b.n === 1; text: L.t("Touchez d'autres éléments pour les ajouter"); color: Theme.discret; font.pixelSize: Theme.moyen + 1 }
        }
        Action {
            id: bEcheance
            visible: !b.memos
            icone: "jour"
            attend: b.attente.echeance !== undefined
            texte: L.t("Échéance") + (!attend ? "" : " : " + (b.attente.echeance ? magasin.texteEcheance(b.attente.echeance) : L.t("Aucune")))
            onAppui: menu.ouvrir(bEcheance, dates.lignes(b.attente.echeance, true, d => b.noter("echeance", d)))
        }
        Action {
            id: bImportance
            visible: !b.memos
            icone: "drapeau"
            attend: b.attente.importance !== undefined
            readonly property var noms: [L.t("Sans"), L.t("Basse"), L.t("Normale"), L.t("Haute")]
            texte: L.t("Importance") + (attend ? " : " + noms[b.attente.importance] : "")
            onAppui: menu.ouvrir(bImportance, [3, 2, 1, 0].map(i => ({ texte: noms[i], action: () => b.noter("importance", i) })))
        }
        Action {
            visible: !b.memos
            icone: "etapes"
            attend: (b.attente.etapes || []).length > 0
            texte: attend ? L.t("Étapes : +%1").arg(b.attente.etapes.length) : L.t("Ajouter des étapes")
            onAppui: { saisieEtapes.clear(); etapes.open(); saisieEtapes.forceActiveFocus() }
        }
        Action {
            icone: "lien"
            attend: (b.attente.liens || []).length > 0
            texte: attend ? L.t("Liens : +%1").arg(b.attente.liens.length) : b.memos ? L.t("Lier une tâche") : L.t("Lier un mémo")
            onAppui: selecteur.montrer(b.ids[0], false)
        }
        Action {
            id: bListe
            visible: magasin.listes.length > 0
            icone: "deplacer"
            attend: b.attente.liste !== undefined
            texte: L.t("Liste") + (attend ? " : " + b.attente.liste.nom : "")
            onAppui: menu.ouvrir(bListe, [{ texte: L.t("Aucune liste"), action: () => b.noter("liste", { id: "", nom: L.t("Aucune") }) }]
                .concat(magasin.listes.map(l => ({ texte: l.nom, action: () => b.noter("liste", { id: l.id, nom: l.nom }) }))))
        }
        // « Terminer » : pour plusieurs tâches, une seule se coche par son rond.
        Action {
            visible: !b.memos && b.n > 1
            readonly property bool faites: { magasin.revision; return b.n > 0 && b.ids.every(i => magasin.apercu(i).faite) }
            icone: faites ? "refaire" : "coche"
            texte: faites ? L.t("À faire") : L.t("Terminer")
            onAppui: {
                const ids = b.ids, etat = faites
                b.fermer()
                for (const i of ids)
                    if (!!magasin.apercu(i).faite === etat)
                        magasin.basculerFaite(i)
            }
        }
        Action { icone: "supprimer"; encre: Theme.danger; texte: L.t("Supprimer"); onAppui: { const ids = b.ids; b.fermer(); magasin.supprimerTous(ids) } }
        BoutonIcone { id: plus; visible: b.n === 1; width: 40; height: 40; nom: "points"; Accessible.name: L.t("Autres actions"); onAppui: actions.montrer(plus, b.ids[0], false) }
        Item {
            width: ok.width + 8
            height: 50
            Bouton { id: ok; x: 4; y: 4; implicitHeight: 40; plein: true; icone: "coche"; text: L.t("Valider"); onClicked: b.valider() }
        }
    }
    MenuDeroulant { id: menu }
    MenuElement {
        id: actions
        onOuvrirElement: id => { b.fermer(); b.ouvrir(id) }
        onLier: id => selecteur.montrer(id, false)
        onClosed: if (b.n === 1 && magasin.apercu(b.ids[0]).id === undefined) b.fermer()
    }
    ChoixDate { id: dates }
    Selecteur { id: selecteur; onChoix: id => b.noter("liens", (b.attente.liens || []).filter(x => x !== id).concat([id])) }
    Dialogue {
        id: etapes
        titre: L.t("Ajouter des étapes")
        valider: L.t("Ajouter")
        onValide: {
            clavier.valider()
            const l = saisieEtapes.text.split("\n").map(x => x.trim()).filter(x => x)
            if (l.length)
                b.noter("etapes", (b.attente.etapes || []).concat(l))
            close()
        }
        ZoneTexte { id: saisieEtapes; x: 24; width: parent.width - 48; height: 96; placeholderText: L.t("Une étape par ligne") }
    }
}
