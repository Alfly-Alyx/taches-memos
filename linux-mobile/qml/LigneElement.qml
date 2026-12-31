import QtQuick

// Une tâche ou un mémo dans la liste, avec ses étapes.
Item {
    id: l
    property var e: ({})
    property bool choisi
    /// Titre caché pendant que le texte tapé vole jusqu'ici.
    property bool enVol
    property alias titre: titre
    signal ouvrir()
    signal appuiLong()
    height: carte.height + 6
    component Info: Row {
        property string icone
        property string texte
        property bool alerte
        spacing: 4
        rightPadding: 12
        Icone { nom: parent.icone; taille: 13; color: parent.alerte ? Theme.danger : Theme.discret; anchors.verticalCenter: parent.verticalCenter }
        Text {
            width: Math.min(implicitWidth, infos.width - 41)
            text: parent.texte
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: parent.alerte ? Theme.danger : Theme.discret
            font.pixelSize: Theme.petit
            font.letterSpacing: 0
            font.weight: parent.alerte ? Font.DemiBold : Font.Normal
        }
    }
    Rectangle {
        id: carte
        x: 8
        y: 3
        width: parent.width - 16
        height: contenu.height + 22
        radius: 10
        color: l.choisi ? Theme.accentDoux : zone.pressed ? Theme.tuileAppui : Theme.tuile
        border.width: l.choisi ? 1.5 : 0
        border.color: Theme.accent
        MouseArea {
            id: zone
            anchors.fill: parent
            onClicked: l.ouvrir()
            onPressAndHold: l.appuiLong()
        }
        // Toute la marge gauche coche la tâche.
        Rond {
            visible: !!l.e.tache
            x: -4
            height: 46
            coche: !!l.e.faite
            Accessible.name: l.e.titre || ""
            onBascule: magasin.basculerFaite(l.e.id)
        }
        Icone { visible: !l.e.tache; x: 13; y: 13; nom: "note"; taille: 18; color: Theme.pale }
        Column {
            id: contenu
            y: 11
            x: l.e.tache ? 54 : 51
            width: parent.width - x - 12
            Text {
                id: titre
                width: parent.width
                opacity: l.enVol ? 0 : 1
                text: l.e.titre || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeightMode: Text.FixedHeight
                lineHeight: 22
                color: l.e.faite ? Theme.pale : Theme.texte
                font.pixelSize: Theme.normal
                font.strikeout: !!l.e.faite
                font.weight: l.e.tache ? Font.Normal : Font.DemiBold
            }
            Text {
                visible: !l.e.tache
                topPadding: 3
                width: parent.width
                textFormat: Text.StyledText
                readonly property string extrait: (l.e.extrait || L.t("Pas de texte")).replace(/&/g, "&amp;").replace(/</g, "&lt;")
                text: "<font color='" + Theme.texte + "'>" + (l.e.dateCourte || "") + "</font>&nbsp;&nbsp; " + extrait
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Theme.discret
                font.pixelSize: Theme.moyen
            }
            Flow {
                id: infos
                width: parent.width + 12
                topPadding: 3
                spacing: 2
                visible: !!l.e.tache && children.length > 0 && height > 3
                Info { visible: !!l.e.echeanceTexte; icone: "echeance"; texte: l.e.echeanceTexte || ""; alerte: !!l.e.enRetard && !l.e.faite }
                Info {
                    readonly property var et: l.e.etapes || []
                    visible: et.length > 0
                    icone: "etapes"
                    texte: et.filter(x => x.f).length + "/" + et.length
                }
                Info {
                    visible: !!l.e.importance
                    icone: l.e.importance === 3 ? "importance" : "drapeau"
                    texte: [ "", L.t("Importance basse"), L.t("Importance normale"), L.t("Importance haute") ][l.e.importance || 0]
                    alerte: l.e.importance === 3
                }
                Info { visible: !!l.e.duree; icone: "duree"; texte: l.e.duree ? magasin.texteDuree(l.e.duree) : "" }
                Info { visible: !!l.e.attend; icone: "attente"; texte: l.e.attend || "" }
                Info { visible: !!l.e.liste; icone: "liste"; texte: l.e.liste || "" }
                Info { visible: !!l.e.liens; icone: "lien"; texte: l.e.liens || "" }
            }
            Item { width: 1; height: 6; visible: etapes.count > 0 }
            Repeater {
                id: etapes
                model: l.e.tache ? l.e.etapes : []
                // Toute la ligne coche l'étape.
                Item {
                    id: et
                    required property var modelData
                    width: contenu.width
                    height: 32
                    Rond { x: -15; height: 32; taille: 16; coche: !!et.modelData.f; onBascule: magasin.basculerEtape(l.e.id, et.modelData.id) }
                    Text {
                        x: 32
                        width: parent.width - x
                        anchors.verticalCenter: parent.verticalCenter
                        text: et.modelData.t || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: et.modelData.f ? Theme.pale : Theme.discret
                        font.pixelSize: Theme.petit
                        font.letterSpacing: 0
                        font.strikeout: !!et.modelData.f
                    }
                    MouseArea { x: 32; width: parent.width - x; height: parent.height; onClicked: magasin.basculerEtape(l.e.id, et.modelData.id); onPressAndHold: l.appuiLong() }
                }
            }
        }
    }
}
