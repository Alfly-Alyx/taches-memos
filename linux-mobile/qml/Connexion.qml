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
    header: Entete { titre: L.t("Connecter un compte"); onGauche: p.StackView.view.pop() }
    component Nom: Text { color: Theme.discret; font.pixelSize: Theme.petit; font.weight: Font.DemiBold; topPadding: 14; bottomPadding: 6 }
    component Aide: Text { width: parent.width; wrapMode: Text.Wrap; color: Theme.pale; font.pixelSize: Theme.petit; topPadding: 4 }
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
            x: 18
            width: parent.width - 36
            enabled: !p.attente
            Aide { text: L.t("Reprenez exactement les réglages de l'appli Android ou Windows, pseudo compris."); color: Theme.discret; font.pixelSize: Theme.petit + 1 }
            Nom { text: L.t("Stockage") }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: [["sftp", "SFTP"], ["nextcloud", "Nextcloud"], ["webdav", "WebDAV"]]
                    Pastille { required property var modelData; texte: modelData[1]; active: p.type === modelData[0]; onAppui: p.type = modelData[0] }
                }
            }
            Nom { text: L.t("Serveur") }
            Champ {
                id: serveur
                width: parent.width
                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                placeholderText: p.sftp ? "ftp.clusterXXX.hosting.ovh.net" : p.type === "nextcloud" ? "https://cloud.exemple.fr" : "https://exemple.fr/dav/"
            }
            Nom { visible: p.sftp; text: L.t("Port") }
            Champ { id: port; visible: p.sftp; width: 110; text: "22"; inputMethodHints: Qt.ImhDigitsOnly; validator: IntValidator { bottom: 1; top: 65535 } }
            Nom { text: L.t("Identifiant") }
            Champ { id: identifiant; width: parent.width; inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText }
            Flow {
                visible: p.sftp
                width: parent.width
                topPadding: 14
                spacing: 8
                Pastille { texte: L.t("Mot de passe"); active: !p.parCle; onAppui: p.parCle = false }
                Pastille { texte: L.t("Clé privée"); active: p.parCle; onAppui: p.parCle = true }
            }
            Nom { visible: !p.sftp || !p.parCle; text: L.t("Mot de passe") }
            Champ { id: mdp; visible: !p.sftp || !p.parCle; width: parent.width; echoMode: voir.checked ? TextInput.Normal : TextInput.Password; inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhSensitiveData }
            Row {
                x: -14
                visible: mdp.visible
                height: 40
                Rond { id: voir; property bool checked; coche: checked; height: 40; taille: 18; onBascule: checked = !checked }
                Text { height: 40; verticalAlignment: Text.AlignVCenter; text: L.t("Afficher le mot de passe"); color: Theme.discret; font.pixelSize: Theme.petit + 1; TapHandler { onTapped: voir.checked = !voir.checked } }
            }
            Nom { visible: p.sftp && p.parCle; text: L.t("Clé privée (texte complet)") }
            TextArea {
                id: cle
                visible: p.sftp && p.parCle
                width: parent.width
                height: 110
                clip: true
                padding: 12
                wrapMode: TextEdit.WrapAnywhere
                textFormat: TextEdit.PlainText
                color: Theme.texte
                font.pixelSize: Theme.petit
                font.family: "monospace"
                placeholderText: "-----BEGIN OPENSSH PRIVATE KEY-----"
                placeholderTextColor: Theme.pale
                background: Rectangle { radius: 10; color: Theme.tuile }
            }
            Nom { visible: cle.visible; text: L.t("Phrase de la clé, si elle en a une") }
            Champ { id: phrase; visible: cle.visible; width: parent.width; echoMode: TextInput.Password }
            Nom { text: L.t("Pseudo") }
            Champ { id: pseudo; width: parent.width; onAccepted: connecter.clicked(); inputMethodHints: Qt.ImhNoPredictiveText }
            Aide { text: L.t("Chaque personne a son espace sur le serveur, à son pseudo.") }
            Text { visible: text; width: parent.width; wrapMode: Text.Wrap; topPadding: 14; text: p.message; color: Theme.danger; font.pixelSize: Theme.normal }
            Item { width: 1; height: 18 }
            Bouton {
                id: connecter
                width: parent.width
                plein: true
                text: p.attente ? L.t("Connexion…") : L.t("Connecter")
                onClicked: {
                    Qt.inputMethod.commit()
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
}
