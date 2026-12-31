import QtQuick
import QtQuick.Controls.Basic

Page {
    id: p
    property string type: "sftp"
    property bool parCle
    property string message
    property bool attente
    readonly property bool sftp: type === "sftp"
    background: Rectangle { color: Theme.fond }
    header: Entete { titre: L.t("Compte et synchronisation"); onGauche: p.StackView.view.pop() }
    component Aide: Text { x: 14; width: parent.width - 28; wrapMode: Text.Wrap; color: Theme.discret; font.pixelSize: Theme.petit }
    Connections {
        target: synchro
        enabled: p.attente
        function onConnexionFinie(message) {
            p.attente = false
            p.message = message
            if (!message)
                p.StackView.view.pop(null)
        }
    }
    Defilant {
        anchors.fill: parent
        contentHeight: col.height + 30
        Column {
            id: col
            x: 16
            y: 16
            width: parent.width - 32
            spacing: 14
            enabled: !p.attente
            // Liste déroulante, comme un champ.
            Rectangle {
                id: choixType
                width: parent.width
                height: 48
                radius: 8
                color: "transparent"
                border.width: 1
                border.color: Theme.trait
                readonly property var noms: ({ sftp: "SFTP", nextcloud: "Nextcloud", webdav: "WebDAV" })
                Accessible.role: Accessible.ComboBox
                Accessible.name: L.t("Stockage") + " " + noms[p.type]
                Rectangle { x: 10; y: -height / 2; width: nomType.width + 8; height: nomType.height; color: Theme.fond; Text { id: nomType; x: 4; text: L.t("Stockage"); color: Theme.discret; font.pixelSize: Theme.petit } }
                Text { x: 14; anchors.verticalCenter: parent.verticalCenter; text: choixType.noms[p.type]; color: Theme.texte; font.pixelSize: Theme.moyen; font.weight: Font.DemiBold }
                Icone { anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter } nom: "derouler"; taille: 24 }
                MouseArea { anchors.fill: parent; onClicked: menu.ouvrir(choixType, ["sftp", "nextcloud", "webdav"].map(t => ({ texte: choixType.noms[t], coche: p.type === t, action: () => p.type = t }))) }
            }
            Text { width: parent.width; wrapMode: Text.Wrap; lineHeight: 1.2; text: L.t("Reprenez exactement les réglages de l'appli Android ou Windows, pseudo compris."); color: Theme.texte; font.pixelSize: Theme.moyen }
            Champ { id: pseudo; width: parent.width; etiquette: L.t("Pseudo"); inputMethodHints: Qt.ImhNoPredictiveText }
            Aide { text: L.t("Chaque personne a son espace sur le serveur, à son pseudo.") }
            Row {
                width: parent.width
                spacing: 12
                Champ {
                    id: serveur
                    width: parent.width - (port.visible ? port.width + 12 : 0)
                    etiquette: L.t("Serveur")
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                }
                Champ { id: port; visible: p.sftp; width: 84; etiquette: L.t("Port"); text: "22"; inputMethodHints: Qt.ImhDigitsOnly; validator: IntValidator { bottom: 1; top: 65535 } }
            }
            Aide { text: L.t("Exemple : %1").arg(p.sftp ? "ftp.clusterXXX.hosting.ovh.net" : p.type === "nextcloud" ? "https://cloud.exemple.fr" : "https://exemple.fr/dav/") }
            Champ { id: identifiant; width: parent.width; etiquette: L.t("Utilisateur"); inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText }
            Rectangle {
                visible: p.sftp
                width: parent.width
                height: 42
                radius: 8
                color: "transparent"
                border.width: 1
                border.color: Theme.trait
                Row {
                    anchors { fill: parent; margins: 1 }
                    Repeater {
                        model: [L.t("Mot de passe"), L.t("Clé privée")]
                        Rectangle {
                            required property int index
                            required property string modelData
                            width: parent.width / 2
                            height: parent.height
                            radius: 7
                            color: p.parCle === (index === 1) ? Theme.accentDoux : "transparent"
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: modelData
                            Text { anchors.centerIn: parent; text: parent.modelData; color: Theme.texte; font.pixelSize: 13; font.weight: Font.Medium }
                            MouseArea { anchors.fill: parent; onClicked: p.parCle = parent.index === 1 }
                        }
                    }
                }
            }
            Champ {
                id: mdp
                property bool montre
                visible: !p.sftp || !p.parCle
                width: parent.width
                rightPadding: 48
                etiquette: L.t("Mot de passe")
                echoMode: montre ? TextInput.Normal : TextInput.Password
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhSensitiveData
                BoutonIcone { anchors.right: parent.right; height: 48; nom: mdp.montre ? "masquer" : "voir"; taille: 20; couleur: Theme.discret; Accessible.name: L.t("Afficher le mot de passe"); onAppui: mdp.montre = !mdp.montre }
            }
            ZoneTexte {
                id: cle
                visible: p.sftp && p.parCle
                width: parent.width
                height: 110
                fond: Theme.fond
                clip: true
                wrapMode: TextEdit.WrapAnywhere
                font.pixelSize: Theme.petit
                font.family: "monospace"
                placeholderText: L.t("Clé privée (texte complet)")
            }
            Champ { id: phrase; visible: cle.visible; width: parent.width; etiquette: L.t("Phrase de la clé, si elle en a une"); echoMode: TextInput.Password }
            Text { visible: text; width: parent.width; wrapMode: Text.Wrap; text: p.message; color: Theme.danger; font.pixelSize: Theme.normal }
            Bouton {
                id: connecter
                width: parent.width
                plein: true
                text: p.attente ? L.t("Connexion…") : L.t("Connecter")
                onClicked: {
                    clavier.valider()
                    p.message = ""
                    p.attente = true
                    synchro.connecter({
                        type: p.type, serveur: serveur.text, port: parseInt(port.text) || 22, identifiant: identifiant.text,
                        motDePasse: mdp.visible ? mdp.text : "", clePrivee: cle.visible ? cle.text : "",
                        phraseCle: cle.visible ? phrase.text : "", pseudo: pseudo.text
                    })
                }
            }
        }
    }
    MenuDeroulant { id: menu }
}
