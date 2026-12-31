import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Templates as T

// Volet des listes, ouvert par le bouton ou en glissant depuis la gauche.
Drawer {
    id: v
    signal parametres()
    signal nommer(string id, string nom)
    signal supprimer(string id, string nom)
    width: Math.min(parent ? parent.width * 0.85 : 304, 304)
    height: parent ? parent.height : 0
    dragMargin: 40
    padding: 0
    focus: true
    background: Rectangle { color: Theme.volet }
    T.Overlay.modal: Rectangle { color: "#66000000" }
    component Entree: Item {
        id: e
        property string icone
        property string texte
        property int nombre
        property bool active
        property bool pale
        property var liste
        signal appui()
        width: parent ? parent.width : 0
        height: 38
        Accessible.role: Accessible.Button
        Accessible.name: texte
        Accessible.onPressAction: appui()
        Rectangle {
            x: 10
            y: 1
            width: parent.width - 20
            height: 36
            radius: 7
            color: e.active ? Theme.choisi : z.pressed ? Theme.survol : "transparent"
            Icone { visible: !e.liste; x: 10; width: 20; anchors.verticalCenter: parent.verticalCenter; nom: e.icone; taille: 18; color: e.active ? Theme.accent : Theme.discret }
            Anneau { visible: !!e.liste; x: 12; anchors.verticalCenter: parent.verticalCenter; valeur: e.liste ? e.liste.avancement : 0 }
            Text {
                x: 40
                width: parent.width - x - 44
                anchors.verticalCenter: parent.verticalCenter
                text: e.texte
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: e.pale ? Theme.discret : Theme.texte
                font.pixelSize: Theme.moyen
                font.weight: e.active ? Font.DemiBold : Font.Medium
            }
            Text { visible: e.nombre > 0 && !options.visible; anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter } text: e.nombre; color: Theme.pale; font.pixelSize: Theme.petit }
            MouseArea { id: z; anchors.fill: parent; onClicked: e.appui(); onPressAndHold: if (e.liste) v.options(e, e.liste) }
            BoutonIcone { id: options; visible: !!e.liste && e.active; anchors.right: parent.right; width: 40; height: 36; nom: "options"; taille: 18; Accessible.name: L.t("Options de la liste"); onAppui: v.options(options, e.liste) }
        }
    }
    function options(element, liste) {
        menuListe.ouvrir(element, [
            { icone: "modifier", texte: L.t("Renommer"), action: () => v.nommer(liste.id, liste.nom) },
            { icone: "supprimer", texte: L.t("Supprimer"), danger: true, action: () => v.supprimer(liste.id, liste.nom) }])
    }
    contentItem: Item {
        Row {
            id: tete
            x: 18
            y: 18
            spacing: 10
            // Même motif que l'icône de l'appli.
            Canvas {
                width: 22
                height: 22
                onPaint: {
                    const c = getContext("2d"), s = width
                    c.reset()
                    const g = c.createLinearGradient(0, 0, s, s)
                    g.addColorStop(0, "#34C08A")
                    g.addColorStop(1, "#168060")
                    c.fillStyle = g
                    c.beginPath(); c.roundedRect(0, 0, s, s, s * 0.24, s * 0.24); c.fill()
                    c.lineCap = "round"
                    c.lineJoin = "round"
                    c.strokeStyle = "#F5F5F2"
                    c.lineWidth = s * 0.085
                    c.beginPath(); c.moveTo(s * 0.22, s * 0.45); c.lineTo(s * 0.36, s * 0.59); c.lineTo(s * 0.58, s * 0.31); c.stroke()
                    c.strokeStyle = "rgba(255,255,255,0.7)"
                    c.lineWidth = s * 0.075
                    c.beginPath(); c.moveTo(s * 0.67, s * 0.4); c.lineTo(s * 0.79, s * 0.4); c.stroke()
                    c.beginPath(); c.moveTo(s * 0.22, s * 0.72); c.lineTo(s * 0.79, s * 0.72); c.stroke()
                }
            }
            Text { anchors.verticalCenter: parent.verticalCenter; text: L.t("Tâches et mémos"); color: Theme.texte; font.pixelSize: Theme.moyen; font.weight: Font.DemiBold }
        }
        Flickable {
            anchors { top: tete.bottom; topMargin: 12; bottom: pied.top; left: parent.left; right: parent.right }
            contentHeight: col.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                width: parent.width
                Text { x: 22; topPadding: 20; bottomPadding: 6; text: L.t("LISTES"); color: Theme.pale; font.pixelSize: 11; font.weight: Font.DemiBold; font.letterSpacing: 0.2 }
                Entree { icone: "tout"; texte: L.t("Toutes les listes"); nombre: magasin.nbTout; active: !magasin.planifie && !magasin.listeId; onAppui: { magasin.listeId = ""; v.close() } }
                Entree { icone: "planifie"; texte: L.t("Planifié"); nombre: magasin.nbPlanifie; active: magasin.planifie; onAppui: { magasin.choisirPlanifie(); v.close() } }
                Repeater {
                    model: magasin.listes
                    Entree {
                        required property var modelData
                        liste: modelData
                        texte: modelData.nom
                        nombre: modelData.nombre
                        active: magasin.listeId === modelData.id
                        onAppui: { magasin.listeId = modelData.id; v.close() }
                    }
                }
                Entree { icone: "plus"; pale: true; texte: L.t("Nouvelle liste"); onAppui: v.nommer("", "") }
            }
        }
        Entree { id: pied; anchors { bottom: parent.bottom; bottomMargin: 10 } icone: "reglages"; texte: L.t("Paramètres"); onAppui: { v.close(); v.parametres() } }
    }
    MenuDeroulant { id: menuListe }
}
