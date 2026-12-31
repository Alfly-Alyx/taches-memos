import QtQuick
import QtQuick.Controls.Basic

// Fiche d'une tâche ou d'un mémo.
Page {
    id: f
    property string elementId
    signal ouvrir(string id)
    readonly property var e: { magasin.revision; return magasin.fiche(elementId) }
    readonly property bool existe: e.id !== undefined
    background: Rectangle { color: Theme.carte }
    // Supprimé ici ou par un autre appareil.
    onExisteChanged: if (!existe && StackView.view) StackView.view.pop(StackView.view.get(f.StackView.index - 1))
    // Titre et note : enregistrés à la fin de la saisie, au bout de 1,5 s
    // sans frappe, et en quittant la fiche.
    function enregistrer() {
        attente.stop()
        if (!existe)
            return
        clavier.valider()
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

    component Sous: Text { color: Theme.discret; font.pixelSize: Theme.petit; font.weight: Font.DemiBold; font.letterSpacing: 0.6 }
    function menuListe(element) {
        menu.ouvrir(element, [{ texte: L.t("Aucune"), coche: !e.listeId, action: () => magasin.changer(elementId, "list_id", "") }]
            .concat(magasin.listes.map(l => ({ texte: l.nom, coche: e.listeId === l.id, action: () => magasin.changer(elementId, "list_id", l.id) }))))
    }

    header: Entete {
        color: Theme.carte
        titre: f.e.tache ? L.t("Tâche") : L.t("Mémo")
        onGauche: f.StackView.view.pop()
        BoutonIcone { id: plus; nom: "points"; Accessible.name: L.t("Actions"); onAppui: { f.enregistrer(); actions.montrer(plus, f.elementId, true) } }
    }
    footer: Rectangle {
        height: 67
        color: Theme.carte
        Rectangle { width: parent.width; height: 1; color: Theme.trait }
        Bouton { id: suppr; x: 12; y: 11; danger: true; icone: "supprimer"; text: L.t("Supprimer"); onClicked: magasin.supprimer(f.elementId) }
        Bouton {
            visible: !!f.e.tache
            anchors { left: suppr.right; leftMargin: 10; right: parent.right; rightMargin: 16 }
            y: 11
            plein: true
            icone: f.e.faite ? "refaire" : "coche"
            text: f.e.faite ? L.t("Remettre à faire") : L.t("Terminer la tâche")
            onClicked: { f.enregistrer(); magasin.basculerFaite(f.elementId) }
        }
    }
    Defilant {
        anchors.fill: parent
        contentHeight: col.height + 32
        Column {
            id: col
            x: 24
            y: 12
            width: parent.width - 48
            Row {
                width: parent.width
                spacing: rond.visible ? 10 : 0
                Rond {
                    id: rond
                    visible: !!f.e.tache
                    width: 26
                    height: 46
                    taille: 22
                    coche: !!f.e.faite
                    onBascule: { f.enregistrer(); magasin.basculerFaite(f.elementId) }
                }
                TextArea {
                    id: titre
                    width: parent.width - (rond.visible ? rond.width + 10 : 0)
                    leftPadding: 0
                    rightPadding: 0
                    topPadding: 9
                    bottomPadding: 9
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: f.e.faite ? Theme.discret : Theme.texte
                    font.family: "Inter Display"
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.4
                    font.strikeout: !!f.e.faite
                    placeholderText: L.t("Titre")
                    placeholderTextColor: Theme.pale
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.surAccent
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
                topPadding: 10
                spacing: 8
                Pastille {
                    id: pEcheance
                    visible: !!f.e.tache
                    aRemplir: true
                    icone: "echeance"
                    active: !!f.e.echeance
                    alerte: !!f.e.enRetard && !f.e.faite
                    texte: f.e.echeanceTexte || L.t("Échéance")
                    onAppui: menu.ouvrir(pEcheance, dates.lignes(f.e.echeance, !!f.e.echeance, d => magasin.changer(f.elementId, "due_date", d)))
                }
                Pastille {
                    id: pImportance
                    visible: !!f.e.tache
                    aRemplir: true
                    icone: f.e.importance === 3 ? "importance" : "drapeau"
                    active: !!f.e.importance
                    alerte: f.e.importance === 3
                    texte: [ L.t("Importance"), L.t("Importance basse"), L.t("Importance normale"), L.t("Importance haute") ][f.e.importance || 0]
                    onAppui: menu.ouvrir(pImportance, [[3, L.t("Haute")], [2, L.t("Normale")], [1, L.t("Basse")], [0, L.t("Aucune")]]
                        .map(x => ({ texte: x[1], coche: f.e.importance === x[0], action: () => magasin.changer(f.elementId, "importance", x[0]) })))
                }
                Pastille {
                    id: pDuree
                    visible: !!f.e.tache
                    aRemplir: true
                    icone: "duree"
                    active: !!f.e.duree
                    texte: f.e.duree ? magasin.texteDuree(f.e.duree) : L.t("Durée")
                    onAppui: menu.ouvrir(pDuree, [5, 15, 30, 45, 60, 90, 120, 180, 240, 480]
                        .map(d => ({ texte: magasin.texteDuree(d), coche: f.e.duree === d, action: () => magasin.changer(f.elementId, "estimate_minutes", d) }))
                        .concat(f.e.duree ? [{ texte: L.t("Aucune"), coche: false, action: () => magasin.changer(f.elementId, "estimate_minutes", "") }] : []))
                }
                Pastille { id: pListe; aRemplir: true; icone: "liste"; active: !!f.e.listeNom; texte: f.e.listeNom || L.t("Liste"); onAppui: f.menuListe(pListe) }
            }
            Text { topPadding: 6; text: L.t("Touchez une pastille pour la changer"); color: Theme.pale; font.pixelSize: Theme.petit }
            Item {
                visible: !!f.e.tache
                width: parent.width
                height: 48
                readonly property int total: f.e.etapes ? f.e.etapes.length : 0
                readonly property int faites: f.e.etapes ? f.e.etapes.filter(x => x.f).length : 0
                Sous { id: sEtapes; y: 22; text: L.t("Étapes") }
                Text { id: compte; visible: parent.total > 0; anchors { left: sEtapes.right; leftMargin: 8; baseline: sEtapes.baseline } text: L.t("%1 sur %2").arg(parent.faites).arg(parent.total); color: Theme.pale; font.pixelSize: Theme.petit }
                Rectangle {
                    visible: parent.total > 0
                    anchors { left: compte.right; leftMargin: 10; right: parent.right; verticalCenter: sEtapes.verticalCenter }
                    height: 4
                    radius: 2
                    color: Theme.trait
                    Rectangle { width: parent.width * parent.parent.faites / Math.max(1, parent.parent.total); height: 4; radius: 2; color: Theme.accent }
                }
            }
            Repeater {
                model: f.e.tache ? f.e.etapes : []
                Item {
                    id: et
                    required property var modelData
                    width: col.width
                    height: 40
                    Rond { x: 3; height: 40; taille: 16; coche: !!et.modelData.f; onBascule: magasin.basculerEtape(f.elementId, et.modelData.id) }
                    TextField {
                        x: 48
                        width: parent.width - 48 - 40
                        height: 40
                        leftPadding: 0
                        text: et.modelData.t || ""
                        color: et.modelData.f ? Theme.discret : Theme.texte
                        font.pixelSize: Theme.moyen
                        font.strikeout: !!et.modelData.f
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.surAccent
                        background: null
                        onEditingFinished: if (text !== et.modelData.t) magasin.renommerEtape(f.elementId, et.modelData.id, text)
                    }
                    BoutonIcone { x: parent.width - 40; width: 40; height: 40; nom: "fermer"; taille: 16; couleur: Theme.pale; Accessible.name: L.t("Supprimer l'étape"); onAppui: magasin.renommerEtape(f.elementId, et.modelData.id, "") }
                }
            }
            Item {
                visible: !!f.e.tache
                width: parent.width
                height: 40
                Icone { x: 21; anchors.verticalCenter: parent.verticalCenter; nom: "plus"; taille: 18; color: Theme.accent }
                TextField {
                    x: 48
                    width: parent.width - x
                    height: 40
                    leftPadding: 0
                    color: Theme.texte
                    font.pixelSize: Theme.moyen
                    placeholderText: L.t("Ajouter une étape")
                    placeholderTextColor: Theme.accent
                    selectionColor: Theme.accent
                    selectedTextColor: Theme.surAccent
                    background: null
                    onAccepted: { clavier.valider(); magasin.ajouterEtape(f.elementId, text); clear() }
                }
            }
            Sous { visible: !!f.e.tache; topPadding: 22; bottomPadding: 8; text: L.t("Note") }
            Item { visible: !f.e.tache; width: 1; height: 22 }
            ZoneTexte {
                id: note
                width: parent.width
                height: Math.max(f.e.tache ? 74 : 300, contentHeight + topPadding + bottomPadding)
                leftPadding: f.e.tache ? 12 : 0
                rightPadding: leftPadding
                background.visible: !!f.e.tache
                placeholderText: f.e.tache ? L.t("Écrire une note…") : L.t("Écrivez ici…")
                onTextChanged: if (activeFocus) attente.restart()
                onActiveFocusChanged: if (!activeFocus) f.enregistrer()
            }
            Sous { topPadding: 22; bottomPadding: 8; text: L.t("Liens") }
            Repeater {
                model: f.e.relations || []
                Item {
                    id: rel
                    required property var modelData
                    width: col.width
                    height: 52
                    Rectangle { anchors { fill: parent; leftMargin: -8; rightMargin: -8 } radius: 8; color: zl.pressed ? Theme.survol : "transparent" }
                    MouseArea { id: zl; anchors.fill: parent; onClicked: { f.enregistrer(); f.ouvrir(rel.modelData.id) } }
                    Icone { anchors.verticalCenter: parent.verticalCenter; nom: rel.modelData.attente ? "attente" : !rel.modelData.tache ? "note" : rel.modelData.faite ? "fait" : "rond"; taille: 18 }
                    Column {
                        x: 36
                        width: parent.width - x - 44
                        anchors.verticalCenter: parent.verticalCenter
                        Text { width: parent.width; elide: Text.ElideRight; text: rel.modelData.titre; textFormat: Text.PlainText; color: Theme.texte; font.pixelSize: Theme.moyen + 1; font.strikeout: !!rel.modelData.faite }
                        Text { text: rel.modelData.attente ? L.t("Attend cette tâche") : rel.modelData.tache ? L.t("Tâche") : L.t("Mémo"); color: Theme.discret; font.pixelSize: Theme.petit }
                    }
                    BoutonIcone {
                        x: parent.width - 40
                        width: 40
                        height: 52
                        nom: rel.modelData.attente ? "fermer" : "delier"
                        taille: 18
                        couleur: Theme.discret
                        Accessible.name: rel.modelData.attente ? L.t("Ne plus attendre") : L.t("Retirer le lien")
                        onAppui: rel.modelData.attente ? magasin.nePlusAttendre(f.elementId, rel.modelData.id) : magasin.delier(f.elementId, rel.modelData.id)
                    }
                }
            }
            Flow {
                width: parent.width
                spacing: 8
                Pastille { aRemplir: true; icone: "lien"; texte: f.e.tache ? L.t("Lier un mémo") : L.t("Lier une tâche"); onAppui: { f.enregistrer(); selecteur.montrer(f.elementId, false) } }
                Pastille { visible: !!f.e.tache; aRemplir: true; icone: "attente"; texte: L.t("Attend une autre tâche"); onAppui: { f.enregistrer(); selecteur.montrer(f.elementId, true) } }
            }
            Text { visible: text; width: parent.width; topPadding: 8; wrapMode: Text.Wrap; text: f.e.bloque || ""; textFormat: Text.PlainText; color: Theme.discret; font.pixelSize: Theme.petit }
            Text { topPadding: 18; text: f.e.modifie || ""; color: Theme.pale; font.pixelSize: Theme.petit }
        }
    }

    MenuDeroulant { id: menu }
    ChoixDate { id: dates }
    MenuElement { id: actions; onOuvrirElement: id => f.ouvrir(id); onLier: id => selecteur.montrer(id, false) }
    Selecteur {
        id: selecteur
        onChoix: id => {
            if (!attente)
                magasin.lier(f.elementId, id)
            else if (!magasin.attendre(f.elementId, id))
                refus.open()
        }
    }
    Dialogue { id: refus; titre: L.t("Impossible : l'autre tâche attend déjà celle-ci."); valider: "" }
}
