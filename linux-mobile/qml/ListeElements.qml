import QtQuick
import QtQuick.Controls.Basic

// Onglet Tâches ou Mémos : filtre, liste, puis le champ d'ajout en bas, juste
// au-dessus du clavier pendant la saisie.
Item {
    id: o
    property bool memos
    property var choisis: []
    signal ouvrir(string id)
    // Clavier qui recouvre l'appli sans que sa hauteur soit connue.
    readonly property bool enHaut: clavier.recouvre && !clavier.hauteur && champ.activeFocus
    // Le champ monte et descend avec le clavier.
    property real bas: clavier.hauteur
    Behavior on bas { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
    // Hauteur de la liste que le clavier peut cacher.
    readonly property real cache: enHaut ? Window.height * 0.4 : 0
    readonly property var modele: memos ? modeleMemos : modeleTaches
    function basculer(id) { choisis = choisis.includes(id) ? choisis.filter(x => x !== id) : choisis.concat([id]) }
    // Un élément qui n'est plus affiché n'est plus choisi.
    Connections {
        target: magasin
        function onChange() { if (o.choisis.length) Qt.callLater(() => { o.choisis = o.choisis.filter(id => o.modele.rang(id) >= 0) }) }
    }

    Flickable {
        id: periodes
        visible: !o.memos && magasin.planifie
        y: o.enHaut ? ajout.height : 0
        width: parent.width
        height: visible ? 46 : 0
        contentWidth: ligne.width + 24
        clip: true
        Row {
            id: ligne
            x: 12
            y: 8
            spacing: 6
            Repeater {
                model: [[-1, L.t("Toutes")], [0, L.t("En retard")], [1, L.t("Aujourd'hui")], [2, L.t("Demain")], [3, L.t("Cette semaine")], [4, L.t("Plus tard")]]
                Pastille { required property var modelData; petite: true; texte: modelData[1]; active: magasin.periode === modelData[0]; onAppui: magasin.periode = modelData[0] }
            }
        }
    }
    ListView {
        id: vue
        property string vol
        anchors { fill: parent; topMargin: (o.enHaut ? ajout.height : 0) + periodes.height; bottomMargin: o.enHaut ? 0 : ajout.height + o.bas }
        clip: true
        model: o.modele
        topMargin: 8
        bottomMargin: 8 + o.cache + (barre.visible ? barre.height + 8 : 0)
        // Quelques lignes d'avance seulement : mémoire et processeur.
        cacheBuffer: 200
        reuseItems: true
        delegate: LigneElement {
            required property var donnees
            width: vue.width
            e: donnees
            choisi: o.choisis.includes(e.id)
            enVol: vue.vol === e.id
            onOuvrir: o.choisis.length ? o.basculer(e.id) : o.ouvrir(e.id)
            onAppuiLong: { vue.forceActiveFocus(); o.basculer(e.id) }
        }
        section.property: "section"
        section.delegate: Item {
            id: sect
            required property string section
            readonly property bool terminees: section === L.t("Terminées")
            width: vue.width
            height: !section ? 0 : terminees ? 48 : 36
            visible: section
            Text {
                visible: !sect.terminees
                x: 12
                anchors { bottom: parent.bottom; bottomMargin: 5 }
                text: sect.section
                color: sect.section === L.t("En retard") ? Theme.danger : Theme.discret
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            Terminees { visible: sect.terminees; anchors.fill: parent }
        }
        component Terminees: Item {
            Icone { id: fl; x: 14; anchors.verticalCenter: parent.verticalCenter; nom: "droite"; taille: 18; rotation: magasin.montrerTerminees ? 90 : 0 }
            Text { id: tx; anchors { left: fl.right; leftMargin: 8; verticalCenter: parent.verticalCenter } text: L.t("Terminées (%1)").arg(magasin.nbTerminees); color: Theme.discret; font.pixelSize: 13; font.weight: Font.Medium }
            Rectangle { anchors { left: tx.right; leftMargin: 12; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter } height: 1; color: Theme.trait }
            MouseArea { anchors.fill: parent; onClicked: magasin.montrerTerminees = !magasin.montrerTerminees }
        }
        displaced: Transition { NumberAnimation { properties: "y"; duration: 160; easing.type: Easing.OutCubic } }
        remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
        footer: Terminees {
            width: vue.width
            height: visible ? 56 : 0
            visible: !o.memos && magasin.nbTerminees > 0 && !magasin.montrerTerminees
        }
        ScrollIndicator.vertical: ScrollIndicator {}
    }
    Column {
        id: vide
        readonly property bool filtre: !!magasin.filtre || (!o.memos && magasin.filtreImportance !== 0)
        visible: vue.count === 0
        anchors.horizontalCenter: vue.horizontalCenter
        y: vue.y + Math.max(24, (vue.height - o.cache - height - 56) / 2)
        width: vue.width - 48
        spacing: 4
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 64
            height: 64
            radius: 32
            color: Theme.accentDoux
            Icone { anchors.centerIn: parent; nom: vide.filtre ? "aucunFiltre" : o.memos ? "ecrire" : "toutFait"; taille: 30; color: Theme.accent }
        }
        Item { width: 1; height: 8 }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: vide.filtre ? L.t("Aucun résultat") : o.memos ? L.t("Aucun mémo") : L.t("Aucune tâche")
            color: Theme.texte
            font.pixelSize: Theme.moyen
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            lineHeight: 1.15
            text: vide.filtre ? L.t("Rien ne correspond au filtre.") : o.memos ? L.t("Notez une idée, un code, une adresse…")
                : magasin.planifie ? L.t("Aucune tâche dans cette période.") : L.t("Ajoutez ce que vous avez à faire, ou profitez du calme.")
            color: Theme.discret
            font.pixelSize: Theme.moyen
        }
    }
    BarreSelection {
        id: barre
        memos: o.memos
        ids: o.choisis
        anchors { left: parent.left; right: parent.right; margins: 8; bottom: ajout.top }
        onOuvrir: id => o.ouvrir(id)
        onFermer: o.choisis = []
    }
    // Clavier replié à la main : un appui sous le champ le remet en bas.
    MouseArea { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: o.bas; onClicked: vue.forceActiveFocus() }
    Rectangle {
        id: ajout
        objectName: "ajout"
        y: o.enHaut ? 0 : parent.height - height - o.bas
        width: parent.width
        height: 72
        color: Theme.fond
        Rectangle { y: o.enHaut ? parent.height - 1 : 0; width: parent.width; height: 1; color: Theme.trait }
        function valider() {
            // Texte encore en cours de saisie au clavier : pris en compte.
            clavier.valider()
            const texte = champ.text.trim()
            const id = magasin.ajouter(o.memos ? "memo" : "task", texte)
            champ.clear()
            if (id)
                montrer(id, texte)
        }
        // La liste défile jusqu'au nouvel élément, au-dessus du clavier, puis
        // le texte tapé vole du champ jusqu'à sa ligne.
        function montrer(id, texte) {
            const rang = o.modele.rang(id)
            if (rang < 0)
                return
            vue.forceLayout()
            vue.positionViewAtIndex(rang, ListView.Contain)
            const e = vue.itemAtIndex(rang)
            if (!e)
                return
            const trop = e.y + e.height - vue.contentY - (vue.height - o.cache)
            if (trop > 0)
                vue.contentY += trop
            const de = champ.mapToItem(o, champ.leftPadding, (champ.height - volant.height) / 2)
            const a = e.titre.mapToItem(o, 0, 0)
            volant.text = texte
            volant.width = e.titre.width
            vol.stop()
            vx.from = de.x; vx.to = a.x
            vy.from = de.y; vy.to = a.y
            vue.vol = id
            vol.start()
        }
        Rectangle { visible: champ.activeFocus; anchors { fill: cadre; margins: -3 } radius: 13; color: Qt.alpha(Theme.accent, 0.12) }
        Rectangle { visible: !champ.activeFocus; anchors { fill: cadre; margins: -1; topMargin: 1; bottomMargin: -3 } radius: 11; color: "#0B000000" }
        Rectangle {
            id: cadre
            x: 12
            y: 11
            width: parent.width - 24
            height: 51
            radius: 10
            color: Theme.carte
            border.width: 1
            border.color: Qt.tint(Theme.carte, Qt.alpha(Theme.accent, champ.activeFocus ? 0.6 : 0.45))
            Rectangle {
                x: 11
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                height: 28
                radius: 14
                color: Theme.accent
                Accessible.role: Accessible.Button
                Accessible.name: L.t("Ajouter")
                Icone { anchors.centerIn: parent; nom: "plus"; taille: 20; color: Theme.surAccent }
                MouseArea { anchors { fill: parent; margins: -11 } onClicked: champ.length || champ.preeditText ? ajout.valider() : champ.forceActiveFocus() }
            }
            TextField {
                id: champ
                objectName: o.memos ? "ajoutMemo" : "ajoutTache"
                anchors { fill: parent; leftMargin: 49 }
                leftPadding: 0
                rightPadding: 12
                color: Theme.texte
                font.pixelSize: Theme.normal
                placeholderText: o.memos ? L.t("Nouveau mémo") : L.t("Nouvelle tâche")
                placeholderTextColor: Theme.discret
                selectionColor: Theme.accent
                selectedTextColor: Theme.surAccent
                background: null
                onAccepted: ajout.valider()
            }
        }
    }
    Text {
        id: volant
        visible: vol.running
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.texte
        font.pixelSize: Theme.normal
        lineHeightMode: Text.FixedHeight
        lineHeight: 22
        ParallelAnimation {
            id: vol
            NumberAnimation { id: vx; target: volant; property: "x"; duration: 450; easing.type: Easing.InOutCubic }
            NumberAnimation { id: vy; target: volant; property: "y"; duration: 450; easing.type: Easing.InOutCubic }
            onFinished: vue.vol = ""
        }
    }
}
