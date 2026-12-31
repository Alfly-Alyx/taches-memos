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

    // La saisie est finie : le clavier ne se rouvre pas au retour.
    function finSaisie() { accueil.forceActiveFocus() }
    function fiche(id) { finSaisie(); if (id) pile.push("Fiche.qml", { elementId: id }) }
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
            if (ev.key !== Qt.Key_Escape && ev.key !== Qt.Key_Back)
                return
            const liste = pages.currentItem
            if (depth > 1)
                pop()
            else if (liste.choisis.length)
                liste.choisis = []
            else
                return
            ev.accepted = true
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
                    onGauche: { fenetre.finSaisie(); volet.open() }
                    BoutonIcone {
                        nom: "chercher"
                        couleur: barre.visible ? Theme.accent : Theme.texte
                        Accessible.name: L.t("Filtrer")
                        onAppui: { barre.visible = !barre.visible; if (barre.visible) filtre.forceActiveFocus(); else fenetre.toutAfficher() }
                    }
                    BoutonIcone {
                        id: boutonTri
                        nom: "tri"
                        taille: 20
                        Accessible.name: L.t("Trier")
                        onAppui: { fenetre.finSaisie(); tri.ouvrir(boutonTri, [
                            { texte: L.t("Priorité"), coche: magasin.parPriorite, action: () => magasin.parPriorite = true },
                            { texte: L.t("Ordre de création"), coche: !magasin.parPriorite, action: () => magasin.parPriorite = false }]) }
                    }
                    BoutonIcone {
                        nom: !synchro.configuree ? "horsLigne" : synchro.enCours ? "synchro" : synchro.erreur ? "probleme" : "enLigne"
                        opacity: synchro.enCours ? 0.5 : 1
                        Accessible.name: synchro.configuree ? L.t("Synchroniser maintenant") : L.t("Connecter un compte")
                        onAppui: !synchro.configuree ? pile.push("Connexion.qml") : synchro.erreur ? pile.push("Parametres.qml") : synchro.synchroniser(true)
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
                            height: 48
                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData
                            Accessible.onPressAction: pages.currentIndex = index
                            Text { id: nomOnglet; anchors.centerIn: parent; text: onglet.modelData; color: onglet.actif ? Theme.texte : Theme.discret; font.pixelSize: 13; font.weight: onglet.actif ? Font.DemiBold : Font.Medium }
                            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.trait }
                            Item {
                                visible: onglet.actif
                                anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                                width: nomOnglet.width
                                height: 3
                                clip: true
                                Rectangle { width: parent.width; height: 6; radius: 3; color: Theme.accent }
                            }
                            MouseArea { anchors.fill: parent; onClicked: pages.currentIndex = onglet.index }
                        }
                    }
                }
                Column {
                    id: barre
                    visible: false
                    x: 12
                    width: parent.width - 24
                    topPadding: 10
                    bottomPadding: 2
                    spacing: 8
                    TextField {
                        id: filtre
                        width: parent.width
                        height: 38
                        leftPadding: 36
                        rightPadding: 36
                        color: Theme.texte
                        font.pixelSize: Theme.moyen
                        inputMethodHints: Qt.ImhNoPredictiveText
                        placeholderText: L.t("Filtrer par mot-clé")
                        placeholderTextColor: Theme.pale
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.surAccent
                        onTextChanged: magasin.filtre = text
                        background: Rectangle { radius: 8; color: Theme.survol; border.width: filtre.activeFocus ? 1.2 : 0; border.color: Theme.accent }
                        Icone { x: 9; anchors.verticalCenter: parent.verticalCenter; nom: "chercher"; taille: 18 }
                        BoutonIcone { visible: filtre.length > 0; anchors.right: parent.right; width: 38; height: 38; nom: "fermer"; taille: 16; couleur: Theme.discret; Accessible.name: L.t("Effacer"); onAppui: filtre.clear() }
                    }
                    Flow {
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: pages.currentIndex === 0 ? [[3, L.t("Haute"), "importance"], [2, L.t("Normale"), "drapeau"], [1, L.t("Basse"), "drapeau"], [0, L.t("Sans"), "sans"]] : []
                            Pastille {
                                required property var modelData
                                petite: true
                                icone: modelData[2]
                                texte: modelData[1]
                                active: (magasin.filtreImportance & 1 << modelData[0]) !== 0
                                onAppui: magasin.filtreImportance ^= 1 << modelData[0]
                            }
                        }
                        Text {
                            visible: magasin.filtreImportance !== 0 || magasin.filtre
                            height: 30
                            leftPadding: 8
                            verticalAlignment: Text.AlignVCenter
                            text: L.t("Tout afficher")
                            color: Theme.discret
                            font.pixelSize: 13
                            font.weight: Font.Medium
                            TapHandler { onTapped: fenetre.toutAfficher() }
                        }
                    }
                }
            }
            SwipeView {
                id: pages
                anchors.fill: parent
                clip: true
                onCurrentIndexChanged: fenetre.finSaisie()
                ListeElements { onOuvrir: id => fenetre.fiche(id) }
                ListeElements { memos: true; onOuvrir: id => fenetre.fiche(id) }
            }
        }
    }

    function toutAfficher() { filtre.clear(); magasin.filtreImportance = 0 }
    MenuDeroulant { id: tri }
    Volet {
        id: volet
        interactive: pile.depth === 1
        onParametres: pile.push("Parametres.qml")
        onNommer: (id, nom) => { dialogueNom.idListe = id; nomListe.text = nom; dialogueNom.open(); nomListe.forceActiveFocus() }
        onSupprimer: (id, nom) => { dialogueSuppression.idListe = id; dialogueSuppression.nom = nom; dialogueSuppression.open() }
    }
    Dialogue {
        id: dialogueNom
        property string idListe
        titre: idListe ? L.t("Renommer la liste") : L.t("Nouvelle liste")
        possible: nomListe.text.trim() || nomListe.preeditText
        onValide: {
            clavier.valider()
            if (!nomListe.text.trim())
                return
            if (idListe)
                magasin.renommerListe(idListe, nomListe.text)
            else
                magasin.creerListe(nomListe.text)
            close()
            volet.close()
        }
        Champ { id: nomListe; x: 24; width: parent.width - 48; fond: Theme.carte; placeholderText: L.t("Nom"); onAccepted: dialogueNom.valide() }
    }
    Dialogue {
        id: dialogueSuppression
        property string idListe
        property string nom
        titre: L.t("Supprimer la liste « %1 » ?").arg(nom)
        valider: L.t("Supprimer")
        onValide: { magasin.supprimerListe(idListe); close(); volet.close() }
        Text { x: 24; width: parent.width - 48; wrapMode: Text.Wrap; text: L.t("Ses tâches et ses mémos seront supprimés aussi."); color: Theme.texte; font.pixelSize: Theme.moyen }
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
        y: parent.height - (pile.depth === 1 ? 80 : 12) - height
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
