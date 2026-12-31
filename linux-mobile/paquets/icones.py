"""Crée qml/icones.otf : les seules icônes utilisées par l'appli, tirées de
Material Icons (Google, licence Apache 2.0), et qml/Icone.qml qui les nomme.
Usage : python3 paquets/icones.py <dossier du SDK Flutter> (fonttools requis).
"""
import re
import subprocess
import sys
from pathlib import Path

NOMS = {
    "menu": "menu_rounded", "retour": "arrow_back_rounded", "plus": "add_rounded",
    "points": "more_vert_rounded", "chercher": "search_rounded", "fermer": "close_rounded",
    "synchro": "sync_rounded", "probleme": "sync_problem_rounded", "coche": "check_rounded",
    "supprimer": "delete_outline_rounded", "importance": "flag_rounded",
    "echeance": "calendar_today_rounded", "duree": "schedule_rounded", "liste": "tag_rounded",
    "lien": "link_rounded", "attente": "hourglass_empty_rounded", "planifie": "event_note_rounded",
    "reglages": "settings_outlined", "tout": "inbox_outlined", "transformer": "swap_horiz_rounded",
    "creerLie": "add_link_rounded", "modifier": "edit_outlined", "droite": "chevron_right_rounded",
    "bas": "expand_more_rounded", "tri": "sort_rounded", "etapes": "checklist_rounded",
    "note": "notes_rounded",
}
sdk, ici = Path(sys.argv[1]), Path(__file__).resolve().parent.parent
source = (sdk / "packages/flutter/lib/src/material/icons.dart").read_text()
codes = {k: re.search(rf"IconData {v} = IconData\(\s*0x([0-9a-f]+)", source)[1] for k, v in NOMS.items()}
subprocess.run(["pyftsubset", str(sdk / "bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf"),
                "--unicodes=" + ",".join(codes.values()), "--no-hinting", "--desubroutinize",
                "--name-IDs=*", f"--output-file={ici / 'qml/icones.otf'}"], check=True)
lignes = "\n".join(f'        {k}: "\\u{{{c}}}",' for k, c in codes.items())
(ici / "qml/Icone.qml").write_text(f"""// Écrit par paquets/icones.py.
import QtQuick

Text {{
    property string nom
    property int taille: 22
    readonly property var codes: ({{
{lignes}
    }})
    text: codes[nom] || ""
    font.family: Theme.icones
    font.pixelSize: taille
    color: Theme.discret
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    Accessible.ignored: true
}}
""")
