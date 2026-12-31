import QtQuick

// Une tâche ou un mémo dans la liste, avec ses étapes.
Item {
    id: l
    property var e: ({})
    signal ouvrir()
    signal menu()
    height: carte.height + 6
    component Info: Row {
        property string icone
        property string texte
        property color encre: Theme.discret
        property bool gras
        spacing: 4
        Icone { nom: parent.icone; taille: 14; color: parent.encre; anchors.verticalCenter: parent.verticalCenter }
        Text { text: parent.texte; textFormat: Text.PlainText; color: parent.encre; font.pixelSize: Theme.petit; font.weight: parent.gras ? Font.DemiBold : Font.Normal }
    }
    Rectangle {
        id: carte
        x: 10
        width: parent.width - 20
        height: contenu.height + 2 * contenu.y
        radius: 12
        color: zone.pressed ? Theme.tuileAppui : Theme.tuile
        MouseArea {
            id: zone
            anchors.fill: parent
            onClicked: l.ouvrir()
            onPressAndHold: l.menu()
        }
        Rond {
            id: rond
            visible: !!l.e.tache
            coche: !!l.e.faite
            Accessible.name: l.e.titre || ""
            onBascule: magasin.basculerFaite(l.e.id)
        }
        Column {
            id: contenu
            y: 12
            x: l.e.tache ? 50 : 16
            width: parent.width - x - 14
            spacing: 4
            Text {
                width: parent.width
                text: l.e.titre || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: l.e.faite ? Theme.pale : Theme.texte
                font.pixelSize: Theme.normal + 1
                font.strikeout: !!l.e.faite
                font.weight: l.e.tache ? Font.Normal : Font.DemiBold
            }
            Text {
                visible: !l.e.tache && text
                width: parent.width
                text: l.e.extrait || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Theme.discret
                font.pixelSize: Theme.petit + 1
            }
            Flow {
                id: infos
                width: parent.width
                spacing: 12
                visible: children.length > 0 && height > 0
                Info {
                    visible: !!l.e.echeanceTexte
                    icone: "echeance"
                    texte: l.e.echeanceTexte || ""
                    encre: l.e.enRetard && !l.e.faite ? Theme.danger : Theme.discret
                    gras: !!l.e.enRetard && !l.e.faite
                }
                Info {
                    visible: !!l.e.importance
                    icone: "importance"
                    texte: [ "", L.t("Importance basse"), L.t("Importance normale"), L.t("Importance haute") ][l.e.importance || 0]
                    encre: l.e.importance === 3 && !l.e.faite ? Theme.danger : Theme.discret
                    gras: l.e.importance === 3 && !l.e.faite
                }
                Info { visible: !!l.e.duree; icone: "duree"; texte: l.e.duree ? magasin.texteDuree(l.e.duree) : "" }
                Info { visible: !!l.e.liste; icone: "liste"; texte: l.e.liste || "" }
                Info { visible: !!l.e.liens; icone: "lien"; texte: l.e.liens || "" }
                Info { visible: !!l.e.bloquee && !l.e.faite; icone: "attente"; texte: L.t("En attente") }
                Info { visible: !!l.e.tache && !!l.e.extrait; icone: "note"; texte: L.t("Note") }
            }
            Repeater {
                model: l.e.tache && !l.e.faite ? l.e.etapes : []
                // Toute la ligne coche l'étape.
                Item {
                    required property var modelData
                    width: contenu.width
                    height: 40
                    Rond { x: -16; height: 40; taille: 18; coche: !!modelData.f; onBascule: magasin.basculerEtape(l.e.id, modelData.id) }
                    Text {
                        x: 34
                        width: parent.width - x
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.t || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: modelData.f ? Theme.pale : Theme.discret
                        font.pixelSize: Theme.normal - 1
                        font.strikeout: !!modelData.f
                    }
                    MouseArea { x: 34; width: parent.width - x; height: parent.height; onClicked: magasin.basculerEtape(l.e.id, modelData.id); onPressAndHold: l.menu() }
                }
            }
        }
    }
}
