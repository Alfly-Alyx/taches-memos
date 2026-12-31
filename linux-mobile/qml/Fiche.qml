import QtQuick
import QtQuick.Controls.Basic

// Fiche d'une tâche ou d'un mémo.
Page {
    id: f
    property string elementId
    signal ouvrir(string id)
    readonly property var e: { magasin.revision; return magasin.fiche(elementId) }
    readonly property bool existe: e.id !== undefined
    background: Rectangle { color: Theme.fond }
    // Supprimé ici ou par un autre appareil.
    onExisteChanged: if (!existe && StackView.view) StackView.view.pop(StackView.view.get(f.StackView.index - 1))
    // Titre et note : enregistrés à la fin de la saisie, au bout de 1,5 s
    // sans frappe, et en quittant la fiche.
    function enregistrer() {
        attente.stop()
        if (!existe)
            return
        Qt.inputMethod.commit()
        if (titre.text.trim() && titre.text !== e.titre)
            magasin.changer(elementId, "title", titre.text)
        if (note.text !== e.note)
            magasin.changer(elementId, "body", note.text)
    }
    function recharger() {
        if (e.id === undefined)
            return
        if (!titre.activeFocus && titre.text !== e.titre)
            titre.text = e.titre
        if (!note.activeFocus && note.text !== e.note)
            note.text = e.note
    }
    onEChanged: recharger()
    Component.onCompleted: recharger()
    StackView.onDeactivating: enregistrer()
    Timer { id: attente; interval: 1500; onTriggered: f.enregistrer() }
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state !== Qt.ApplicationActive) f.enregistrer() }
    }

    component Sous: Text { color: Theme.discret; font.pixelSize: Theme.petit; font.weight: Font.DemiBold; topPadding: 18; bottomPadding: 6 }

    header: Entete {
        titre: f.e.tache ? L.t("Tâche") : L.t("Mémo")
        onGauche: f.StackView.view.pop()
        BoutonIcone { nom: "points"; Accessible.name: L.t("Actions"); onAppui: { f.enregistrer(); actions.open() } }
    }
    Flickable {
        id: defile
        anchors.fill: parent
        contentHeight: col.height + 24
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollIndicator.vertical: ScrollIndicator {}
        // Garde le curseur de la note visible au-dessus du clavier.
        function montrer(champ, r) {
            const y = champ.mapToItem(contentItem, 0, r.y).y
            if (y < contentY)
                contentY = Math.max(0, y - 12)
            else if (y + r.height > contentY + height)
                contentY = y + r.height - height + 12
        }
        Column {
            id: col
            x: 18
            width: parent.width - 36
            Row {
                // Le rond s'aligne sur le bord des autres blocs.
                x: rond.visible ? -14 : 0
                width: parent.width - x
                Rond {
                    id: rond
                    visible: !!f.e.tache
                    taille: 26
                    coche: !!f.e.faite
                    onBascule: { f.enregistrer(); magasin.basculerFaite(f.elementId) }
                }
                TextArea {
                    id: titre
                    width: parent.width - (rond.visible ? rond.width : 0)
                    leftPadding: 0
                    rightPadding: 0
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: Theme.texte
                    font.pixelSize: 21
                    font.weight: Font.DemiBold
                    font.strikeout: !!f.e.faite
                    placeholderText: L.t("Titre")
                    placeholderTextColor: Theme.pale
                    selectionColor: Theme.accent
                    background: null
                    onTextChanged: if (activeFocus) attente.restart()
                    onActiveFocusChanged: if (!activeFocus) f.enregistrer()
                    // Entrée termine la saisie du titre.
                    Keys.onReturnPressed: focus = false
                    Keys.onEnterPressed: focus = false
                }
            }
            Flow {
                width: parent.width
                topPadding: 8
                spacing: 8
                Pastille { visible: !!f.e.tache; icone: "echeance"; active: !!f.e.echeance; alerte: !!f.e.enRetard && !f.e.faite; texte: f.e.echeanceTexte || L.t("Échéance"); onAppui: { calendrier.ouvrir(f.e.echeance); dates.open() } }
                Pastille { visible: !!f.e.tache; icone: "importance"; active: !!f.e.importance; alerte: f.e.importance === 3; texte: [ L.t("Importance"), L.t("Importance basse"), L.t("Importance normale"), L.t("Importance haute") ][f.e.importance || 0]; onAppui: importances.open() }
                Pastille { visible: !!f.e.tache; icone: "duree"; active: !!f.e.duree; texte: f.e.duree ? magasin.texteDuree(f.e.duree) : L.t("Durée"); onAppui: durees.open() }
                Pastille { icone: "liste"; active: !!f.e.listeNom; texte: f.e.listeNom || L.t("Liste"); onAppui: choixListe.open() }
            }
            Sous {
                readonly property int faites: f.e.etapes ? f.e.etapes.filter(x => x.f).length : 0
                visible: !!f.e.tache
                text: L.t("Étapes") + (f.e.etapes && f.e.etapes.length ? "   " + faites + "/" + f.e.etapes.length : "")
            }
            Repeater {
                model: f.e.tache ? f.e.etapes : []
                Item {
                    id: et
                    required property var modelData
                    width: col.width
                    height: 44
                    Rond { x: -14; height: 44; taille: 20; coche: !!et.modelData.f; onBascule: magasin.basculerEtape(f.elementId, et.modelData.id) }
                    TextField {
                        id: texteEtape
                        x: 40
                        width: parent.width - 84
                        height: 44
                        leftPadding: 0
                        text: et.modelData.t || ""
                        color: et.modelData.f ? Theme.pale : Theme.texte
                        font.pixelSize: Theme.normal
                        font.strikeout: !!et.modelData.f
                        selectionColor: Theme.accent
                        background: null
                        onEditingFinished: if (text !== et.modelData.t) magasin.renommerEtape(f.elementId, et.modelData.id, text)
                    }
                    BoutonIcone { x: parent.width - 42; height: 44; nom: "fermer"; couleur: Theme.pale; Accessible.name: L.t("Supprimer l'étape"); onAppui: magasin.renommerEtape(f.elementId, et.modelData.id, "") }
                }
            }
            Champ {
                visible: !!f.e.tache
                width: parent.width
                placeholderText: L.t("Ajouter une étape")
                onAccepted: { Qt.inputMethod.commit(); magasin.ajouterEtape(f.elementId, text); clear() }
            }
            Sous { visible: !!f.e.tache; text: L.t("Note") }
            Item { visible: !f.e.tache; width: 1; height: 12 }
            TextArea {
                id: note
                width: parent.width
                height: Math.max(f.e.tache ? 80 : 220, contentHeight + 28)
                padding: 14
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                color: Theme.texte
                font.pixelSize: Theme.normal
                placeholderText: f.e.tache ? L.t("Écrire une note…") : L.t("Écrivez ici…")
                placeholderTextColor: Theme.pale
                selectionColor: Theme.accent
                background: Rectangle { radius: 12; color: Theme.tuile }
                onTextChanged: if (activeFocus) attente.restart()
                onActiveFocusChanged: if (!activeFocus) f.enregistrer()
                onCursorRectangleChanged: if (activeFocus) defile.montrer(note, cursorRectangle)
            }
            Sous { text: L.t("Liens") }
            Repeater {
                model: f.e.relations || []
                Item {
                    id: rel
                    required property var modelData
                    width: col.width
                    height: 48
                    LigneMenu {
                        x: -18
                        width: parent.width - 24
                        icone: rel.modelData.attente ? "attente" : rel.modelData.tache ? "coche" : "note"
                        texte: rel.modelData.titre
                        detail: rel.modelData.attente ? L.t("À faire avant") : ""
                        onAppui: { f.enregistrer(); f.ouvrir(rel.modelData.id) }
                    }
                    BoutonIcone {
                        x: parent.width - 42
                        height: 48
                        nom: "fermer"
                        couleur: Theme.pale
                        Accessible.name: L.t("Retirer le lien")
                        onAppui: rel.modelData.attente ? magasin.nePlusAttendre(f.elementId, rel.modelData.id) : magasin.delier(f.elementId, rel.modelData.id)
                    }
                }
            }
            Flow {
                width: parent.width
                topPadding: 4
                spacing: 8
                Pastille { icone: "lien"; texte: f.e.tache ? L.t("Lier un mémo") : L.t("Lier une tâche"); onAppui: { selecteur.attente = false; selecteur.montrer() } }
                Pastille { visible: !!f.e.tache; icone: "attente"; texte: L.t("Attend une autre tâche"); onAppui: { selecteur.attente = true; selecteur.montrer() } }
            }
            Text { topPadding: 18; text: f.e.modifie || ""; color: Theme.pale; font.pixelSize: Theme.petit }
        }
    }

    Panneau {
        id: dates
        titre: L.t("Échéance")
        function choisir(d) { magasin.changer(f.elementId, "due_date", d); close() }
        Flow {
            x: 18
            width: parent.width - 36
            spacing: 8
            bottomPadding: 6
            Repeater {
                model: [[0, L.t("Aujourd'hui")], [1, L.t("Demain")], [-1, L.t("Lundi prochain")]]
                Pastille { required property var modelData; texte: modelData[1]; active: f.e.echeance === magasin.dateDans(modelData[0]); onAppui: dates.choisir(magasin.dateDans(modelData[0])) }
            }
            Pastille { visible: !!f.e.echeance; texte: L.t("Aucune"); onAppui: dates.choisir("") }
        }
        Calendrier { id: calendrier; onChoix: iso => dates.choisir(iso) }
    }
    Panneau {
        id: importances
        titre: L.t("Importance")
        Repeater {
            model: [[3, L.t("Haute")], [2, L.t("Normale")], [1, L.t("Basse")], [0, L.t("Aucune")]]
            LigneMenu { required property var modelData; icone: "importance"; texte: modelData[1]; active: f.e.importance === modelData[0]; onAppui: { magasin.changer(f.elementId, "importance", modelData[0]); importances.close() } }
        }
    }
    Panneau {
        id: durees
        titre: L.t("Durée estimée")
        Flow {
            x: 18
            width: parent.width - 36
            spacing: 8
            Repeater {
                model: [5, 15, 30, 45, 60, 90, 120, 180, 240, 480]
                Pastille { required property int modelData; texte: magasin.texteDuree(modelData); active: f.e.duree === modelData; onAppui: { magasin.changer(f.elementId, "estimate_minutes", modelData); durees.close() } }
            }
            Pastille { texte: L.t("Aucune"); active: !f.e.duree; onAppui: { magasin.changer(f.elementId, "estimate_minutes", ""); durees.close() } }
        }
    }
    Panneau {
        id: choixListe
        titre: L.t("Liste")
        LigneMenu { texte: L.t("Aucune"); active: !f.e.listeId; onAppui: { magasin.changer(f.elementId, "list_id", ""); choixListe.close() } }
        Repeater {
            model: magasin.listes
            LigneMenu { required property var modelData; icone: "liste"; texte: modelData.nom; active: f.e.listeId === modelData.id; onAppui: { magasin.changer(f.elementId, "list_id", modelData.id); choixListe.close() } }
        }
    }
    Panneau {
        id: selecteur
        property bool attente
        function montrer() { f.enregistrer(); recherche.clear(); open() }
        titre: attente ? L.t("À faire avant cette tâche") : f.e.tache ? L.t("Lier un mémo") : L.t("Lier une tâche")
        Champ { id: recherche; x: 18; width: parent.width - 36; placeholderText: L.t("Chercher") }
        Item { width: 1; height: 8 }
        Repeater {
            id: trouves
            model: selecteur.opened || selecteur.visible ? magasin.candidats(f.elementId, selecteur.attente, recherche.text) : []
            LigneMenu {
                required property var modelData
                texte: modelData.titre
                onAppui: {
                    selecteur.close()
                    if (!selecteur.attente)
                        magasin.lier(f.elementId, modelData.id)
                    else if (!magasin.attendre(f.elementId, modelData.id))
                        refus.open()
                }
            }
        }
        Text { visible: trouves.count === 0; x: 20; height: 60; verticalAlignment: Text.AlignVCenter; text: L.t("Aucun résultat"); color: Theme.discret; font.pixelSize: Theme.normal }
    }
    Panneau { id: refus; titre: L.t("Impossible : l'autre tâche attend déjà celle-ci.") }
    MenuElement { id: actions; elementId: f.elementId; dansFiche: true; onOuvrir: id => f.ouvrir(id) }
}
