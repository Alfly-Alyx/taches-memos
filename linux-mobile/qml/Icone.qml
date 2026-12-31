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
        echeance: "\u{ef11}",
        duree: "\u{f012b}",
        liste: "\u{f0216}",
        lien: "\u{f85a}",
        attente: "\u{f7fe}",
        planifie: "\u{f02e}",
        reglages: "\u{f36e}",
        tout: "\u{ee6e}",
        transformer: "\u{f01fa}",
        creerLie: "\u{f530}",
        modifier: "\u{f00d}",
        droite: "\u{f63b}",
        bas: "\u{f720}",
        tri: "\u{f01fc}",
        etapes: "\u{f637}",
        note: "\u{f3e8}",
        drapeau: "\u{f003c}",
        sans: "\u{f00f1}",
        horsLigne: "\u{ef61}",
        enLigne: "\u{ef5f}",
        toutFait: "\u{f6d2}",
        aucunFiltre: "\u{f05fa}",
        ecrire: "\u{f030f}",
        delier: "\u{f859}",
        ouvrir: "\u{f0034}",
        options: "\u{f8d9}",
        refaire: "\u{f0261}",
        rond: "\u{f00d8}",
        fait: "\u{f635}",
        jour: "\u{f02f}",
        deplacer: "\u{e20a}",
        info: "\u{e33d}",
        cle: "\u{f0624}",
        deconnecter: "\u{f88b}",
        voir: "\u{f4a1}",
        masquer: "\u{f4a0}",
        derouler: "\u{f577}",
    })
    text: codes[nom] || ""
    font.family: Theme.icones
    font.pixelSize: taille
    color: Theme.discret
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    Accessible.ignored: true
}
