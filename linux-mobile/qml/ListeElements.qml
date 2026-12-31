import QtQuick
import QtQuick.Controls.Basic

// Onglet Tâches ou Mémos : la liste, puis le champ d'ajout en bas. Il passe en
// haut pendant la saisie si le clavier recouvre l'appli.
Item {
    id: o
    property bool memos
    signal ouvrir(string id)
    signal menu(string id)
    readonly property bool enHaut: clavier.recouvre && champ.activeFocus
    // Hauteur de la liste que le clavier peut cacher.
    readonly property real cache: enHaut ? Window.height * 0.4 : 0

    ListView {
        id: vue
        anchors { fill: parent; topMargin: o.enHaut ? ajout.height : 0; bottomMargin: o.enHaut ? 0 : ajout.height }
        clip: true
        model: o.memos ? modeleMemos : modeleTaches
        topMargin: 8
        bottomMargin: 8 + o.cache
        // Quelques lignes d'avance seulement : mémoire et processeur.
        cacheBuffer: 200
        reuseItems: true
        delegate: LigneElement {
            required property var donnees
            width: vue.width
            e: donnees
            onOuvrir: o.ouvrir(e.id)
            onMenu: o.menu(e.id)
        }
        section.property: "section"
        section.delegate: Text {
            required property string section
            leftPadding: 18
            topPadding: section ? 12 : 0
            bottomPadding: section ? 6 : 0
            height: section ? implicitHeight : 0
            visible: section
            text: section
            color: Theme.discret
            font.pixelSize: Theme.petit
            font.weight: Font.DemiBold
        }
        add: Transition { NumberAnimation { properties: "opacity"; from: 0; to: 1; duration: 160 } }
        displaced: Transition { NumberAnimation { properties: "y"; duration: 160; easing.type: Easing.OutCubic } NumberAnimation { property: "opacity"; to: 1; duration: 60 } }
        remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
        footer: Item {
            width: vue.width
            height: visible ? 52 : 0
            visible: !o.memos && magasin.nbTerminees > 0
            Bouton {
                anchors.centerIn: parent
                flat: true
                text: magasin.montrerTerminees ? L.t("Masquer les tâches terminées") : L.t("Terminées (%1)").arg(magasin.nbTerminees)
                onClicked: magasin.montrerTerminees = !magasin.montrerTerminees
            }
        }
        ScrollIndicator.vertical: ScrollIndicator {}
    }
    Column {
        visible: vue.count === 0
        anchors.centerIn: vue
        width: vue.width - 60
        spacing: 6
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: magasin.filtre ? L.t("Aucun résultat") : o.memos ? L.t("Aucun mémo") : L.t("Aucune tâche")
            color: Theme.texte
            font.pixelSize: Theme.normal + 1
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: magasin.filtre ? L.t("Rien ne correspond au filtre.") : o.memos ? L.t("Notez une idée, un code, une adresse…") : L.t("Écrivez une tâche dans le champ « Nouvelle tâche ».")
            color: Theme.discret
            font.pixelSize: Theme.petit + 1
        }
    }
    Rectangle {
        id: ajout
        y: o.enHaut ? 0 : parent.height - height
        width: parent.width
        height: 62
        color: Theme.fond
        Rectangle { y: o.enHaut ? parent.height - 1 : 0; width: parent.width; height: 1; color: Theme.trait }
        function valider() {
            // Texte encore en cours de saisie au clavier : pris en compte.
            clavier.valider()
            const id = magasin.ajouter(o.memos ? "memo" : "task", champ.text)
            champ.clear()
            if (id)
                montrer(vue.model.rang(id))
        }
        // Le nouvel élément est visible, au-dessus du clavier.
        function montrer(rang) {
            if (rang < 0)
                return
            vue.forceLayout()
            vue.positionViewAtIndex(rang, ListView.Contain)
            const e = vue.itemAtIndex(rang)
            const trop = e ? e.y + e.height - vue.contentY - (vue.height - o.cache) : 0
            if (trop > 0)
                vue.contentY += trop
        }
        Champ {
            id: champ
            objectName: o.memos ? "ajoutMemo" : "ajoutTache"
            anchors { left: parent.left; right: plus.left; leftMargin: 12; rightMargin: 8; verticalCenter: parent.verticalCenter }
            placeholderText: o.memos ? L.t("Nouveau mémo") : L.t("Nouvelle tâche")
            onAccepted: ajout.valider()
        }
        Rectangle {
            id: plus
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            width: 46
            height: 46
            radius: 10
            color: champ.length || champ.preeditText ? Theme.accent : Theme.tuile
            Accessible.role: Accessible.Button
            Accessible.name: L.t("Ajouter")
            Icone { anchors.centerIn: parent; nom: "plus"; taille: 26; color: champ.length || champ.preeditText ? Theme.surAccent : Theme.pale }
            MouseArea { anchors.fill: parent; onClicked: champ.length || champ.preeditText ? ajout.valider() : champ.forceActiveFocus() }
        }
    }
}
