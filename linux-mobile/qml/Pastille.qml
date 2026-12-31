import QtQuick

// Réglage en pastille : rempli quand il a une valeur, « + Durée » sinon.
Rectangle {
    id: p
    property string icone
    property string texte
    property bool active
    property bool alerte
    /// Pastille à remplir : « + » devant le texte quand elle est vide.
    property bool aRemplir
    /// Petite pastille de choix (filtres).
    property bool petite
    signal appui()
    implicitWidth: ligne.width + (petite ? 22 : 26)
    implicitHeight: petite ? 30 : 38
    radius: height / 2
    color: zone.pressed ? Theme.tuileAppui : active ? (alerte ? Qt.alpha(Theme.danger, 0.08) : Theme.accentDoux) : "transparent"
    border.width: 1
    border.color: active ? Qt.alpha(alerte ? Theme.danger : Theme.accent, 0.35) : Theme.trait
    readonly property color encre: active ? (alerte ? Theme.danger : Theme.accent) : Theme.discret
    Accessible.role: Accessible.Button
    Accessible.name: texte
    Accessible.onPressAction: appui()

    Row {
        id: ligne
        anchors.centerIn: parent
        spacing: p.petite ? 4 : 6
        Icone { visible: p.icone; nom: p.icone; taille: p.petite ? 14 : 16; color: p.encre; anchors.verticalCenter: parent.verticalCenter }
        Text {
            text: (p.aRemplir && !p.active ? "+ " : "") + p.texte
            textFormat: Text.PlainText
            color: p.petite && !p.active ? Theme.texte : p.encre
            font.pixelSize: p.petite ? Theme.petit : Theme.moyen
            font.weight: p.active ? Font.DemiBold : Font.Medium
            elide: Text.ElideRight
            width: Math.min(implicitWidth, 220)
        }
    }
    MouseArea { id: zone; anchors.fill: parent; anchors.margins: -4; onClicked: p.appui() }
}
