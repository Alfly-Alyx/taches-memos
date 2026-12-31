pragma Singleton
import QtQuick

// Couleurs de l'appli Android et Windows (lib/ui/theme.dart).
QtObject {
    property FontLoader police: FontLoader { source: "icones.otf" }
    readonly property string icones: police.name

    property SystemPalette systeme: SystemPalette {}
    readonly property bool sombre: apparence.connu ? apparence.sombre : systeme.window.hslLightness < 0.5

    readonly property color fond: sombre ? "#19191B" : "#FFFFFF"
    readonly property color volet: sombre ? "#131315" : "#F7F7F5"
    readonly property color carte: sombre ? "#202023" : "#FFFFFF"
    readonly property color texte: sombre ? "#EDEDEF" : "#1D1D1F"
    readonly property color discret: sombre ? "#9A9AA2" : "#6E6E73"
    readonly property color pale: sombre ? "#66666E" : "#A1A1A6"
    readonly property color trait: sombre ? "#2A2A2E" : "#EAEAE7"
    readonly property color tuile: sombre ? "#222225" : "#F5F5F2"
    readonly property color tuileAppui: sombre ? "#2A2A2E" : "#EDEDE9"
    readonly property color accent: sombre ? "#4CC38A" : "#1A9467"
    readonly property color accentDoux: sombre ? "#16302A" : "#E8F6EF"
    readonly property color surAccent: sombre ? "#111114" : "#FFFFFF"
    readonly property color danger: sombre ? "#F0776D" : "#D1453B"

    readonly property color survol: sombre ? "#232326" : "#F2F2EF"
    readonly property color choisi: sombre ? "#2A2A2F" : "#EBEBE7"

    readonly property int petit: 12
    readonly property int moyen: 14
    readonly property int normal: 16
    readonly property int grand: 17
    // Zone touchable minimale.
    readonly property int cible: 48
}
