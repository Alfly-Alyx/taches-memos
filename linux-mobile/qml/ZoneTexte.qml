import QtQuick
import QtQuick.Controls.Basic

// Texte sur plusieurs lignes, encadré.
TextArea {
    id: z
    property color fond: Theme.carte
    padding: 12
    wrapMode: TextEdit.Wrap
    textFormat: TextEdit.PlainText
    color: Theme.texte
    font.pixelSize: Theme.normal
    placeholderTextColor: Theme.pale
    selectionColor: Theme.accent
    selectedTextColor: Theme.surAccent
    background: Rectangle { radius: 10; color: z.fond; border.width: 1; border.color: z.activeFocus ? Theme.accent : Theme.trait }
}
