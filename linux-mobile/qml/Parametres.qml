import QtQuick
import QtQuick.Controls.Basic

Page {
    id: p
    background: Rectangle { color: Theme.volet }
    header: Entete { color: Theme.volet; titre: L.t("Paramètres"); onGauche: p.StackView.view.pop() }
    component Titre: Text { x: 20; topPadding: 20; bottomPadding: 6; color: Theme.pale; font.pixelSize: Theme.petit - 1; font.weight: Font.DemiBold }
    component Para: Text { x: 20; width: parent.width - 40; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Theme.discret; font.pixelSize: Theme.petit + 1 }
    Flickable {
        anchors.fill: parent
        contentHeight: col.height + 30
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: parent.width
            Titre { text: L.t("SYNCHRONISATION") }
            LigneMenu {
                visible: !synchro.configuree
                icone: "synchro"
                texte: L.t("Connecter un compte")
                detail: L.t("Pour retrouver les tâches et mémos de l'appli Android ou Windows")
                onAppui: p.StackView.view.push("Connexion.qml")
            }
            Column {
                visible: synchro.configuree
                width: parent.width
                Para { text: synchro.compte; color: Theme.texte }
                Para { topPadding: 4; text: synchro.enCours ? L.t("Synchronisation en cours…") : L.t("Dernière réussite : %1").arg(synchro.derniere) }
                Para { visible: text; topPadding: 6; text: synchro.erreur; color: Theme.danger }
                Item { width: 1; height: 10 }
                LigneMenu { icone: "synchro"; enabled: !synchro.enCours; opacity: enabled ? 1 : 0.5; texte: L.t("Synchroniser maintenant"); onAppui: synchro.synchroniser(true) }
                LigneMenu { icone: "modifier"; enabled: !synchro.enCours; opacity: enabled ? 1 : 0.5; texte: L.t("Modifier le mot de passe"); onAppui: { mdp.clear(); nouveauMdp.message = ""; nouveauMdp.open(); mdp.forceActiveFocus() } }
                LigneMenu { icone: "fermer"; danger: true; enabled: !synchro.enCours; opacity: enabled ? 1 : 0.5; texte: L.t("Déconnecter cet appareil"); onAppui: deconnexion.open() }
            }
            Titre { text: L.t("À PROPOS") }
            Para { text: L.t("Tâches et mémos pour Linux mobile, version %1").arg(versionAppli); color: Theme.texte }
            Para { topPadding: 6; text: L.t("Logiciel libre sous licence GPL-3.0, sans IA. Les données restent sur vos appareils et sur votre serveur, où elles sont chiffrées avant l'envoi.") }
            LigneMenu { texte: "github.com/Alfly-Alyx/taches-memos"; icone: "lien"; onAppui: Qt.openUrlExternally("https://github.com/Alfly-Alyx/taches-memos") }
        }
    }
    Panneau {
        id: nouveauMdp
        property string message
        focus: true
        titre: L.t("Modifier le mot de passe")
        Champ { id: mdp; x: 18; width: parent.width - 36; echoMode: TextInput.Password; placeholderText: L.t("Nouveau mot de passe du serveur") }
        Para { visible: text; topPadding: 8; text: nouveauMdp.message; color: Theme.danger }
        Item { width: 1; height: 12 }
        Bouton { x: 18; width: parent.width - 36; plein: true; enabled: mdp.length > 0 && !synchro.enCours; text: L.t("Enregistrer"); onClicked: synchro.changerMotDePasse(mdp.text) }
        Connections {
            target: synchro
            enabled: nouveauMdp.visible
            function onConnexionFinie(message) { nouveauMdp.message = message; if (!message) nouveauMdp.close() }
        }
    }
    Panneau {
        id: deconnexion
        titre: L.t("Déconnecter cet appareil ?")
        Para { bottomPadding: 14; text: L.t("Les tâches et mémos restent sur ce téléphone et sur le serveur, mais ne sont plus synchronisés.") }
        Bouton { x: 18; width: parent.width - 36; danger: true; text: L.t("Déconnecter"); onClicked: { synchro.deconnecter(); deconnexion.close() } }
    }
}
