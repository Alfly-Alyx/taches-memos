import QtQuick
import QtQuick.Controls.Basic

ApplicationWindow {
    id: fenetre
    width: 360
    height: 720
    minimumWidth: 300
    minimumHeight: 240
    visible: true
    title: L.t("Tâches et mémos")
    color: Theme.fond

    function fiche(id) { if (id) pile.push("Fiche.qml", { elementId: id }) }
    Connections {
        target: pile.currentItem
        ignoreUnknownSignals: true
        function onOuvrir(id) { fenetre.fiche(id) }
    }

    StackView {
        id: pile
        anchors.fill: parent
        focus: true
        // Échap ou touche Retour : page précédente.
        Keys.onPressed: ev => {
            if ((ev.key === Qt.Key_Escape || ev.key === Qt.Key_Back) && depth > 1) {
                pop()
                ev.accepted = true
            }
        }
        pushEnter: Transition { NumberAnimation { property: "x"; from: pile.width; to: 0; duration: 180; easing.type: Easing.OutCubic } }
        pushExit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 1; duration: 180 } }
        popEnter: Transition { NumberAnimation { property: "opacity"; from: 1; to: 1; duration: 150 } }
        popExit: Transition { NumberAnimation { property: "x"; from: 0; to: pile.width; duration: 150; easing.type: Easing.InCubic } }

        initialItem: Page {
            id: accueil
            background: Rectangle { color: Theme.fond }
            header: Column {
                Entete {
                    icone: "menu"
                    titre: magasin.titre
                    onGauche: volet.open()
                    BoutonIcone {
                        nom: "chercher"
                        couleur: barre.visible ? Theme.accent : Theme.texte
                        Accessible.name: L.t("Filtrer")
                        onAppui: { barre.visible = !barre.visible; barre.visible ? filtre.forceActiveFocus() : filtre.clear() }
                    }
                    BoutonIcone { nom: "tri"; Accessible.name: L.t("Trier"); onAppui: tri.open() }
                    BoutonIcone {
                        id: boutonSynchro
                        visible: synchro.configuree
                        nom: synchro.erreur && !synchro.enCours ? "probleme" : "synchro"
                        couleur: synchro.erreur && !synchro.enCours ? Theme.danger : synchro.enCours ? Theme.accent : Theme.texte
                        Accessible.name: L.t("Synchroniser maintenant")
                        onAppui: synchro.erreur ? pile.push("Parametres.qml") : synchro.synchroniser(true)
                    }
                }
                Item {
                    id: barre
                    visible: false
                    width: parent.width
                    height: 54
                    Champ {
                        id: filtre
                        x: 12
                        width: parent.width - 24
                        inputMethodHints: Qt.ImhNoPredictiveText
                        placeholderText: L.t("Filtrer par mot-clé")
                        onTextChanged: magasin.filtre = text
                    }
                }
                Row {
                    Repeater {
                        model: [L.t("Tâches (%1)").arg(magasin.nbTaches), L.t("Mémos (%1)").arg(magasin.nbMemos)]
                        Item {
                            id: onglet
                            required property int index
                            required property string modelData
                            readonly property bool actif: pages.currentIndex === index
                            width: accueil.width / 2
                            height: 44
                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData
                            Accessible.onPressAction: pages.currentIndex = index
                            Text { anchors.centerIn: parent; text: onglet.modelData; color: onglet.actif ? Theme.accent : Theme.discret; font.pixelSize: Theme.normal; font.weight: Font.DemiBold }
                            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: onglet.actif ? 2 : 1; color: onglet.actif ? Theme.accent : Theme.trait }
                            MouseArea { anchors.fill: parent; onClicked: pages.currentIndex = onglet.index }
                        }
                    }
                }
            }
            SwipeView {
                id: pages
                anchors.fill: parent
                clip: true
                ListeElements { onOuvrir: id => fenetre.fiche(id); onMenu: id => menuElement.montrer(id) }
                ListeElements { memos: true; onOuvrir: id => fenetre.fiche(id); onMenu: id => menuElement.montrer(id) }
            }
        }
    }

    MenuElement { id: menuElement; onOuvrir: id => fenetre.fiche(id) }
    Panneau {
        id: tri
        titre: L.t("Trier les tâches")
        LigneMenu { texte: L.t("Priorité"); detail: L.t("Importance et échéance"); active: magasin.parPriorite; onAppui: { magasin.parPriorite = true; tri.close() } }
        LigneMenu { texte: L.t("Ordre de création"); active: !magasin.parPriorite; onAppui: { magasin.parPriorite = false; tri.close() } }
    }
    Volet {
        id: volet
        interactive: pile.depth === 1
        onParametres: pile.push("Parametres.qml")
        onNommer: (id, nom) => { dialogueNom.idListe = id; nomListe.text = nom; dialogueNom.open(); nomListe.forceActiveFocus() }
        onSupprimer: (id, nom) => { dialogueSuppression.idListe = id; dialogueSuppression.nom = nom; dialogueSuppression.open() }
    }
    Panneau {
        id: dialogueNom
        property string idListe
        focus: true
        titre: idListe ? L.t("Renommer la liste") : L.t("Nouvelle liste")
        function valider() {
            Qt.inputMethod.commit()
            if (idListe)
                magasin.renommerListe(idListe, nomListe.text)
            else
                magasin.creerListe(nomListe.text)
            close()
            volet.close()
        }
        Champ { id: nomListe; x: 18; width: parent.width - 36; placeholderText: L.t("Nom"); onAccepted: dialogueNom.valider() }
        Item { width: 1; height: 12 }
        Bouton { x: 18; width: parent.width - 36; plein: true; text: L.t("Enregistrer"); onClicked: dialogueNom.valider() }
    }
    Panneau {
        id: dialogueSuppression
        property string idListe
        property string nom
        titre: L.t("Supprimer la liste « %1 » ?").arg(nom)
        Text { x: 20; width: parent.width - 40; bottomPadding: 14; wrapMode: Text.Wrap; text: L.t("Ses tâches et ses mémos seront supprimés aussi."); color: Theme.discret; font.pixelSize: Theme.normal }
        Bouton { x: 18; width: parent.width - 36; danger: true; text: L.t("Supprimer"); onClicked: { magasin.supprimerListe(dialogueSuppression.idListe); dialogueSuppression.close(); volet.close() } }
    }

    // « Supprimé · Annuler », au-dessus du champ d'ajout.
    Rectangle {
        id: annulation
        property bool montree
        z: 10
        x: 12
        width: parent.width - 24
        height: 48
        radius: 10
        color: Theme.sombre ? "#EDEDEF" : "#2B2B2E"
        y: parent.height - (pile.depth === 1 ? 74 : 12) - height
        visible: opacity > 0
        opacity: montree ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 140 } }
        Connections {
            target: magasin
            function onChange() {
                if (magasin.annulable && !annulation.vu) { annulation.montree = true; cache.restart() }
                if (!magasin.annulable) annulation.montree = false
                annulation.vu = magasin.annulable
            }
        }
        property bool vu
        Timer { id: cache; interval: 6000; onTriggered: { annulation.montree = false; magasin.oublierSuppression() } }
        Text { x: 16; anchors.verticalCenter: parent.verticalCenter; text: L.t("Supprimé"); color: Theme.sombre ? "#1D1D1F" : "#FFFFFF"; font.pixelSize: Theme.normal }
        Text {
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            text: L.t("Annuler")
            color: Theme.sombre ? "#1A9467" : "#4CC38A"
            font.pixelSize: Theme.normal
            font.weight: Font.DemiBold
            MouseArea { anchors.fill: parent; anchors.margins: -14; onClicked: magasin.annulerSuppression() }
        }
    }
}
