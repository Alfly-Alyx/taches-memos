// Écrit par paquets/icones.py.
import QtQuick

Text {
    property string nom
    property int taille: 22
    readonly property var codes: ({
        menu: "\u{f8b6}",
        retour: "\u{f572}",
        plus: "\u{f537}",
        points: "\u{f8dc}",
        chercher: "\u{f013d}",
        fermer: "\u{f647}",
        synchro: "\u{f0207}",
        probleme: "\u{f0206}",
        coche: "\u{f636}",
        supprimer: "\u{f696}",
        importance: "\u{f768}",
        echeance: "\u{f5fe}",
        duree: "\u{f012b}",
        liste: "\u{f0216}",
        lien: "\u{f85a}",
        attente: "\u{f7fe}",
        planifie: "\u{f71b}",
        reglages: "\u{f36e}",
        tout: "\u{f126}",
        transformer: "\u{f01fa}",
        creerLie: "\u{f530}",
        modifier: "\u{f00d}",
        droite: "\u{f63b}",
        bas: "\u{f720}",
        tri: "\u{f01a8}",
        etapes: "\u{f637}",
        note: "\u{f0023}",
    })
    text: codes[nom] || ""
    font.family: Theme.icones
    font.pixelSize: taille
    color: Theme.discret
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    Accessible.ignored: true
}
