import QtQuick

// Choix d'une date, un mois à la fois, semaine commençant le lundi.
Column {
    id: c
    property string choisie
    property date mois: new Date()
    signal choix(string iso)
    readonly property var langue: Qt.locale(L.t("fr_FR"))
    function iso(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function ouvrir(date) {
        choisie = date || ""
        const d = date ? new Date(date + "T12:00:00") : new Date()
        mois = new Date(d.getFullYear(), d.getMonth(), 1, 12)
    }
    function decaler(n) { mois = new Date(mois.getFullYear(), mois.getMonth() + n, 1, 12) }
    width: parent ? parent.width : 0
    Item {
        width: parent.width
        height: 46
        BoutonIcone { x: 14; height: 46; nom: "retour"; onAppui: c.decaler(-1); Accessible.name: L.t("Mois précédent") }
        Text {
            anchors.centerIn: parent
            text: c.mois.toLocaleDateString(c.langue, "MMMM yyyy")
            color: Theme.texte
            font.pixelSize: Theme.normal + 1
            font.weight: Font.DemiBold
        }
        BoutonIcone { x: parent.width - 60; height: 46; nom: "retour"; rotationIcone: 180; onAppui: c.decaler(1); Accessible.name: L.t("Mois suivant") }
    }
    Grid {
        id: grille
        x: 14
        width: parent.width - 28
        columns: 7
        readonly property date debut: {
            const j = (c.mois.getDay() + 6) % 7
            return new Date(c.mois.getFullYear(), c.mois.getMonth(), 1 - j, 12)
        }
        Repeater {
            model: 7
            Text {
                required property int index
                width: grille.width / 7
                height: 26
                horizontalAlignment: Text.AlignHCenter
                text: c.langue.dayName((index + 1) % 7, Locale.NarrowFormat)
                color: Theme.pale
                font.pixelSize: Theme.petit
            }
        }
        Repeater {
            model: 42
            Item {
                id: jour
                required property int index
                readonly property date date: new Date(grille.debut.getFullYear(), grille.debut.getMonth(), grille.debut.getDate() + index, 12)
                readonly property bool actif: c.iso(date) === c.choisie
                readonly property bool aujourdhui: c.iso(date) === magasin.dateDans(0)
                width: grille.width / 7
                height: 42
                Rectangle {
                    anchors.centerIn: parent
                    width: 38
                    height: 38
                    radius: 19
                    color: jour.actif ? Theme.accent : appuiJour.pressed ? Theme.tuileAppui : "transparent"
                    border.width: jour.aujourdhui && !jour.actif ? 1 : 0
                    border.color: Theme.accent
                }
                Text {
                    anchors.centerIn: parent
                    text: jour.date.getDate()
                    color: jour.actif ? Theme.surAccent : jour.date.getMonth() === c.mois.getMonth() ? Theme.texte : Theme.pale
                    font.pixelSize: Theme.normal
                }
                MouseArea { id: appuiJour; anchors.fill: parent; onClicked: c.choix(c.iso(jour.date)) }
            }
        }
    }
}
