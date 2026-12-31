import QtQuick
import QtQuick.Controls.Basic

// Page qui défile et garde le champ en cours de saisie visible, au-dessus du
// clavier à l'écran.
Flickable {
    id: d
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollIndicator.vertical: ScrollIndicator {}
    readonly property Item champ: Window.activeFocusItem
    readonly property rect curseur: champ && champ.cursorRectangle !== undefined ? champ.cursorRectangle : Qt.rect(0, 0, 0, 0)
    onChampChanged: Qt.callLater(montrer)
    onCurseurChanged: Qt.callLater(montrer)
    onHeightChanged: Qt.callLater(montrer)
    // Hauteur que le clavier peut cacher quand il recouvre l'appli.
    readonly property real cache: clavier.recouvre ? clavier.hauteur || Window.height * 0.55 : 0
    bottomMargin: cache
    onCacheChanged: Qt.callLater(() => { returnToBounds(); montrer() })
    function montrer() {
        let p = champ
        while (p && p !== contentItem)
            p = p.parent
        if (!p || !champ.activeFocus || champ.cursorRectangle === undefined)
            return
        const y = champ.mapToItem(contentItem, 0, curseur.y).y
        const marge = 26
        if (y - marge < contentY)
            contentY = Math.max(0, y - marge)
        else if (y + curseur.height + marge > contentY + height - cache)
            contentY = Math.min(Math.max(0, contentHeight + cache - height), y + curseur.height + marge - height + cache)
    }
}
