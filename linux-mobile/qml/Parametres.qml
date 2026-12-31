import QtQuick
import QtQuick.Controls.Basic

Page {
    id: p
    background: Rectangle { color: Theme.volet }
    header: Entete { color: Theme.volet; titre: L.t("Paramètres"); onGauche: p.StackView.view.pop() }
    component Titre: Text { x: 24; topPadding: 22; bottomPadding: 8; color: Theme.pale; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.2 }
    component Para: Text { width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Theme.discret; font.pixelSize: Theme.moyen }
    component Carte: Rectangle {
        default property alias contenu: c.data
        x: 20
        width: parent.width - 40
        height: c.height
        radius: 12
        color: Theme.carte
        border.width: 1
        border.color: Theme.trait
        Column { id: c; x: 1; width: parent.width - 2; topPadding: 2; bottomPadding: 2 }
    }
    Flickable {
        anchors.fill: parent
        contentHeight: col.height + 30
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: parent.width
            Titre { text: L.t("SYNCHRONISATION") }
            Carte {
                LigneMenu {
                    carre: true
                    fleche: !synchro.configuree
                    icone: !synchro.configuree ? "horsLigne" : synchro.erreur ? "probleme" : "enLigne"
                    texte: synchro.configuree ? L.t("Compte et synchronisation") : L.t("Connecter un compte")
                    detail: synchro.configuree
                        ? synchro.compte + "\n" + (synchro.enCours ? L.t("Synchronisation en cours…") : L.t("Dernière réussite : %1").arg(synchro.derniere))
                        : L.t("Pour retrouver les tâches et mémos de l'appli Android ou Windows")
                    onAppui: if (!synchro.configuree) p.StackView.view.push("Connexion.qml")
                }
                Para { visible: synchro.configuree && text; leftPadding: 64; rightPadding: 16; bottomPadding: 10; text: synchro.erreur; color: Theme.danger; font.pixelSize: Theme.petit }
                LigneMenu { visible: synchro.configuree; carre: true; icone: "synchro"; enabled: !synchro.enCours; opacity: enabled ? 1 : 0.5; texte: L.t("Synchroniser maintenant"); onAppui: synchro.synchroniser(true) }
                LigneMenu { visible: synchro.configuree; carre: true; icone: "cle"; enabled: !synchro.enCours; opacity: enabled ? 1 : 0.5; texte: L.t("Modifier le mot de passe"); onAppui: { mdp.clear(); nouveauMdp.message = ""; nouveauMdp.open(); mdp.forceActiveFocus() } }
                LigneMenu { visible: synchro.configuree; carre: true; icone: "deconnecter"; danger: true; enabled: !synchro.enCours; opacity: enabled ? 1 : 0.5; texte: L.t("Déconnecter cet appareil"); onAppui: deconnexion.open() }
            }
            Titre { text: L.t("À PROPOS") }
            Carte {
                LigneMenu {
                    carre: true
                    icone: "info"
                    texte: L.t("Tâches et mémos")
                    detail: L.t("Version %1 pour Linux mobile").arg(versionAppli) + "\n" + L.t("Logiciel libre sous licence GPL-3.0, sans IA. Les données restent sur vos appareils et sur votre serveur, où elles sont chiffrées avant l'envoi.")
                }
                LigneMenu { carre: true; fleche: true; texte: L.t("Code source"); detail: "github.com/Alfly-Alyx/taches-memos"; icone: "ouvrir"; onAppui: Qt.openUrlExternally("https://github.com/Alfly-Alyx/taches-memos") }
            }
        }
    }
    Dialogue {
        id: nouveauMdp
        property string message
        titre: L.t("Modifier le mot de passe")
        valider: L.t("Enregistrer")
        possible: mdp.length > 0 && !synchro.enCours
        onValide: synchro.changerMotDePasse(mdp.text)
        Champ { id: mdp; x: 24; width: parent.width - 48; fond: Theme.carte; echoMode: TextInput.Password; placeholderText: L.t("Nouveau mot de passe du serveur") }
        Para { visible: text; leftPadding: 24; rightPadding: 24; text: nouveauMdp.message; color: Theme.danger }
        Connections {
            target: synchro
            enabled: nouveauMdp.visible
            function onConnexionFinie(message) { nouveauMdp.message = message; if (!message) nouveauMdp.close() }
        }
    }
    Dialogue {
        id: deconnexion
        titre: L.t("Déconnecter cet appareil ?")
        valider: L.t("Déconnecter")
        danger: true
        onValide: { synchro.deconnecter(); close() }
        Para { leftPadding: 24; rightPadding: 24; text: L.t("Les tâches et mémos restent sur ce téléphone et sur le serveur, mais ne sont plus synchronisés.") }
    }
}
