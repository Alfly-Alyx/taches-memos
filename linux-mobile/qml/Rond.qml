import QtQuick

// Rond à cocher : petit à l'œil, zone à toucher large.
Item {
    id: rond
    property bool coche
    property int taille: 22
    signal bascule()
    implicitWidth: 54
    implicitHeight: Theme.cible
    Accessible.role: Accessible.CheckBox
    Accessible.checked: coche
    Accessible.onPressAction: bascule()

    Rectangle {
        anchors.centerIn: parent
        width: rond.taille
        height: width
        radius: width / 2
        color: rond.coche ? Theme.accent : "transparent"
        border.width: rond.coche ? 0 : 1.6
        border.color: Theme.pale
        Icone {
            anchors.centerIn: parent
            visible: rond.coche
            nom: "coche"
            taille: rond.taille * 0.72
            color: Theme.surAccent
        }
    }
    TapHandler { onTapped: rond.bascule() }
}
