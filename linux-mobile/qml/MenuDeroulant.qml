import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Templates as T

// Menu déroulant, sous l'élément qui l'ouvre. Chaque ligne est un objet :
// { texte, icone, coche, danger, action } ; { groupe } pour un titre, { trait }.
Popup {
    id: m
    property var lignes: []
    property rect ancre
    readonly property bool cochable: lignes.some(l => l.coche !== undefined)
    function ouvrir(element, contenu) {
        const p = element.mapToItem(T.Overlay.overlay, 0, 0)
        ancre = Qt.rect(p.x, p.y, element.width, element.height)
        lignes = contenu
        open()
    }
    parent: T.Overlay.overlay
    readonly property real large: {
        let l = 150
        for (let i = 0; i < repete.count; ++i)
            l = Math.max(l, repete.itemAt(i) ? repete.itemAt(i).besoin : 0)
        return Math.min(l, (parent ? parent.width : 360) - 32)
    }
    width: large
    height: Math.min(colonne.height + 16, (parent ? parent.height : 600) - 24)
    x: parent ? Math.max(8, Math.min(ancre.x, parent.width - width - 8)) : 0
    y: {
        if (!parent)
            return 0
        const dessous = ancre.y + ancre.height
        return dessous + height <= parent.height - 8 ? dessous : Math.max(8, ancre.y - height)
    }
    padding: 0
    modal: true
    dim: false
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Item {
        Rectangle { anchors { fill: parent; margins: -3; topMargin: 0; bottomMargin: -5 } radius: 13; color: "#0D000000" }
        Rectangle { anchors { fill: parent; margins: -1; bottomMargin: -3 } radius: 11; color: "#12000000" }
        Rectangle { anchors.fill: parent; radius: 10; color: Theme.carte; border.width: 1; border.color: Theme.trait }
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 110 } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 90 } }
    contentItem: Flickable {
        clip: true
        contentHeight: colonne.height + 16
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: colonne
            y: 8
            width: m.large
            Repeater {
                id: repete
                model: m.lignes
                Rectangle {
                    id: l
                    required property var modelData
                    readonly property real debut: m.cochable && !modelData.icone ? 46 : modelData.icone ? 42 : 14
                    readonly property real besoin: modelData.trait ? 0 : debut + t.implicitWidth + 18
                    width: colonne.width
                    height: modelData.trait ? 9 : modelData.groupe ? 28 : 40
                    color: z.pressed ? Theme.survol : "transparent"
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: modelData.texte || modelData.groupe || ""
                    Accessible.ignored: !!modelData.trait
                    Rectangle { visible: !!l.modelData.trait; y: 4; width: parent.width; height: 1; color: Theme.trait }
                    Icone { visible: !!l.modelData.icone; x: 12; anchors.verticalCenter: parent.verticalCenter; nom: l.modelData.icone || ""; taille: 18; color: l.modelData.danger ? Theme.danger : Theme.discret }
                    Icone { visible: !!l.modelData.coche; x: 13; anchors.verticalCenter: parent.verticalCenter; nom: "coche"; taille: 20 }
                    Text {
                        id: t
                        x: l.modelData.groupe ? 14 : l.debut
                        width: parent.width - x - 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: l.modelData.texte || l.modelData.groupe || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: l.modelData.danger ? Theme.danger : l.modelData.groupe ? Theme.discret : Theme.texte
                        font.pixelSize: l.modelData.groupe ? 11 : Theme.moyen
                        font.weight: l.modelData.groupe ? Font.DemiBold : Font.Normal
                    }
                    MouseArea {
                        id: z
                        anchors.fill: parent
                        enabled: !!l.modelData.action
                        onClicked: { const f = l.modelData.action; m.close(); f() }
                    }
                }
            }
        }
    }
}
