import QtQuick
import QtQuick.Controls.Basic

Button {
    id: b
    property string icone
    property bool plein
    property bool danger
    readonly property color encre: plein ? Theme.surAccent : danger ? Theme.danger : Theme.accent
    implicitHeight: 44
    leftPadding: 18
    rightPadding: 18
    opacity: enabled ? 1 : 0.45
    contentItem: Item {
        implicitWidth: r.width
        Row {
            id: r
            anchors.centerIn: parent
            spacing: 8
            Icone { visible: b.icone; nom: b.icone; taille: 20; color: b.encre; anchors.verticalCenter: parent.verticalCenter }
            Text { text: b.text; color: b.encre; font.pixelSize: Theme.normal; font.weight: Font.DemiBold; anchors.verticalCenter: parent.verticalCenter }
        }
    }
    background: Rectangle {
        radius: 10
        color: b.plein ? (b.down ? Qt.darker(Theme.accent, 1.12) : Theme.accent) : (b.down ? Theme.tuileAppui : "transparent")
        border.width: b.plein || b.flat ? 0 : 1
        border.color: Theme.trait
    }
}
