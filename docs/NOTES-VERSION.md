# Tâches et mémos — version de test

*English below.*

**Ceci est une version de test.** L'application fonctionne, mais elle est
encore en développement. Gardez une copie de ce qui est important.

## Prochaine version

- **Windows : les rappels d'échéance s'affichent aussi sur le PC**, appli
  fermée comprise. Un rappel manqué parce que le PC était éteint ou en
  veille arrive après son réveil. Un clic sur la notification ouvre la
  tâche.
- Un rappel réglé pour une tâche s'affiche sur tous les appareils où elle
  est synchronisée. Une appli fermée ne sait pas qu'une tâche vient d'être
  terminée sur un autre appareil : elle le saura à sa prochaine ouverture.
- Windows : une seule fenêtre de l'appli. La lancer de nouveau ramène la
  fenêtre déjà ouverte.
- Windows : clic droit sur un fichier › « Ouvrir avec » › « Tâches et
  mémos » l'ouvre dans l'écran Importer.
- Windows : le modèle d'IA (2,7 Go) ne se télécharge plus seul quand la
  connexion est marquée « limitée » dans Windows.

## Nouveautés de la 0.3.10

- **Rappels d'échéance** (fiche d'une tâche › « + Rappel ») : x jours ou
  x heures avant, une fois ou répétés jusqu'à l'échéance (tous les x jours,
  toutes les x heures), et à l'échéance. L'heure de l'échéance se règle
  (9 h par défaut). Les répétitions en heures se taisent de 22 h à 7 h.
  Notifications sur Android, appli fermée comprise ; sur Windows, les
  rappels se règlent mais ne sonnent pas.
- Un appareil resté en 0.3.9 affiche « Mettez à jour » dès qu'une tâche
  reçue a un rappel : mettre à jour tous les appareils.
- **Sauvegarder / Restaurer les réglages** (Paramètres › Données) : fichier
  chiffré avec un mot de passe, pour garder réglages et comptes en
  réinstallant l'application. Les tâches reviennent par la synchronisation.
- Rond à cocher plus grand ; une étape se coche en touchant toute sa ligne.
- Ajout d'une tâche : l'animation est plus rapide et plus fluide.
- Android : nouvelle clé de signature. La mise à jour se fait par-dessus,
  sans désinstaller et sans rien perdre.

## Nouveautés de la 0.3.9

- **Plusieurs supports** (Compte et synchronisation › « Ajouter un
  support ») : CalDAV (Nextcloud, agenda Thunderbird placé sur un serveur),
  Vikunja, Todoist, Microsoft To Do, ou un second stockage. Deux modes :
  « Combiné » (une seule liste, support choisi pour chaque tâche) et
  « Cloné » (toutes les tâches partout).
- Ces services peuvent lire les tâches qu'ils reçoivent. Le stockage
  principal reste chiffré. Les mémos ne partent pas vers ces services.
- Google Drive, OneDrive et Microsoft To Do : l'identifiant d'application se
  saisit dans l'appli ; ils ne sont plus grisés.
- Import des exports de Todoist, TickTick, Asana, Google Tasks, Trello,
  Tasks.org et Vikunja. Correction : la priorité 1 de Todoist est bien la
  plus haute (elle était lue comme absente).
- Rond à cocher : toute la marge gauche de la tâche, sur toute sa hauteur,
  permet de la cocher.
- Un appareil resté en 0.3.8 continue de se synchroniser, sans voir les
  services connectés.

## Nouveautés de la 0.3.8

- Synchro : la connexion SFTP fermée par le serveur est rouverte sans
  erreur affichée ; les modifications faites juste avant de fermer l'appli
  sur PC sont envoyées avant de quitter.
- Écran d'une tâche (ouvert d'un clic) revu : les réglages sont des
  pastilles en haut (Échéance, Importance, Durée, Liste), à toucher pour
  les changer ; une pastille vide s'affiche « + Durée ». « Importance
  haute » et une échéance dépassée en rouge. Puis Étapes, Note (champ
  encadré), Liens (mémos liés et « Attend une autre tâche », ex « Dépend
  de »), Suggestions. En bas : « Supprimer » et « Terminer la tâche ».
- Appui long (téléphone) ou clic droit › « Sélectionner » (PC) : la barre
  de sélection s'affiche maintenant PAR-DESSUS la liste, en bas ; les
  tâches ne sont plus décalées vers le bas. Le style ne change pas.
- Options de cette barre revues : « Échéance », « Importance », « Ajouter
  des étapes », « Lier un mémo », « Liste », « Supprimer » ; « Terminer »
  seulement quand plusieurs tâches sont choisies. « Tout sélectionner » et
  la croix de fermeture sont retirés (Ctrl+A reste sur PC).
- Les choix de la barre s'appliquent par le bouton « Valider ». Retour
  (téléphone) ou Échap (PC) ferme la barre sans rien changer.
- Le menu ⋮ passe dans la barre de sélection (un seul élément choisi). Il
  n'y a plus de « … » au bout des tâches. Ce menu, celui du clic droit et
  celui de la fiche séparent « Actions courantes » (Ouvrir, Supprimer) et
  « Transformer et IA » (transformer, créer un élément lié, lier,
  reformuler, proposer des étapes, scinder, fusionner).
- Les étapes d'une tâche sont visibles dans la liste, sous la tâche, et
  se cochent sans l'ouvrir ; les étapes faites sont barrées.
- « Importance haute » est écrite en rouge dans la liste.
- Vue « Planifié » : filtre Toutes, En retard, Aujourd'hui, Demain, Cette
  semaine, Plus tard.
- Nouvelle tâche : le texte écrit quitte le champ et glisse jusqu'à sa
  ligne dans la liste, qui défile si besoin ; la ligne reste ensuite
  teintée de vert un court instant. Coupé si les animations du système
  sont désactivées.
- IA, pour aider à ne pas repousser : échéances plus proches (une tâche
  d'un quart d'heure au plus est proposée dans les deux jours, une
  démarche dans les six jours, rien au-delà de trois semaines sans date
  écrite), réparties sur les jours les moins chargés. Pour une tâche plus
  longue, l'IA propose un premier pas, à ajouter comme étape.
- Une échéance choisie par l'IA et dépassée fait monter l'importance
  d'un niveau, puis d'un autre au bout d'une semaine. Ce que vous avez
  choisi vous-même n'est jamais modifié.
- L'IA propose des listes quand plusieurs tâches sans liste se
  ressemblent, ou de ranger une tâche dans une liste existante. Rien
  n'est créé sans votre accord ; un nom refusé n'est plus proposé. Aussi
  à la demande : « Proposer des listes (IA) » dans le volet.
- Nouveau réglage, décoché par défaut (Paramètres › IA intégrée) :
  autoriser l'IA à chercher sur internet (Wikipédia). Un avertissement
  dit ce qui est envoyé et consommé.
- L'IA analyse les tâches de toutes les listes, pas seulement de celle
  affichée ; un titre modifié pendant le calcul est relu.

## Nouveautés de la 0.3.7

- Barre de sélection (après un appui long, ou clic droit › « Sélectionner »
  sur PC) : nouveau bouton « Échéance » (Aujourd'hui, Demain, Lundi
  prochain, Choisir une date…, Aucune), à côté d'« Importance ». Il
  s'applique à toutes les tâches choisies d'un coup. Le clic droit sur
  une tâche (PC) ouvre toujours le menu avec l'échéance et l'importance.

## Nouveautés de la 0.3.6

- Sélection multiple sur PC : une fois la sélection commencée, un simple
  clic ajoute ou retire une tâche (avant, il annulait la sélection et
  ouvrait la tâche ; seul Ctrl+clic ajoutait). Pour commencer : clic droit
  › « Sélectionner », ou appui long, ou Ctrl+clic. La barre de sélection
  rappelle « Cliquez sur d'autres éléments pour les ajouter ». Échap
  annule la sélection.

## Nouveautés de la 0.3.5

- Sélection multiple : l'appui long sélectionne de nouveau, sur
  téléphone comme sur PC (souris). Ensuite, un simple appui (téléphone)
  ajoute ou retire un élément ; Ctrl+clic et Maj+clic marchent toujours
  sur PC. Le menu rapide (échéance, importance, durée, liste) s'ouvre par
  clic droit sur PC, ou par « Modifier » dans la barre de sélection quand
  un seul élément est choisi.
- Ajout d'une tâche : si elle se range hors de l'écran (en bas d'une
  longue liste), la liste défile pour la montrer, et sa teinte verte
  dure plus longtemps (1,6 s). Avant, l'animation se jouait hors de
  la vue.
- PC : la barre de filtre est vraiment plus haute (42 px). Dans la 0.3.4,
  le changement ne s'appliquait pas, à cause de la largeur maximale de la
  colonne des tâches.

## Nouveautés de la 0.3.4

- Compte et synchronisation : le dossier sur le serveur n'est plus
  modifiable. C'est toujours « taches-memos », créé automatiquement :
  tous vos appareils se retrouvent sans réglage. Un compte déjà connecté
  garde son dossier.
- Champ « Serveur » (SFTP, FTPS) : une explication et un exemple
  (ftp.clusterXXX.hosting.ovh.net chez OVH). Une adresse collée depuis le
  navigateur est nettoyée toute seule : « https:// », « / », « :port »
  et « nom@ » sont retirés, et l'adresse web net2ftp d'OVH est remplacée
  par le serveur ftp.clusterXXX.hosting.ovh.net du même cluster.
- Pseudo : il est rappelé que majuscules et accents ne comptent pas
  (« Alyx », « alyx » et « ALYX » ouvrent le même espace, ce qui était
  déjà le cas).
- PC : la barre de filtre (mot-clé et importance) est plus haute, à
  l'échelle du reste de la fenêtre.
- Synchronisation : si un autre appareil a une version plus récente de
  l'appli, un message demande de mettre à jour celui-ci, au lieu d'une
  erreur technique. Le reste continue d'être synchronisé.

## Nouveautés de la 0.3.3

- Vue « Planifié », comme dans Microsoft To Do (menu des listes) : les
  tâches qui ont une échéance, toutes listes confondues, regroupées en
  « En retard », « Aujourd'hui », « Demain », « Cette semaine » et
  « Plus tard ». Une tâche ajoutée dans cette vue est pour aujourd'hui.
- L'arrivée d'une tâche ou d'un mémo validé se voit mieux : la ligne
  glisse en place, puis sa teinte verte (ou bleue) s'efface, en moins
  d'une seconde. Si les animations sont désactivées dans Android, seule
  la teinte s'efface, sans mouvement.
- Téléphone : le message « Tâche supprimée / Annuler » s'affiche
  au-dessus du champ « Nouvelle tâche » au lieu de le cacher.

## Nouveautés de la 0.3.2

- Une nouvelle tâche ou un nouveau mémo validé glisse dans la liste avec
  une courte animation (moins d'un tiers de seconde, rien ne tourne
  ensuite ; aucune animation si elles sont désactivées dans Android).
- Téléphone : le bas du menu rapide (« Supprimer ») ne passe plus sous la
  barre de navigation d'Android.

## Nouveautés de la 0.3.1

- Menu rapide sur une tâche : appui long (téléphone) ou clic droit (PC).
  Échéance (aujourd'hui, demain, lundi prochain, une date au choix ou
  aucune), importance, durée et liste se changent sans ouvrir la fiche ;
  dessous, les actions habituelles (faite, ouvrir, transformer, lier,
  IA, supprimer). Aussi sur les mémos (liste et actions).
- Téléphone : la sélection multiple commence par appui long puis
  « Sélectionner » (avant : appui long seul).
- Téléphone : le clavier ne se ferme plus un instant quand on valide une
  nouvelle tâche, un nouveau mémo ou une étape.

## Nouveautés de la 0.3

Correctifs issus d'une relecture du code avec une autre IA (Mistral) :

- Synchronisation champ par champ : quand deux appareils modifient la
  même tâche, chacun garde ce qu'il a changé (par exemple le titre
  modifié hors ligne sur le téléphone et la durée remplie par l'IA du
  PC). Si le même champ est modifié des deux côtés, le plus récent
  l'emporte. Les étapes d'une tâche comptent pour un seul champ, et une
  suppression l'emporte sur une modification faite ailleurs. Une horloge
  en retard sur un appareil ne fait plus perdre de modification.
  **Synchronisez, puis mettez tous vos appareils en 0.3 avant de
  modifier vos tâches.**
- Une fiche ouverte ne remet plus l'ancien texte en se fermant après
  « Reformuler », « Fusionner » ou une modification reçue d'un autre
  appareil. Si le texte change ailleurs pendant que vous écrivez, votre
  texte est gardé et un message propose l'autre version.
- Un fichier de synchronisation abîmé ou momentanément illisible ne
  bloque plus toute la synchronisation : il est signalé dans Compte et
  réessayé, le reste passe.
- Une tâche ne reste plus « en attente » d'un élément transformé en mémo.
- Une modification faite pendant une synchronisation part tout de suite
  après, au lieu d'attendre la synchronisation suivante.
- Android : le modèle d'IA (2,7 Go) n'est plus téléchargé seul sur données
  mobiles, seulement en Wi-Fi ; bouton « Télécharger » dans Paramètres ›
  IA intégrée pour le lancer quand même.

Autre changement :

- Téléphones non compatibles : installation refusée sur les téléphones
  32 bits ; si la mémoire vive (moins de 6 Go) ou le processeur (sans
  ARMv8.2) ne suffisent pas, l'IA est indiquée indisponible avec la
  raison, sans téléchargement du modèle ; tâches et mémos fonctionnent.

## Nouveautés de la 0.2.13

- Import To Do (PDF) : les échéances en retard (« Hier ») sont reprises,
  les titres sont gardés tels quels et le pied de page « Imprimé avec
  Microsoft To Do » n'est plus pris pour une tâche.

## Nouveautés de la 0.2.12

- L'IA ne relie plus deux tâches parce qu'elles ont un mot en commun
  (une ampoule à changer ne dépend plus d'un sac à dos à trouver) : une
  dépendance porte sur le même objet, la même personne ou le même projet.
- Un objet à acheter qui dure (sac, outil, vêtement) n'est plus classé en
  course courante, et une tâche ménagère (changer les draps) non plus.
- L'explication n'invente plus qu'un objet à trouver est perdu, et ne
  parle plus des autres tâches ni des consignes de l'IA (sauf de la tâche
  dont elle dépend, nommée par son titre).
- Une tâche n'est plus prévue avant celle dont elle dépend (aller chez le
  vétérinaire, pas avant le jour prévu pour prendre le rendez-vous).
- Le plein d'essence est une course courante ; un simple appel, même à
  un proche, compte un quart d'heure et non la durée d'une visite.

## Nouveautés de la 0.2.11

- L'IA classe chaque tâche dans un genre (course courante, rendez-vous à
  prendre, démarche, entretien, loisir…) et l'appli ramène l'échéance
  dans la fourchette de ce genre quand le texte ne donne pas de date :
  plus de four à nettoyer pour le surlendemain ni de sac poubelle à
  acheter dans deux semaines.
- L'explication sous la tâche dit ce que la tâche demande, puis le délai
  retenu (« Entretien : d'ici une à trois semaines. ») : elle ne peut
  plus annoncer une autre date que celle proposée.
- Une échéance d'achat ou de démarche ne tombe plus un jour férié.
- Noël (« secret santa », cadeau de Noël) : préparation prévue quelques
  jours avant le 25.

## Nouveautés de la 0.2.10

- Import : listes To Do (copie ou PDF), Word, LibreOffice, CSV, calendrier,
  page web ; plusieurs fichiers ; doublons décochés ; partage Android vers
  l'appli.
- L'IA comprend mieux les tâches courtes écrites vite. Banc sur Pixel 8 :
  sur 22 tâches réalistes (dont les 9 d'un vrai téléphone), 92 % de
  propositions justes avant, 98 % maintenant ; sur 16 autres tâches
  courantes, ajoutées en cours de route pour contrôler, 98 %.
  - Les délais sont donnés à l'IA en dates précises (courses : 2 à 5
    jours ; démarche, visite : 1 à 2 semaines ; rangement, loisir : 3 à 6
    semaines) ; elle calculait mal « dans 3 à 6 semaines ».
  - « rdv dentiste » à côté de « prendre rdv dentiste » veut dire y aller :
    la tâche dépend de la prise du rendez-vous, prévue d'abord.
  - « pour samedi » : à faire au plus tard le vendredi. Un jour nommé
    dans la note (« présentation vendredi à 14 h ») est converti en date.
  - « trouver » un objet veut dire l'acheter ; les petits gestes du
    quotidien (vaisselle, arroser les plantes) sont prévus le jour même
    ou le lendemain ; deux achats dans le même magasin ne dépendent plus
    l'un de l'autre.
  - L'explication sous la tâche est plus courte et invente moins de
    détails absents du titre (douleur, panne, événement).
  - Même tâche, même proposition : l'IA prend toujours le mot le plus
    probable. Le tirage au hasard d'avant donnait des propositions
    différentes d'un téléphone à l'autre, et moins justes (81 % contre
    97 % sur le même banc).
- La recherche de mises à jour n'affiche plus d'erreur quand les versions
  ne sont pas publiques : l'appli indique « mises à jour non publiées » et
  ne réessaie qu'une fois par jour.

## Nouveautés de la 0.2.9

- L'IA reprend plus vite après une pause : les consignes déjà lues sont
  gardées dans un fichier, et ne sont plus relues en entier quand le
  modèle est rechargé (après quelques minutes sans calcul, ou quand
  l'appli a été fermée). Sur un Pixel 8 écran éteint, la première tâche
  analysée ensuite lit son invite en 6 à 8 s au lieu de 47 s, soit 24 à
  29 s au total au lieu de 72 s.
- Android : après avoir quitté l'appli par le bouton Accueil avec le
  clavier ouvert, la page ne reste plus réduite de moitié au retour.

## Nouveautés de la 0.2.8

- L'IA écrit ses réponses plus vite : le choix de chaque mot ne vérifie
  plus tout le vocabulaire du modèle, seulement le mot choisi (Pixel 8,
  écran éteint : environ 30 s par tâche, 5 à 5,5 mots-jetons par seconde ;
  le choix des mots prenait 9 à 16 s par tâche, il prend moins d'une
  demi-seconde). Qualité des propositions inchangée ou meilleure (banc :
  97 %).
- Android : le calcul peut passer d'un cœur rapide à un autre si l'un est
  occupé par une autre appli.
- Android : après une mise en veille avec le clavier ouvert, la page ne
  reste plus réduite de moitié au retour.

## Nouveautés de la 0.2.7

- L'IA analyse chaque tâche environ deux fois plus vite : les consignes,
  identiques d'une tâche à l'autre, sont gardées en mémoire au lieu d'être
  relues à chaque fois (Pixel 8 : 21 à 34 s par tâche au lieu d'environ
  70 s). Moins de calcul, donc moins de batterie.
- Android : le calcul est attaché aux cœurs rapides qu'Android laisse à
  l'appli ; un cœur lent ne freine plus les autres. Écran éteint, l'IA
  écrit jusqu'à 4 fois plus vite (Pixel 8 et Pixel 9).
- L'explication de l'IA, si elle est trop longue, s'arrête sur une phrase
  complète.
- Le message « Tâche supprimée / Annuler » se ferme après 10 s ; il pouvait
  rester affiché et cacher le champ « Nouvelle tâche ».
- Journal d'utilisation : la cause d'une recherche de mise à jour échouée
  est notée.

## Nouveautés de la 0.2.6

- Android : l'appli cherche les mises à jour quand elle est affichée, au
  plus une fois par heure (avant : au lancement puis toutes les 12 heures).
- La ligne « L'IA analyse les tâches » au-dessus de la liste est retirée.
- L'IA connaît les jours fériés : elle ne propose plus un achat ou une
  démarche le jour de Noël.
- Android : quand l'appli passe derrière une autre (navigation…), le
  modèle d'IA est libéré dès la fin du calcul, même en charge. Avant, il
  restait 15 min en mémoire et Android pouvait fermer l'appli.
- Journal d'utilisation local, pour améliorer l'appli : coût de chaque
  analyse par l'IA (durée, batterie, température), propositions de l'IA et
  corrections faites ensuite, actions, erreurs, démarrage, fluidité,
  synchronisations. Il reste sur l'appareil, survit à une charge complète
  ou un redémarrage, et repart à zéro à chaque version.

## Nouveautés de la 0.2.5

- Synchronisation par **FTPS** (FTP chiffré, explicite ou implicite) et par
  **WebDAV** sur tout serveur (NAS, hébergeur), en plus de SFTP et
  Nextcloud. Un certificat auto-signé peut être accepté après vérification
  de son empreinte.
- Une ligne au-dessus de la liste indique quand l'IA analyse les tâches
  (« 2 sur 5 », temps restant), ou pourquoi elle est en pause.
- Le bandeau « Mise à jour » est en bas, juste au-dessus du champ
  « Nouvelle tâche ».
- Android : l'IA utilise les instructions de calcul rapides des téléphones
  récents.
- Durées, échéances et importances proposées plus justes : la durée compte
  le trajet (sortie, visite, achat en magasin) ; « rdv dentiste » sans date
  veut dire prendre le rendez-vous ; sorties, loisirs et achats d'objets
  sans urgence passent en importance basse.

## Correctifs de la 0.2.4

- L'IA juge mieux l'urgence de chaque tâche : elle analyse d'abord ce qui
  se passe si la tâche attend, puis choisit l'échéance et l'importance. Une
  tâche sans urgence (rangement, tri, loisir) passe en importance basse et
  à plus tard ; un cadeau ou une fête est prévu avant la date de
  l'événement ; les dépendances utiles sont mieux trouvées.
- Android : quand des tâches attendent l'IA, le service « L'IA locale
  travaille… » démarre tout de suite. Avant, quitter l'appli avant le début
  du calcul le laissait sans protection : calcul ralenti écran éteint, et
  Android pouvait fermer l'appli.

## Correctifs de la 0.2.3

- Sur batterie, l'IA continue d'analyser les tâches appli quittée ou écran
  verrouillé (à partir de 20 %, hors mode économie).

## Correctifs de la 0.2.2

- Quitter l'appli pendant que l'IA analyse une tâche ne jette plus le
  calcul : il se termine, puis l'IA libère la mémoire.
- Les tâches déjà vues par une ancienne version sans être complétées sont
  analysées à nouveau (une fois) : échéance, importance et durée.

## Correctifs de la 0.2.1

- Paramètres › Mises à jour : bouton « Mettre à jour » quand une version
  attend.
- L'IA travaille aussi sur batterie (à partir de 20 %).
- L'IA propose elle-même l'échéance, même sans date dans le texte, et
  pose elle-même les dépendances.
- « Scinder en plusieurs tâches (IA) » : une tâche devient plusieurs tâches
  séparées (« Proposer des étapes » reste disponible).
- Les suggestions laissées par la 0.1.0 (« Suggestion disponible ») sont
  appliquées automatiquement.

## Nouveautés de la 0.2.0

- **Français et anglais** : l'application suit la langue du système.
- **Import Microsoft To Do par le compte Microsoft** (lecture seule) :
  listes, échéances, étapes et notes repris tels quels. La copie de la
  fenêtre To Do est aussi mieux reconnue (plus de « Ma journée » ou
  « Toutes » pris pour des tâches, plus de « K » devant les titres).
- **Analyse par l'IA des longues listes** : plus aucune tâche perdue (21 sur
  91 avant), avancement affiché et bouton « Arrêter ».
- **Priorisation par l'IA** : l'IA remplit elle-même l'importance, la durée
  et l'échéance (si le texte en donne une) des tâches, ce qui classe la
  liste. Les durées proposées varient selon la tâche.
- **L'IA ne bloque plus le PC** : calcul en priorité basse.
- **Place libérée** : les modèles d'IA inutiles laissés par une ancienne
  version sont supprimés.
- **Tâches en cartes** : on voit où chaque tâche commence et finit.
- **Sélection multiple** : Ctrl+A, Maj+clic, Ctrl+clic, puis terminer,
  changer l'importance, déplacer ou supprimer d'un coup.
- **Suppression annulable** pendant 8 secondes.
- **Windows : installation dans Program Files** pour tous les
  utilisateurs. Windows demande l'autorisation à l'installation et à chaque
  mise à jour. L'ancienne installation est retirée automatiquement, les
  données sont gardées.

## Fichiers

- `taches-memos-…-windows-installation.exe` : installateur Windows 10/11
  (64 bits). **Recommandé.**
- `taches-memos-windows.zip` : la même application, sans installation.
- `taches-memos-android.apk` : Android 7 ou plus récent (64 bits).
- `SHA256SUMS.txt` : empreintes des fichiers.

Windows peut afficher « Windows a protégé votre ordinateur » (fichier non
signé) : « Informations complémentaires » puis « Exécuter quand même ».

## Premier lancement

L'application télécharge le modèle d'IA (Qwen3.5 4B, environ 2,7 Go,
depuis Hugging Face, sans compte). Sur Android, il attend le Wi-Fi. Ensuite,
tout fonctionne hors ligne : les textes ne quittent jamais l'appareil.

## Encore en test

- Google Drive, OneDrive et Microsoft To Do : demandent un identifiant
  d'application, à saisir dans l'appli. Jamais essayés avec les vrais
  services.
- Todoist : jamais essayé avec le vrai service.

Signaler un problème : onglet « Issues » du dépôt.

---

# Tasks and memos — test version

**This is a test version.** The app works, but it is still in development.
Keep a copy of anything important.

## Next version

- **Windows: due date reminders now show on the PC too**, even with the app
  closed. A reminder missed because the PC was off or asleep comes after it
  wakes up. Clicking the notification opens the task.
- A task's reminder shows on every device the task is synced to. A closed
  app does not know that a task has just been completed on another device:
  it finds out the next time it is opened.
- Windows: a single app window. Starting the app again brings back the
  window already open.
- Windows: right-click a file › "Open with" › "Tasks and memos" opens it in
  the Import screen.
- Windows: the AI model (2.7 GB) no longer downloads by itself when Windows
  marks the connection as metered.

## New in 0.3.10

- **Due date reminders** (task page › "+ Reminder"): x days or x hours
  before, once or repeated until the due date (every x days, every
  x hours), and when due. The due time can be set (9:00 by default).
  Hourly repeats stay silent from 10 pm to 7 am. Notifications on Android,
  even with the app closed; on Windows, reminders can be set but do not
  ring.
- A device still on 0.3.9 shows "Update" as soon as a task it receives has
  a reminder: update every device.
- **Back up / Restore settings** (Settings › Data): a password-encrypted
  file that keeps settings and accounts when reinstalling the app. Tasks
  come back through sync.
- Larger check circle; a step can be checked by tapping anywhere on its
  line.
- Adding a task: the animation is faster and smoother.
- Android: new signing key. The update installs over the current version,
  with no uninstall and nothing lost.

## New in 0.3.9

- **Several services and storages** (Account and sync › "Add a service or
  storage"): CalDAV (Nextcloud, Thunderbird calendar on a server), Vikunja,
  Todoist, Microsoft To Do, or a second storage. Two modes: "Combined" (one
  list, you choose where each task goes) and "Cloned" (every task
  everywhere).
- These services can read the tasks they receive. The main storage stays
  encrypted. Memos are not sent to these services.
- Google Drive, OneDrive and Microsoft To Do: the application ID is entered
  in the app; they are no longer grayed out.
- Import of exports from Todoist, TickTick, Asana, Google Tasks, Trello,
  Tasks.org and Vikunja. Fix: Todoist priority 1 is now read as the highest
  (it was read as none).
- Check circle: the whole left margin of a task, over its full height, now
  checks it.
- A device still on 0.3.8 keeps syncing, but does not show the connected
  services.

## New in 0.3.8

- Sync: an SFTP connection closed by the server is reopened without an
  error; changes made just before closing the app on PC are sent before it
  quits.
- Task page (opened with a click) redesigned: settings are pills at the top
  (Due date, Importance, Duration, List), tap one to change it; an empty
  one shows "+ Duration". "High importance" and an overdue date in red.
  Then Steps, Note (boxed field), Links (linked memos and "Waits for
  another task", formerly "Depends on"), Suggestions. At the bottom:
  "Delete" and "Complete task".
- Long press (phone) or right click › "Select" (PC): the selection bar is
  now shown ON TOP of the list, at the bottom; tasks are no longer pushed
  down. Its look is unchanged.
- New options in this bar: "Due date", "Importance", "Add steps", "Link a
  memo", "List", "Delete"; "Complete" only when several tasks are
  selected. "Select all" and the close button are removed (Ctrl+A still
  works on PC).
- The choices made in the bar are applied with "Confirm". Back (phone) or
  Esc (PC) closes the bar without changing anything.
- The ⋮ menu moves into the selection bar (one item selected). There is no
  "…" at the end of tasks any more. This menu, the right-click menu and the
  one in the task page separate "Common actions" (Open, Delete) from
  "Transform and AI" (transform, create a linked item, link, rephrase,
  suggest steps, split, merge).
- A task's steps are shown in the list, under the task, and can be checked
  without opening it; finished steps are crossed out.
- "High importance" is written in red in the list.
- "Planned" view: filter All, Overdue, Today, Tomorrow, This week, Later.
- New task: the typed text leaves the field and glides to its row in the
  list, which scrolls if needed; the row then stays tinted green for a
  moment. Turned off when system animations are disabled.
- AI, to help you stop putting things off: closer due dates (a task of
  15 minutes or less is suggested within two days, paperwork within six
  days, nothing beyond three weeks unless a date is written), spread over
  the least busy days. For longer tasks, the AI suggests a first small
  action, which can be added as a step.
- When a due date chosen by the AI has passed, the importance goes up one
  level, then another after a week. What you chose yourself is never
  changed.
- The AI suggests lists when several tasks without a list are alike, or
  filing a task in an existing list. Nothing is created without your
  consent; a declined name is not suggested again. Also on request:
  "Suggest lists (AI)" in the side panel.
- New setting, off by default (Settings › Built-in AI): allow the AI to
  search the internet (Wikipedia). A warning says what is sent and used.
- The AI analyses the tasks of every list, not only the one shown; a title
  changed during the analysis is read again.

## New in 0.3.7

- Selection bar (after a long press, or right-click › "Select" on PC):
  new "Due date" button (Today, Tomorrow, Next Monday, Pick a date…,
  None), next to "Importance". It applies to all selected tasks at once.
  Right-clicking a task (PC) still opens the menu with due date and
  importance.

## New in 0.3.6

- Multiple selection on PC: once a selection has started, a simple click
  adds or removes a task (before, it cancelled the selection and opened
  the task; only Ctrl+click added). To start: right-click › "Select", or
  long press, or Ctrl+click. The selection bar says "Click other items to
  add them". Esc cancels the selection.

## New in 0.3.5

- Multiple selection: a long press selects again, on phone and on PC
  (mouse). Then a simple tap (phone) adds or removes an item; Ctrl+click
  and Shift+click still work on PC. The quick menu (due date, importance,
  duration, list) opens with a right-click on PC, or with "Edit" in the
  selection bar when a single item is selected.
- Adding a task: if it lands off screen (at the bottom of a long list),
  the list scrolls to show it, and its green tint lasts longer (1.6 s).
  Before, the animation played out of view.
- PC: the filter bar is really taller (42 px). In 0.3.4 the change did
  not apply, because of the maximum width of the task column.

## New in 0.3.4

- Account and sync: the folder on the server can no longer be changed.
  It is always "taches-memos", created automatically, so all your
  devices find each other without any setting. An account that is
  already connected keeps its folder.
- "Server" field (SFTP, FTPS): an explanation and an example
  (ftp.clusterXXX.hosting.ovh.net at OVH). An address pasted from the
  browser is cleaned automatically: "https://", "/", ":port" and "name@"
  are removed, and OVH's net2ftp web address is replaced by the
  ftp.clusterXXX.hosting.ovh.net server of the same cluster.
- Nickname: the form now says that capitals and accents don't matter
  ("Alyx", "alyx" and "ALYX" open the same space, as was already the
  case).
- PC: the filter bar (keyword and importance) is taller, in proportion
  with the rest of the window.
- Sync: if another device has a newer version of the app, a message asks
  you to update this one, instead of a technical error. Everything else
  keeps syncing.

## New in 0.3.3

- "Planned" view, as in Microsoft To Do (list menu): tasks with a due
  date, from all lists, grouped into "Overdue", "Today", "Tomorrow",
  "This week" and "Later". A task added in this view is due today.
- A confirmed task or note is easier to notice: its row slides into
  place, then its green (or blue) tint fades, in under a second. When
  animations are turned off in Android, only the tint fades, without
  motion.
- Phone: the "Task deleted / Cancel" message now shows above the "New
  task" field instead of covering it.

## New in 0.3.2

- A newly confirmed task or note slides into the list with a short
  animation (under a third of a second, nothing keeps running; no
  animation when animations are turned off in Android).
- Phone: the bottom of the quick menu ("Delete") no longer goes under the
  Android navigation bar.

## New in 0.3.1

- Quick menu on a task: long press (phone) or right click (PC). Due date
  (today, tomorrow, next Monday, a chosen date or none), importance,
  duration and list can be changed without opening the task; below, the
  usual actions (done, open, convert, link, AI, delete). Also on notes
  (list and actions).
- Phone: multiple selection now starts with a long press then "Select"
  (before: long press alone).
- Phone: the keyboard no longer closes for a moment when you confirm a
  new task, a new note or a step.

## New in 0.3

Fixes from a code review with another AI (Mistral):

- Field-by-field sync: when two devices change the same task, each keeps
  what it changed (for example the title edited offline on the phone and
  the duration filled in by the PC's AI). If the same field is changed on
  both, the most recent change wins. A task's steps count as a single
  field, and a deletion wins over a change made elsewhere. A device whose
  clock is behind no longer loses changes. **Sync, then move all your
  devices to 0.3 before editing your tasks.**
- An open item no longer restores its old text when closed after
  "Rephrase", "Merge" or a change received from another device. If the
  text changes elsewhere while you type, your text is kept and a message
  offers the other version.
- A damaged or temporarily unreadable sync file no longer blocks all
  syncing: it is reported in Account and retried; everything else goes
  through.
- A task no longer stays "waiting" on an item turned into a memo.
- A change made during a sync is sent right after it, instead of waiting
  for the next sync.
- Android: the AI model (2.7 GB) is no longer downloaded on its own over
  mobile data, only on Wi-Fi; use "Download" in Settings › Built-in AI to
  start it anyway.

Other change:

- Unsupported phones: installation is refused on 32-bit phones; if the
  RAM (under 6 GB) or the processor (without ARMv8.2) is not enough, the
  AI is shown as unavailable with the reason and the model is not
  downloaded; tasks and notes still work.

## New in 0.2.13

- To Do import (PDF): overdue due dates ("Yesterday") are kept, titles
  are kept as they are, and the "Printed with Microsoft To Do" footer is
  no longer read as a task.

## New in 0.2.12

- The AI no longer links two tasks because they share a word (a light
  bulb to change no longer depends on a backpack to find): a dependency
  is about the same item, person or project.
- A lasting item to buy (bag, tool, clothing) is no longer filed as
  everyday shopping, and neither is a household chore (changing the
  sheets).
- The explanation no longer makes up that an item to find is lost, and
  no longer talks about other tasks or the AI's instructions (except the
  task it depends on, named by its title).
- A task is no longer planned before the task it depends on (taking the
  cat to the vet, not before the day planned to book the appointment).
- Filling up the car is everyday shopping; a simple call, even to a
  relative, counts a quarter of an hour, not the length of a visit.

## New in 0.2.11

- The AI puts each task in a kind (everyday shopping, appointment to
  book, paperwork, upkeep, leisure…) and the app keeps the due date within
  the range of that kind when the text gives no date: no more oven to
  clean in two days or bin bags to buy in two weeks.
- The explanation under the task says what the task asks, then the delay
  used ("Upkeep: within one to three weeks."): it can no longer announce
  another date than the one proposed.
- A due date for a purchase or paperwork no longer falls on a public
  holiday.
- Christmas ("secret santa", Christmas present): preparation planned a
  few days before the 25th.

## New in 0.2.10

- Import: To Do lists (copy or PDF), Word, LibreOffice, CSV, calendar, web
  page; several files; duplicates unticked; Android sharing to the app.
- The AI understands short, quickly typed tasks better. Bench on a Pixel 8:
  on 22 realistic tasks (including the 9 from a real phone), 92 % of
  proposals were right before, 98 % now; on 16 other everyday tasks added
  along the way as a check, 98 %.
  - Delays are given to the AI as exact dates (groceries: 2 to 5 days;
    paperwork, visit: 1 to 2 weeks; tidying, leisure: 3 to 6 weeks); it
    computed "in 3 to 6 weeks" badly.
  - French titles: "rdv dentiste" next to "prendre rdv dentiste" means
    going there: the task depends on booking the appointment, which comes
    first; "pour samedi" (for Saturday) means by Friday at the latest. A
    day named in the note ("présentation vendredi à 14 h") becomes a date.
  - "Trouver" (find) an object means buying it; small daily chores
    (dishes, watering plants) are planned for the same or the next day;
    two purchases in the same shop no longer depend on each other.
  - The explanation under the task is shorter and invents fewer details
    that are not in the title (pain, breakdown, event).
  - Same task, same proposal: the AI always takes the most likely word.
    The random draw used before gave different proposals from one phone to
    another, and fewer right ones (81 % against 97 % on the same bench).
- The update check no longer shows an error when releases are not public:
  the app says "updates not published" and tries again only once a day.

## New in 0.2.9

- The AI resumes faster after a pause: instructions it has already read
  are kept in a file, and are no longer read again in full when the model
  is reloaded (after a few minutes without computing, or when the app was
  closed). On a Pixel 8 with the screen off, the first task analyzed
  afterwards reads its prompt in 6 to 8 s instead of 47 s, 24 to 29 s in
  total instead of 72 s.
- Android: after leaving the app with the Home button while the keyboard
  was open, the page no longer stays half-height when you come back.

## New in 0.2.8

- The AI writes its answers faster: choosing each word no longer checks the
  model's whole vocabulary, only the chosen word (Pixel 8, screen off: about
  30 s per task, 5 to 5.5 tokens per second; word choice took 9 to 16 s per
  task, it now takes under half a second). Suggestion quality unchanged or
  better (benchmark: 97%).
- Android: computing can move from one fast core to another when another
  app keeps one busy.
- Android: after going to sleep with the keyboard open, the page no longer
  stays half-height when you come back.

## New in 0.2.7

- The AI analyzes each task about twice as fast: its instructions, the same
  for every task, are kept in memory instead of being read again each time
  (Pixel 8: 21 to 34 s per task instead of about 70 s). Less computing, so
  less battery.
- Android: computing is pinned to the fast cores Android grants the app; a
  slow core no longer holds the others back. With the screen off, the AI
  writes up to 4 times faster (Pixel 8 and Pixel 9).
- The AI's explanation, when too long, ends on a complete sentence.
- The "Task deleted / Undo" message closes after 10 s; it could stay on
  screen and hide the "New task" field.
- Usage log: the cause of a failed update check is recorded.

## New in 0.2.6

- Android: the app checks for updates while it is on screen, at most once an
  hour (before: at launch, then every 12 hours).
- The "AI is analyzing tasks" line above the list is removed.
- The AI knows public holidays: it no longer suggests shopping or errands on
  Christmas Day.
- Android: when the app goes behind another one (navigation…), the AI model
  is freed as soon as the work ends, even while charging. Before, it stayed in
  memory for 15 min and Android could close the app.
- Local usage log, to improve the app: cost of each AI analysis (duration,
  battery, temperature), AI suggestions and later corrections, actions,
  errors, startup, smoothness, syncs. It stays on the device, survives full
  charges and restarts, and starts over with each version.

## New in 0.2.5

- Sync over **FTPS** (encrypted FTP, explicit or implicit) and **WebDAV** on
  any server (NAS, web host), besides SFTP and Nextcloud. A self-signed
  certificate can be accepted after checking its fingerprint.
- A line above the list shows when the AI is analyzing tasks ("2 of 5",
  time left), or why it is paused.
- The "Update" banner is at the bottom, just above the "New task" field.
- Android: the AI uses the fast computing instructions of recent phones.
- More accurate durations, due dates and importance: the duration includes
  travel (outing, visit, shopping); "dentist appt" with no date means booking
  the appointment; outings, hobbies and non-urgent purchases of objects get
  low importance.

## Fixes in 0.2.4

- The AI judges each task's urgency better: it first works out what happens
  if the task waits, then picks the due date and importance. A task with no
  urgency (tidying, sorting, hobbies) gets low importance and a later date;
  a gift or party is planned before the event; useful dependencies are
  found more often.
- Android: when tasks are waiting for the AI, the foreground service (its
  notification says the AI is working) starts right away. Before, leaving the app before the work began
  left it unprotected: slower with the screen off, and Android could close
  the app.

## Fixes in 0.2.3

- On battery, the AI keeps analyzing tasks after leaving the app or with the
  screen locked (from 20%, not in battery saver).

## Fixes in 0.2.2

- Leaving the app while the AI analyzes a task no longer throws the work
  away: it finishes, then the AI frees the memory.
- Tasks already seen by an older version but left incomplete are analyzed
  again (once): due date, importance and duration.

## Fixes in 0.2.1

- Settings › Updates: "Update" button when a new version is waiting.
- The AI also works on battery (from 20%).
- The AI picks the due date itself, even without a date in the text, and
  sets dependencies itself.
- "Split into several tasks (AI)": one task becomes several separate tasks
  ("Suggest steps" is still available).
- Suggestions left by 0.1.0 ("Suggestion available") are applied
  automatically.

## What's new in 0.2.0

- **French and English**: the app follows the system language.
- **Microsoft To Do import through the Microsoft account** (read only):
  lists, due dates, steps and notes imported as they are. A copy of the To
  Do window is also better recognized (no more "My Day" or "All" taken as
  tasks, no more "K" before titles).
- **AI analysis of long lists**: no task lost any more (21 of 91 before),
  progress shown and a "Stop" button.
- **AI prioritization**: the AI fills in the importance, duration and due
  date (when the text gives one) of tasks itself, which sorts the list.
  Suggested durations vary with the task.
- **The AI no longer slows the PC down**: it computes at low priority.
- **Space freed**: unused AI models left by an older version are deleted.
- **Tasks as cards**: you can see where each task starts and ends.
- **Multiple selection**: Ctrl+A, Shift+click, Ctrl+click, then complete,
  change importance, move or delete at once.
- **Undoable delete** for 8 seconds.
- **Windows: installed in Program Files** for all users. Windows asks for
  permission at install and at each update. The previous install is
  removed automatically; data is kept.

## Files

- `taches-memos-…-windows-installation.exe`: Windows 10/11 installer
  (64-bit). **Recommended.**
- `taches-memos-windows.zip`: the same app, without installation.
- `taches-memos-android.apk`: Android 7 or newer (64-bit).
- `SHA256SUMS.txt`: file checksums.

Windows may show "Windows protected your PC" (unsigned file): "More info",
then "Run anyway".

## First launch

The app downloads the AI model (Qwen3.5 4B, about 2.7 GB, from Hugging
Face, no account). On Android, it waits for Wi-Fi. After that, everything works offline: your
texts never leave the device.

## Still in testing

- Google Drive, OneDrive and Microsoft To Do: need an application ID, entered
  in the app. Never tried with the real services.
- Todoist: never tried with the real service.

Report a problem: the repository's "Issues" tab.
