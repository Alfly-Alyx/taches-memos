import QtQuick

// Rond à cocher : petit à l'œil, zone à toucher large.
Item {
    id: rond
    property bool coche
    property int taille: 18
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
        border.width: 1.5
        border.color: rond.coche ? Theme.accent : Theme.pale
        Icone {
            anchors.centerIn: parent
            visible: rond.coche
            nom: "coche"
            taille: rond.taille - 6
            color: Theme.surAccent
        }
    }
    TapHandler { onTapped: rond.bascule() }
}
