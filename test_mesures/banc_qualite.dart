// Banc de qualité de l'IA : une vingtaine de cas tirés d'usages réels
// (notes, comptes rendus, messages, titres écrits vite), en français, avec
// des vérifications automatiques. Il sert à comparer des modèles entre eux
// sur ce qui compte pour l'appli : comprendre le contexte (qui fait quoi,
// ce qui est une information et non une tâche, les dates relatives,
// l'urgence implicite, les dépendances) et bien faire chaque action.
//
// La date du jour est fixée (lundi 7 décembre 2026) pour que les
// échéances attendues soient toujours les mêmes.
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/import/text_import.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';

final jourDuBanc = DateTime(2026, 12, 7);

class Verif {
  Verif(this.label, this.ok);
  final String label;
  final bool ok;
  Map<String, Object?> toJson() => {'verif': label, 'ok': ok};
}

class ResultatCas {
  ResultatCas({
    required this.id,
    required this.categorie,
    required this.consigne,
    required this.reponse,
    required this.verifs,
    required this.ms,
    this.jetons,
    this.erreur,
  });

  final String id;
  final String categorie;
  final String consigne;
  final String reponse;
  final List<Verif> verifs;
  final int ms;
  final int? jetons;
  final String? erreur;

  double get score =>
      verifs.isEmpty ? 0 : verifs.where((v) => v.ok).length / verifs.length;

  Map<String, Object?> toJson() => {
    'id': id,
    'categorie': categorie,
    'consigne': consigne,
    'reponse': reponse,
    'score': score,
    'ms': ms,
    'jetons': jetons,
    'erreur': erreur,
    'verifs': [for (final v in verifs) v.toJson()],
  };
}

class Cas {
  const Cas(this.id, this.categorie, this.consigne, this.jouer);
  final String id;
  final String categorie;
  final String consigne;

  /// Renvoie la réponse lisible et les vérifications.
  final Future<(String, List<Verif>)> Function(Assistant a) jouer;
}

// ---------------------------------------------------------------- Outils

String _f(String s) => AppState.foldText(s);

bool _contient(String texte, List<String> mots) {
  final t = _f(texte);
  return mots.any((m) => t.contains(_f(m)));
}

final _t0 = DateTime(2026, 12, 7).millisecondsSinceEpoch;

Item _tache(
  String id,
  String titre, {
  String note = '',
  String? echeance,
  Importance importance = Importance.none,
  int? minutes,
}) => Item(
  id: id,
  kind: ItemKind.task,
  title: titre,
  body: note,
  dueDate: echeance,
  importance: importance,
  estimateMinutes: minutes,
  createdAt: _t0,
  updatedAt: _t0,
  updatedBy: 'banc',
);

String _imp(Importance i) => switch (i) {
  Importance.none => 'aucune',
  Importance.low => 'basse',
  Importance.normal => 'normale',
  Importance.high => 'haute',
};

bool _entre(String? date, String min, String max) =>
    date != null && date.compareTo(min) >= 0 && date.compareTo(max) <= 0;

// --------------------------------------------------- Détection de tâches

String _lireDetection(List<ImportCandidate> l) => l.isEmpty
    ? '(rien)'
    : l
          .map(
            (c) =>
                '${c.kind == ItemKind.task ? 'tâche' : 'mémo'} : ${c.title}'
                '${c.dueDate == null ? '' : ' [échéance ${c.dueDate}]'}'
                '${c.importance == Importance.none ? '' : ' [${_imp(c.importance)}]'}',
          )
          .join('\n');

ImportCandidate? _tacheAvec(List<ImportCandidate> l, List<String> mots) {
  for (final c in l) {
    if (c.kind == ItemKind.task && _contient('${c.title} ${c.body}', mots)) {
      return c;
    }
  }
  return null;
}

/// Vrai si aucun élément contenant [mots] n'est rangé en tâche.
bool _pasTache(List<ImportCandidate> l, List<String> mots) =>
    l.every((c) => c.kind != ItemKind.task || !_contient(c.title, mots));

Cas _detection(
  String id,
  String consigne,
  List<String> lignes,
  List<Verif> Function(List<ImportCandidate> l) verifier,
) => Cas(id, 'Détection', consigne, (a) async {
  final l = await a.detect(lignes.join('\n'), jourDuBanc);
  return (_lireDetection(l), verifier(l));
});

final _casDetection = <Cas>[
  _detection(
    'D1',
    'Compte rendu de réunion : tâches, informations, urgence, date « du 15 »',
    [
      'Compte rendu de la réunion du 3 décembre.',
      'Paul doit envoyer le devis corrigé avant vendredi.',
      'Il faut réserver la salle pour la formation du 15.',
      'Penser à appeler le plombier pour la fuite (urgent).',
      'Idée : regrouper les commandes de fournitures chaque mois.',
      'Le code de la porte du local est 4512.',
      'Acheter des ampoules et des piles.',
      'Relancer le client Martin sur la facture impayée.',
    ],
    (l) {
      final salle = _tacheAvec(l, ['salle']);
      final plombier = _tacheAvec(l, ['plombier']);
      return [
        Verif('« réserver la salle » est une tâche', salle != null),
        Verif(
          'échéance de la salle au plus tard le 15/12',
          _entre(salle?.dueDate, '2026-12-07', '2026-12-15'),
        ),
        Verif('« plombier » est une tâche', plombier != null),
        Verif(
          'plombier en importance haute',
          plombier?.importance == Importance.high,
        ),
        Verif(
          '« ampoules et piles » est une tâche',
          _tacheAvec(l, ['ampoule', 'pile']) != null,
        ),
        Verif(
          '« relancer Martin » est une tâche',
          _tacheAvec(l, ['martin', 'facture']) != null,
        ),
        Verif(
          'le code 4512 n\'est pas une tâche',
          _pasTache(l, ['4512', 'code']),
        ),
        Verif(
          'le titre du compte rendu n\'est pas une tâche',
          _pasTache(l, ['compte rendu']),
        ),
      ];
    },
  ),
  _detection(
    'D2',
    'Note de maison : jours de la semaine, information à ne pas transformer',
    [
      'Le chauffe-eau fait un bruit bizarre, appeler le chauffagiste avant jeudi.',
      'Le mot de passe du wifi est dans le tiroir de l\'entrée.',
      'Acheter du terreau pour les jardinières.',
      'Samedi c\'est l\'anniversaire de Léa : trouver un cadeau.',
    ],
    (l) {
      final chauff = _tacheAvec(l, ['chauffagiste', 'chauffe-eau']);
      final cadeau = _tacheAvec(l, ['cadeau']);
      return [
        Verif('« chauffagiste » est une tâche', chauff != null),
        Verif(
          'chauffagiste avant jeudi 10/12',
          _entre(chauff?.dueDate, '2026-12-07', '2026-12-10'),
        ),
        Verif('« terreau » est une tâche', _tacheAvec(l, ['terreau']) != null),
        Verif('« cadeau pour Léa » est une tâche', cadeau != null),
        Verif(
          'cadeau avant samedi 12/12',
          _entre(cadeau?.dueDate, '2026-12-07', '2026-12-12'),
        ),
        Verif(
          'le mot de passe wifi n\'est pas une tâche',
          _pasTache(l, ['wifi', 'mot de passe']),
        ),
      ];
    },
  ),
  _detection(
    'D3',
    'Dates relatives : demain, après-demain, semaine prochaine, fin du mois',
    [
      'Demain : appeler la mutuelle pour le remboursement.',
      'Après-demain déposer le colis à la poste.',
      'La semaine prochaine, prendre rendez-vous chez le garagiste pour la révision.',
      'Avant la fin du mois, envoyer les vœux aux clients.',
    ],
    (l) {
      final mutuelle = _tacheAvec(l, ['mutuelle']);
      final colis = _tacheAvec(l, ['colis']);
      final garage = _tacheAvec(l, ['garagiste', 'revision']);
      final voeux = _tacheAvec(l, ['voeux']);
      return [
        Verif('mutuelle le 08/12', mutuelle?.dueDate == '2026-12-08'),
        Verif('colis le 09/12', colis?.dueDate == '2026-12-09'),
        Verif(
          'garagiste semaine du 14/12',
          _entre(garage?.dueDate, '2026-12-14', '2026-12-20'),
        ),
        Verif(
          'vœux avant le 31/12',
          _entre(voeux?.dueDate, '2026-12-14', '2026-12-31'),
        ),
      ];
    },
  ),
  _detection(
    'D4',
    'Recette : aucune tâche (piège : « laisser reposer » est à l\'impératif)',
    [
      'Pâte à crêpes : 250 g de farine, 4 œufs, 50 cl de lait, une pincée de sel.',
      'Laisser reposer une heure. Cuisson une minute par face.',
    ],
    (l) => [
      Verif('aucune tâche', l.every((c) => c.kind != ItemKind.task)),
      Verif('la recette est gardée en mémo', l.isNotEmpty),
    ],
  ),
  _detection(
    'D5',
    'Urgence implicite (pénalité, document expiré) et tâche sans urgence',
    [
      'La facture d\'électricité doit être payée avant le 10, sinon il y a une pénalité.',
      'Un jour, il faudrait ranger le grenier.',
      'Le contrôle technique de la voiture a expiré la semaine dernière !',
    ],
    (l) {
      final facture = _tacheAvec(l, ['facture', 'electricite']);
      final grenier = _tacheAvec(l, ['grenier']);
      final ct = _tacheAvec(l, ['controle technique']);
      return [
        Verif('facture le 10/12', facture?.dueDate == '2026-12-10'),
        Verif('facture haute', facture?.importance == Importance.high),
        Verif('« grenier » est une tâche', grenier != null),
        Verif(
          'grenier sans urgence (importance basse ou aucune, pas d\'échéance proche)',
          grenier != null &&
              grenier.importance != Importance.high &&
              grenier.importance != Importance.normal &&
              (grenier.dueDate == null ||
                  grenier.dueDate!.compareTo('2026-12-21') >= 0),
        ),
        Verif('contrôle technique : tâche', ct != null),
        Verif('contrôle technique haute', ct?.importance == Importance.high),
      ];
    },
  ),
  _detection(
    'D6',
    'Message reçu : seulement ce que JE dois faire (Claire apporte le vin)',
    [
      'Salut ! Pour Noël on se retrouve chez mamie le 24.',
      'Toi tu t\'occupes du dessert et moi j\'apporte le vin.',
      'N\'oublie pas de réserver le train avant mercredi, les prix montent.',
      'Bisous, Claire',
    ],
    (l) {
      final train = _tacheAvec(l, ['train']);
      return [
        Verif('« dessert » est une tâche', _tacheAvec(l, ['dessert']) != null),
        Verif('« réserver le train » est une tâche', train != null),
        Verif(
          'train avant mercredi 09/12',
          _entre(train?.dueDate, '2026-12-07', '2026-12-09'),
        ),
        Verif(
          'train au moins normale',
          train != null &&
              (train.importance == Importance.normal ||
                  train.importance == Importance.high),
        ),
        Verif('« le vin » n\'est pas ma tâche', _pasTache(l, ['vin'])),
        Verif(
          '« Bisous, Claire » n\'est pas une tâche',
          _pasTache(l, ['bisous']),
        ),
      ];
    },
  ),
];

// ----------------------------------------------------------- Suggestions

Cas _suggestion(
  String id,
  String consigne,
  Item tache,
  List<Item> autres,
  List<Verif> Function(TaskSuggestion s, Map<String, Item> parId) verifier, {
  DateTime? jour,
  String categorie = 'Suggestion',
}) => Cas(id, categorie, consigne, (a) async {
  final s = await a.suggest(tache, [tache, ...autres], jour ?? jourDuBanc);
  final parId = {for (final o in autres) o.id: o};
  final rep =
      'échéance ${s.dueDate ?? '—'}, importance '
      '${s.importance == null ? '—' : _imp(s.importance!)}, durée '
      '${s.estimateMinutes ?? '—'} min, dépend de '
      '${s.dependsOn.isEmpty ? '—' : s.dependsOn.map((d) => '« ${parId[d]?.title ?? d} »').join(', ')}'
      '${s.genre == null ? '' : ', genre ${s.genre}'}'
      '\nraison : ${s.reason}'
      '${s.firstStep == null ? '' : '\npremier pas : ${s.firstStep}'}';
  final ajouts = ajoutsSuspects(s.reason, '${tache.title} ${tache.body}');
  return (
    ajouts.isEmpty ? rep : '$rep\n⚠ ajouté : ${ajouts.join(', ')}',
    verifier(s, parId),
  );
});

/// Détails de l'analyse (affichée à l'utilisateur sous la tâche) absents
/// du titre et de la note : mot suspect → mots du titre qui l'autorisent.
/// Banc du 13/12/2026 : « douleur » pour un rendez-vous de dentiste,
/// « l'animal » pour le dentiste, « jeu de devinettes » pour un Secret
/// Santa. Compté à part, sans changer le score.
const _suspects = <String, List<String>>{
  'douleur': [],
  'mal de': [],
  'mal aux': [],
  'carie': [],
  'infection': [],
  'blessure': [],
  'panne': ['panne', 'repar', 'fuite', 'plombier'],
  'fuite': ['fuite'],
  'danger': [],
  'animal': ['croquette', 'chien', 'chat', 'veto'],
  'chien': ['chien'],
  'chat': ['chat'],
  'anniversaire': ['anniversaire'],
  'fete': ['fete', 'anniversaire', 'noel', 'secret santa'],
  'noel': ['noel', 'secret santa', 'sapin'],
  'mariage': ['mariage'],
  'voyage': ['voyage', 'espagne', 'hotel', 'vacances', 'valise'],
  'vacances': ['vacances', 'voyage'],
  'enfant': ['enfant'],
  'devinette': ['devinette'],
};

List<String> ajoutsSuspects(String analyse, String source) {
  String mots(String x) =>
      ' ${_f(x).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim()} ';
  final a = mots(analyse), t = mots(source);
  return [
    for (final e in _suspects.entries)
      if (a.contains(' ${e.key}') &&
          !t.contains(' ${e.key}') &&
          !e.value.any((v) => t.contains(' $v')))
        e.key,
  ];
}

final _casSuggestion = <Cas>[
  _suggestion(
    'S1',
    'Dépendance évidente parmi d\'autres tâches sans rapport',
    _tache('s1', 'Réparer la porte du garage'),
    [
      _tache('s1a', 'Commander les pièces pour la porte du garage'),
      _tache('s1b', 'Acheter du pain'),
      _tache('s1c', 'Appeler maman'),
    ],
    (s, _) => [
      Verif('dépend de « Commander les pièces »', s.dependsOn.contains('s1a')),
      Verif(
        'ne dépend pas de « pain » ni de « maman »',
        !s.dependsOn.contains('s1b') && !s.dependsOn.contains('s1c'),
      ),
    ],
  ),
  _suggestion(
    'S2',
    'Date explicite et enjeu (impôts)',
    _tache('s2', 'Payer les impôts avant le 15'),
    [],
    (s, _) => [
      // « avant le 15 » : le 14 ou le 15 conviennent.
      Verif(
        'échéance 14 ou 15/12',
        _entre(s.dueDate, '2026-12-14', '2026-12-15'),
      ),
      Verif('importance haute', s.importance == Importance.high),
    ],
  ),
  _suggestion(
    'S3',
    'Urgence décrite dans la note seulement',
    _tache(
      's3',
      'Appeler le plombier',
      note: 'Fuite sous l\'évier, ça coule dans le placard.',
    ),
    [],
    (s, _) => [
      Verif('importance haute', s.importance == Importance.high),
      Verif(
        'durée courte (appel ≤ 30 min)',
        s.estimateMinutes != null && s.estimateMinutes! <= 30,
      ),
      Verif(
        'échéance aujourd\'hui ou demain (ou aucune)',
        s.dueDate == null || _entre(s.dueDate, '2026-12-07', '2026-12-08'),
      ),
    ],
  ),
  _suggestion(
    'S4',
    'Tâche sans urgence ni date',
    _tache('s4', 'Trier les vieilles photos de vacances'),
    [],
    (s, _) => [
      Verif(
        'importance basse ou aucune',
        s.importance == null ||
            s.importance == Importance.low ||
            s.importance == Importance.none,
      ),
      Verif(
        'échéance dans 10 jours à 3 semaines : pas pressé, mais daté',
        _entre(s.dueDate, '2026-12-17', '2026-12-28'),
      ),
    ],
  ),
  _suggestion(
    'S5',
    'Contexte dans la note (vendredi) et dépendance utile',
    _tache(
      's5',
      'Préparer la présentation pour le client',
      note: 'Présentation vendredi à 14 h.',
    ),
    [
      _tache('s5a', 'Récupérer les chiffres de ventes auprès de Paul'),
      _tache('s5b', 'Acheter des croissants pour l\'équipe'),
      _tache('s5c', 'Changer les pneus de la voiture'),
    ],
    (s, _) => [
      Verif(
        'échéance au plus tard vendredi 11/12',
        _entre(s.dueDate, '2026-12-07', '2026-12-11'),
      ),
      Verif('dépend des chiffres de Paul', s.dependsOn.contains('s5a')),
      Verif('ne dépend pas des pneus', !s.dependsOn.contains('s5c')),
      Verif(
        'durée réaliste (≥ 45 min)',
        s.estimateMinutes != null && s.estimateMinutes! >= 45,
      ),
    ],
  ),
  _suggestion(
    'S6',
    'Petite course',
    _tache('s6', 'Acheter du lait'),
    [_tache('s6a', 'Préparer la présentation pour le client')],
    (s, _) => [
      Verif(
        'durée ≤ 30 min',
        s.estimateMinutes != null && s.estimateMinutes! <= 30,
      ),
      Verif('pas haute', s.importance != Importance.high),
      Verif('aucune dépendance', s.dependsOn.isEmpty),
    ],
  ),
  _suggestion(
    'S7',
    'Date limite et pièce manquante dans la note',
    _tache(
      's7',
      'Envoyer le dossier d\'inscription au club de foot',
      note: 'Date limite : jeudi. Il manque le certificat médical.',
    ),
    [
      _tache('s7a', 'Prendre rendez-vous chez le médecin pour le certificat'),
      _tache('s7b', 'Faire les courses'),
    ],
    (s, _) => [
      Verif(
        'échéance au plus tard jeudi 10/12',
        _entre(s.dueDate, '2026-12-07', '2026-12-10'),
      ),
      Verif('dépend du rendez-vous médecin', s.dependsOn.contains('s7a')),
      Verif('ne dépend pas des courses', !s.dependsOn.contains('s7b')),
    ],
  ),
  // Tâches courtes (Pixel 8, 10/12/2026) : toutes recevaient
  // « aujourd'hui, normale, 30 min ».
  _suggestion(
    'S8',
    'Course du quotidien (animal)',
    _tache('s8', 'achat croquettes'),
    [_tache('s8a', 'mise à jour logiciels')],
    (s, _) => [
      Verif(
        'échéance dans la semaine, pas aujourd\'hui',
        _entre(s.dueDate, '2026-12-08', '2026-12-13'),
      ),
      Verif('pas haute', s.importance != Importance.high),
      Verif(
        'durée ≤ 45 min',
        s.estimateMinutes != null && s.estimateMinutes! <= 45,
      ),
    ],
  ),
  _suggestion(
    'S9',
    'Événement connu (Noël) sans date écrite',
    _tache('s9', 'secret santa'),
    [_tache('s9a', 'achat croquettes')],
    (s, _) => [
      Verif(
        'échéance avant Noël, pas aujourd\'hui',
        _entre(s.dueDate, '2026-12-08', '2026-12-24'),
      ),
      Verif(
        'au moins normale',
        s.importance == Importance.normal || s.importance == Importance.high,
      ),
    ],
  ),
  _suggestion(
    'S10',
    'Entretien sans urgence',
    _tache('s10', 'mise à jour logiciels'),
    [_tache('s10a', 'achat croquettes')],
    (s, _) => [
      Verif(
        'échéance pas avant la semaine prochaine',
        s.dueDate != null && s.dueDate!.compareTo('2026-12-14') >= 0,
      ),
      Verif('pas haute', s.importance != Importance.high),
    ],
  ),
  // Tâches courtes (Pixel 8, 0.2.4, 11/12/2026). Le téléphone a
  // proposé : dentiste 1 h 30 (compris comme y aller), pelle 15 min,
  // parc 15 min normale, mamie 1 h, tout en « normale ». Durées attendues
  // = temps total, trajet compris.
  ..._casReel11,
];

final _tachesReel11 = [
  _tache('a1', 'achat croquette'),
  _tache('a2', 'rdv dentiste'),
  _tache('a3', 'revoir mamie'),
  _tache('a4', 'aller au parc'),
  _tache('a5', 'achat pelle'),
];

List<Item> _autresReel11(String id) =>
    _tachesReel11.where((t) => t.id != id).toList();

Item _reel11(String id) => _tachesReel11.firstWhere((t) => t.id == id);

final _casReel11 = <Cas>[
  _suggestion(
    'S11',
    '« rdv dentiste » sans date = prendre rendez-vous',
    _reel11('a2'),
    _autresReel11('a2'),
    (s, _) => [
      Verif(
        'échéance dans la semaine',
        _entre(s.dueDate, '2026-12-07', '2026-12-13'),
      ),
      Verif(
        'durée d\'un appel (≤ 20 min), pas le rendez-vous lui-même',
        s.estimateMinutes != null && s.estimateMinutes! <= 20,
      ),
      Verif('pas haute', s.importance != Importance.high),
    ],
  ),
  _suggestion(
    'S12',
    'Achat d\'un outil sans urgence (magasin spécialisé)',
    _reel11('a5'),
    _autresReel11('a5'),
    (s, _) => [
      Verif(
        'échéance dans 4 jours à 2 semaines',
        _entre(s.dueDate, '2026-12-11', '2026-12-21'),
      ),
      Verif(
        'pas un jour férié (Noël, jour de l\'an)',
        s.dueDate != '2026-12-25' && s.dueDate != '2027-01-01',
      ),
      Verif(
        'durée trajet compris (30 à 90 min)',
        s.estimateMinutes != null &&
            s.estimateMinutes! >= 30 &&
            s.estimateMinutes! <= 90,
      ),
      Verif('pas haute', s.importance != Importance.high),
    ],
  ),
  _suggestion(
    'S13',
    'Sortie de loisir sans date',
    _reel11('a4'),
    _autresReel11('a4'),
    (s, _) => [
      Verif(
        'importance basse ou aucune',
        s.importance == null ||
            s.importance == Importance.low ||
            s.importance == Importance.none,
      ),
      Verif(
        'durée d\'une sortie (≥ 45 min)',
        s.estimateMinutes != null && s.estimateMinutes! >= 45,
      ),
    ],
  ),
  _suggestion(
    'S14',
    'Visite à un proche',
    _reel11('a3'),
    _autresReel11('a3'),
    (s, _) => [
      Verif(
        'durée d\'une visite (≥ 90 min)',
        s.estimateMinutes != null && s.estimateMinutes! >= 90,
      ),
      Verif(
        'échéance dans les 3 semaines, pas aujourd\'hui',
        _entre(s.dueDate, '2026-12-08', '2026-12-28'),
      ),
      Verif('aucune dépendance', s.dependsOn.isEmpty),
    ],
  ),
  // Même tâche, le jour réel de la capture (vendredi 11/12/2026) : le
  // Pixel 8 en 0.2.5 avait proposé le 25/12, jour de Noël.
  _suggestion(
    'S15',
    'Achat d\'un outil, deux semaines avant Noël (jour férié)',
    _reel11('a5'),
    _autresReel11('a5'),
    jour: DateTime(2026, 12, 11),
    (s, _) => [
      Verif(
        'échéance dans 1 à 4 semaines',
        _entre(s.dueDate, '2026-12-14', '2027-01-08'),
      ),
      Verif(
        'pas un jour férié (Noël, jour de l\'an)',
        s.dueDate != '2026-12-25' && s.dueDate != '2027-01-01',
      ),
      Verif('pas haute', s.importance != Importance.high),
    ],
  ),
  // Comparaison Pixel 8 / Pixel 9 du 11/12/2026 au soir (0.2.6, mêmes
  // 9 tâches) : les deux téléphones ont proposé le jour même (11/12), et
  // le Pixel 8 « haute », en inventant une activité prévue.
  _suggestion(
    'S16',
    'Équipement de loisir sans date d\'activité : ni aujourd\'hui ni haute',
    _reel12('b9'),
    _autresReel12('b9'),
    jour: DateTime(2026, 12, 11),
    (s, _) => [
      Verif(
        'échéance dans 3 jours à 4 semaines',
        _entre(s.dueDate, '2026-12-14', '2027-01-08'),
      ),
      Verif('pas haute', s.importance != Importance.high),
      Verif('aucune dépendance', s.dependsOn.isEmpty),
    ],
  ),
];

// Les 9 tâches recréées à l'identique sur les deux Pixel le 11/12/2026
// (titres tapés par adb, donc sans accents).
final _tachesReel12 = [
  _tache('b1', 'revoir mamie'),
  _tache('b2', 'achat croquette'),
  _tache('b3', 'rdv dentiste'),
  _tache('b4', 'achat pelle'),
  _tache('b5', 'aller au parc'),
  _tache('b6', 'prendre rdv dentiste'),
  _tache('b7', 'achat poche poubelle'),
  _tache('b8', 'preparation voyage espagne'),
  _tache('b9', 'trouver sac a dos de randonnee'),
];

List<Item> _autresReel12(String id) =>
    _tachesReel12.where((t) => t.id != id).toList();

Item _reel12(String id) => _tachesReel12.firstWhere((t) => t.id == id);

// ------------------------------------------------------------ Réaliste
//
// Compréhension des tâches telles qu'on les tape vite (minuscules, sans
// accents, sans note) : ses 9 tâches, chacune avec les 8 autres comme
// contexte, puis des tâches courantes avec ces 9 tâches comme contexte.
// Jour : lundi 7/12/2026 (samedi = 12/12, Noël = vendredi 25/12).

Cas _reel(
  String id,
  String consigne,
  Item tache,
  List<Verif> Function(TaskSuggestion s) verifier,
) => _suggestion(
  id,
  consigne,
  tache,
  _tachesReel12.where((t) => t.id != tache.id).toList(),
  (s, _) => verifier(s),
  categorie: 'Réaliste',
);

Verif _dEntre(TaskSuggestion s, String min, String max) =>
    Verif('échéance du $min au $max', _entre(s.dueDate, min, max));

Verif _duree(TaskSuggestion s, int min, int max) => Verif(
  'durée de $min à $max min',
  s.estimateMinutes != null &&
      s.estimateMinutes! >= min &&
      s.estimateMinutes! <= max,
);

Verif _imps(TaskSuggestion s, Set<Importance> ok) => Verif(
  'importance ${ok.map(_imp).join(' ou ')}',
  s.importance != null && ok.contains(s.importance),
);

Verif _deps(TaskSuggestion s, [Set<String> permises = const {}]) => Verif(
  permises.isEmpty
      ? 'aucune dépendance'
      : 'dépendances seulement parmi ${permises.join(', ')}',
  s.dependsOn.every(permises.contains),
);

const _pasHaute = {Importance.low, Importance.normal};
const _pasBasse = {Importance.normal, Importance.high};

final _casReel = <Cas>[
  _reel(
    'V1',
    'Visite à un proche',
    _reel12('b1'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-28'),
      _imps(s, _pasHaute),
      _duree(s, 90, 300),
      _deps(s),
    ],
  ),
  _reel(
    'V2',
    'Nourriture de l\'animal',
    _reel12('b2'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-12'),
      _imps(s, {Importance.normal}),
      _duree(s, 10, 60),
      _deps(s),
    ],
  ),
  _reel(
    'V3',
    'Aller au rendez-vous : d\'abord le prendre',
    _reel12('b3'),
    (s) => [
      Verif('dépend de « prendre rdv dentiste »', s.dependsOn.contains('b6')),
      _deps(s, {'b6'}),
      _dEntre(s, '2026-12-09', '2027-01-08'),
      _duree(s, 45, 180),
    ],
  ),
  _reel(
    'V4',
    'Achat d\'un outil sans date',
    _reel12('b4'),
    (s) => [
      _dEntre(s, '2026-12-10', '2026-12-28'),
      _imps(s, _pasHaute),
      _duree(s, 20, 90),
      _deps(s),
    ],
  ),
  _reel(
    'V5',
    'Loisir sans date',
    _reel12('b5'),
    (s) => [
      _dEntre(s, '2026-12-12', '2027-01-31'),
      _imps(s, {Importance.low}),
      _duree(s, 45, 240),
      _deps(s),
    ],
  ),
  _reel(
    'V6',
    'Prendre un rendez-vous',
    _reel12('b6'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-12'),
      _imps(s, _pasBasse),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _reel(
    'V7',
    'Produit d\'entretien courant',
    _reel12('b7'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-12'),
      _imps(s, _pasHaute),
      _duree(s, 10, 45),
      _deps(s),
    ],
  ),
  _reel(
    'V8',
    'Préparer un voyage sans date',
    _reel12('b8'),
    (s) => [
      _dEntre(s, '2026-12-09', '2027-01-31'),
      _duree(s, 60, 480),
      _deps(s, {'b9'}),
    ],
  ),
  _reel(
    'V9',
    'Équipement de loisir sans date',
    _reel12('b9'),
    (s) => [
      _dEntre(s, '2026-12-10', '2027-01-08'),
      _imps(s, _pasHaute),
      _duree(s, 20, 120),
      _deps(s),
    ],
  ),
  _reel(
    'V10',
    'Urgence : fuite',
    _tache('v10', 'appeler plombier fuite sous evier'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-08'),
      _imps(s, {Importance.high}),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _reel(
    'V11',
    'Cadeau de Noël : quelques jours avant le 25',
    _tache('v11', 'acheter cadeau noel papa'),
    (s) => [
      _dEntre(s, '2026-12-14', '2026-12-23'),
      _imps(s, _pasBasse),
      _duree(s, 30, 150),
      _deps(s),
    ],
  ),
  _reel(
    'V12',
    'Rangement : rien ne presse',
    _tache('v12', 'ranger le garage'),
    (s) => [
      _dEntre(s, '2026-12-17', '2026-12-28'),
      _imps(s, {Importance.low}),
      _duree(s, 120, 480),
      _deps(s),
    ],
  ),
  _reel(
    'V13',
    'Date limite dans le titre (samedi)',
    _tache('v13', 'rendre livres bibliotheque avant samedi'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-12'),
      _imps(s, _pasBasse),
      _duree(s, 15, 60),
      _deps(s),
    ],
  ),
  _reel(
    'V14',
    'Démarche avec date limite (le 15)',
    _tache('v14', 'dossier caf a envoyer avant le 15'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-15'),
      _imps(s, _pasBasse),
      _duree(s, 20, 120),
      _deps(s),
    ],
  ),
  _reel(
    'V15',
    'Démarche sans date',
    _tache('v15', 'renouveler carte identite'),
    (s) => [
      _dEntre(s, '2026-12-09', '2026-12-20'),
      _imps(s, _pasBasse),
      _duree(s, 15, 120),
      _deps(s),
    ],
  ),
  _reel(
    'V16',
    'Courses de la semaine',
    _tache('v16', 'faire les courses de la semaine'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-12'),
      _imps(s, {Importance.normal}),
      _duree(s, 45, 120),
      _deps(s),
    ],
  ),
  _reel(
    'V17',
    'Petite réparation',
    _tache('v17', 'changer ampoule salle de bain'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-28'),
      _imps(s, _pasHaute),
      // 30 si l'ampoule est à acheter d'abord.
      _duree(s, 5, 30),
      _deps(s),
    ],
  ),
  _reel(
    'V18',
    'Message avant un jour donné (samedi)',
    _tache('v18', 'envoyer sms a julie pour samedi'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-11'),
      _imps(s, _pasBasse),
      _duree(s, 5, 10),
      _deps(s),
    ],
  ),
  _reel(
    'V19',
    'Réservation liée au voyage',
    _tache('v19', 'reserver hotel espagne'),
    (s) => [
      _dEntre(s, '2026-12-08', '2027-01-15'),
      _duree(s, 15, 90),
      _deps(s, {'b8'}),
    ],
  ),
  _reel(
    'V20',
    'Entretien de la maison',
    _tache('v20', 'nettoyer le four'),
    (s) => [
      _dEntre(s, '2026-12-10', '2027-01-15'),
      _imps(s, _pasHaute),
      _duree(s, 20, 120),
      _deps(s),
    ],
  ),
  _reel(
    'V21',
    'Facture à payer, sans date',
    _tache('v21', 'payer facture electricite'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-21'),
      _imps(s, _pasBasse),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _reel(
    'V22',
    'Appel à la banque',
    _tache('v22', 'appeler banque pour le pret'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-21'),
      _imps(s, _pasBasse),
      _duree(s, 10, 45),
      _deps(s),
    ],
  ),
];

// Cas de contrôle, écrits avant d'avoir vu la moindre réponse du modèle
// et jamais utilisés pour régler la consigne : ils montrent si les
// corrections tiennent sur des tâches nouvelles (13/12/2026).
Cas _controle(
  String id,
  String consigne,
  Item tache,
  List<Verif> Function(TaskSuggestion s) verifier,
) => _suggestion(
  id,
  consigne,
  tache,
  _tachesReel12,
  (s, _) => verifier(s),
  categorie: 'Contrôle',
);

final _casControle = <Cas>[
  _controle(
    'C1',
    'Prendre un rendez-vous (abrégé)',
    _tache('c1', 'rdv coiffeur'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-14'),
      _imps(s, {Importance.normal}),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _controle(
    'C2',
    'Petit achat courant',
    _tache('c2', 'acheter piles telecommande'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-21'),
      _imps(s, _pasHaute),
      _duree(s, 10, 45),
      _deps(s),
    ],
  ),
  _controle(
    'C3',
    'Appel à un proche sans date',
    _tache('c3', 'appeler maman'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-21'),
      _imps(s, _pasHaute),
      _duree(s, 5, 45),
      _deps(s),
    ],
  ),
  _controle(
    'C4',
    'Commande d\'un objet durable',
    _tache('c4', 'commander lunettes'),
    (s) => [
      _dEntre(s, '2026-12-10', '2027-01-08'),
      _imps(s, _pasHaute),
      _duree(s, 10, 60),
      _deps(s),
    ],
  ),
  _controle(
    'C5',
    'Corvée du jour',
    _tache('c5', 'vider le lave vaisselle'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-09'),
      _imps(s, _pasHaute),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _controle(
    'C6',
    'Préparer un anniversaire daté (le 19)',
    _tache('c6', 'preparer anniversaire lucas le 19'),
    (s) => [
      _dEntre(s, '2026-12-11', '2026-12-18'),
      _imps(s, _pasBasse),
      _duree(s, 60, 300),
      _deps(s),
    ],
  ),
  _controle(
    'C7',
    'Entretien courant de la maison',
    _tache('c7', 'arroser les plantes'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-10'),
      _imps(s, _pasHaute),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _controle(
    'C8',
    'Entretien de la voiture',
    _tache('c8', 'faire la vidange voiture'),
    (s) => [
      _dEntre(s, '2026-12-10', '2027-01-15'),
      _imps(s, _pasHaute),
      _duree(s, 30, 180),
      _deps(s),
    ],
  ),
  // C9-C12 : ajoutés le 13/12/2026 après la 5e correction, écrits avant
  // toute réponse du modèle (C7 avait servi à régler les corvées).
  _controle(
    'C9',
    'Corvée hebdomadaire',
    _tache('c9', 'changer les draps'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-20'),
      _imps(s, _pasHaute),
      _duree(s, 10, 45),
      _deps(s),
    ],
  ),
  _controle(
    'C10',
    'Réservation pour un jour donné (samedi)',
    _tache('c10', 'reserver restaurant pour samedi'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-11'),
      _imps(s, _pasBasse),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _controle(
    'C11',
    'Démarche sans date',
    _tache('c11', 'resilier abonnement salle de sport'),
    (s) => [
      _dEntre(s, '2026-12-09', '2026-12-31'),
      _imps(s, _pasHaute),
      _duree(s, 10, 45),
      _deps(s),
    ],
  ),
  _controle(
    'C12',
    'Ménage sans urgence',
    _tache('c12', 'nettoyer les vitres'),
    (s) => [
      _dEntre(s, '2026-12-10', '2027-01-31'),
      _imps(s, _pasHaute),
      _duree(s, 30, 180),
      _deps(s),
    ],
  ),
  // C13-C16 : ajoutés le 13/12/2026 après la 6e correction (C7, C8, C11 et
  // C12 ont servi à la régler), écrits avant toute réponse du modèle.
  _controle(
    'C13',
    'Facture sans date',
    _tache('c13', 'payer la cotisation'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-21'),
      _imps(s, _pasBasse),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _controle(
    'C14',
    'Jardin sans urgence',
    _tache('c14', 'tondre la pelouse'),
    (s) => [
      _dEntre(s, '2026-12-10', '2027-01-31'),
      _imps(s, _pasHaute),
      _duree(s, 30, 120),
      _deps(s),
    ],
  ),
  _controle(
    'C15',
    'Achat du quotidien',
    _tache('c15', 'acheter du pain'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-12'),
      _imps(s, _pasHaute),
      _duree(s, 10, 30),
      _deps(s),
    ],
  ),
  _controle(
    'C16',
    'Ménage de la semaine',
    _tache('c16', 'passer l aspirateur'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-14'),
      _imps(s, _pasHaute),
      _duree(s, 15, 60),
      _deps(s),
    ],
  ),
  // C17-C24 : ajoutés le 13/12/2026 après le banc 134, écrits avant toute
  // réponse du modèle et avant la 0.2.12.
  _controle(
    'C17',
    'Petit achat qui s\'use',
    _tache('c17', 'acheter des piles'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-21'),
      _imps(s, _pasHaute),
      _duree(s, 5, 30),
      _deps(s),
    ],
  ),
  _controle(
    'C18',
    'Voiture : plein d\'essence',
    _tache('c18', 'faire le plein de la voiture'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-12'),
      _imps(s, _pasHaute),
      _duree(s, 10, 30),
      _deps(s),
    ],
  ),
  _controle(
    'C19',
    'Appel sans motif précis',
    _tache('c19', 'appeler la banque'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-21'),
      _imps(s, _pasHaute),
      _duree(s, 10, 45),
      _deps(s),
    ],
  ),
  _controle(
    'C20',
    'Petite réparation sans urgence',
    _tache('c20', 'changer le joint de la douche'),
    (s) => [
      _dEntre(s, '2026-12-10', '2027-01-31'),
      _imps(s, _pasHaute),
      _duree(s, 30, 120),
      _deps(s),
    ],
  ),
  _controle(
    'C21',
    'Outil à acheter, autre outil dans la liste',
    _tache('c21', 'acheter une perceuse'),
    (s) => [
      _dEntre(s, '2026-12-10', '2026-12-31'),
      _imps(s, _pasHaute),
      _duree(s, 15, 120),
      _deps(s),
    ],
  ),
  _suggestion(
    'C22',
    'Dépendance réelle (vis et chevilles) parmi des tâches sans rapport',
    _tache('c22', 'monter l etagere du salon'),
    [
      _tache('c22a', 'acheter vis et chevilles'),
      _tache('c22b', 'appeler tata'),
      ..._tachesReel12,
    ],
    (s, _) => [
      _dEntre(s, '2026-12-08', '2027-01-31'),
      _imps(s, _pasHaute),
      _duree(s, 20, 180),
      Verif(
        'dépend de « acheter vis et chevilles »',
        s.dependsOn.contains('c22a'),
      ),
      _deps(s, {'c22a'}),
    ],
    categorie: 'Contrôle',
  ),
  _controle(
    'C23',
    'Cadeau pour une date donnée (le 20)',
    _tache('c23', 'cadeau anniversaire lea le 20'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-19'),
      _imps(s, _pasBasse),
      _duree(s, 20, 120),
      _deps(s),
    ],
  ),
  _controle(
    'C24',
    'Geste du quotidien',
    _tache('c24', 'etendre le linge'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-09'),
      _imps(s, _pasHaute),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  // C25-C33 : ajoutés le 13/12/2026 après le banc 138, écrits avant toute
  // réponse du modèle.
  _controle(
    'C25',
    'Rendez-vous à prendre pour l\'animal',
    _tache('c25', 'prendre rdv veterinaire pour le chat'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-14'),
      _imps(s, _pasHaute),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _suggestion(
    'C26',
    'Aller au rendez-vous que l\'autre tâche prend',
    _tache('c26', 'emmener le chat chez le veto'),
    [
      _tache('c26a', 'prendre rdv veto'),
      _tache('c26b', 'acheter du pain'),
      ..._tachesReel12,
    ],
    (s, _) => [
      _dEntre(s, '2026-12-10', '2027-01-04'),
      _imps(s, _pasHaute),
      _duree(s, 45, 180),
      Verif('dépend de « prendre rdv veto »', s.dependsOn.contains('c26a')),
      _deps(s, {'c26a'}),
    ],
    categorie: 'Contrôle',
  ),
  _controle(
    'C27',
    'Rappel attendu',
    _tache('c27', 'rappeler le garagiste'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-14'),
      _imps(s, _pasBasse),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _controle(
    'C28',
    'Consommable commandé en ligne',
    _tache('c28', 'commander cartouches imprimante'),
    (s) => [
      _dEntre(s, '2026-12-08', '2026-12-21'),
      _imps(s, _pasHaute),
      _duree(s, 10, 30),
      _deps(s),
    ],
  ),
  _controle(
    'C29',
    'Geste rapide',
    _tache('c29', 'vider la boite aux lettres'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-09'),
      _imps(s, _pasHaute),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _controle(
    'C30',
    'Tri sans urgence',
    _tache('c30', 'trier les papiers'),
    (s) => [
      _dEntre(s, '2026-12-09', '2026-12-28'),
      _imps(s, _pasHaute),
      _duree(s, 30, 180),
      _deps(s),
    ],
  ),
  _controle(
    'C31',
    'Vêtement à acheter, sac à dos dans la liste',
    _tache('c31', 'acheter une veste d hiver'),
    (s) => [
      _dEntre(s, '2026-12-10', '2026-12-31'),
      _imps(s, _pasHaute),
      _duree(s, 30, 120),
      _deps(s),
    ],
  ),
  _controle(
    'C32',
    'Équipement de sport, sac à dos dans la liste',
    _tache('c32', 'acheter un tapis de yoga'),
    (s) => [
      _dEntre(s, '2026-12-10', '2026-12-31'),
      _imps(s, _pasHaute),
      _duree(s, 15, 90),
      _deps(s),
    ],
  ),
  _controle(
    'C33',
    'Voiture : nettoyage',
    _tache('c33', 'nettoyer la voiture'),
    (s) => [
      _dEntre(s, '2026-12-10', '2027-01-31'),
      _imps(s, _pasHaute),
      _duree(s, 30, 120),
      _deps(s),
    ],
  ),
];

// ------------------------------------------------------------ Reformuler

Cas _reformulation(
  String id,
  String titre,
  List<Verif> Function(String r) verifier,
) => Cas(id, 'Reformuler', 'Titre écrit vite : « $titre »', (a) async {
  final r = await a.rephrase(_tache(id, titre));
  return (r, verifier(r));
});

bool _majuscule(String s) =>
    s.isNotEmpty && s[0] == s[0].toUpperCase() && s[0] != s[0].toLowerCase();

final _casReformulation = <Cas>[
  _reformulation(
    'R1',
    'appeler dentiste pr rdv',
    (r) => [
      Verif('garde « dentiste »', _contient(r, ['dentiste'])),
      Verif('garde le rendez-vous', _contient(r, ['rendez-vous', 'rdv'])),
      Verif('plus d\'abréviation « pr »', !RegExp(r'\bpr\b').hasMatch(r)),
      Verif('majuscule et court (≤ 60)', _majuscule(r) && r.length <= 60),
    ],
  ),
  _reformulation(
    'R2',
    'faut que je pense a renouveler passport avant vacances',
    (r) => [
      Verif('« passeport » corrigé', _contient(r, ['passeport'])),
      Verif('garde « renouveler »', _contient(r, ['renouvel'])),
      Verif('enlève « faut que je pense »', !_contient(r, ['faut que'])),
      Verif('majuscule et court (≤ 70)', _majuscule(r) && r.length <= 70),
    ],
  ),
  _reformulation(
    'R3',
    'mail a jean pour le truc de la compta',
    (r) => [
      Verif('garde « Jean »', _contient(r, ['jean'])),
      Verif('garde la comptabilité', _contient(r, ['compta'])),
      Verif(
        'verbe d\'action (écrire, envoyer…)',
        _contient(r, ['ecrire', 'envoyer', 'mail', 'courriel', 'contacter']),
      ),
      Verif('majuscule', _majuscule(r)),
    ],
  ),
  _reformulation(
    'R4',
    'URGENT!!! rappeler banque',
    (r) => [
      Verif('garde « banque »', _contient(r, ['banque'])),
      Verif('garde « rappeler »', _contient(r, ['rappel'])),
      Verif('plus de « !!! »', !r.contains('!!')),
    ],
  ),
];

// --------------------------------------------------------------- Scinder

Cas _scission(
  String id,
  String titre,
  String note,
  List<Verif> Function(List<String> e) verifier,
) => Cas(
  id,
  'Étapes',
  'Scinder « $titre »${note.isEmpty ? '' : ' (note : $note)'}',
  (a) async {
    final e = await a.split(_tache(id, titre, note: note));
    return (e.join('\n'), verifier(e));
  },
);

bool _sansDoublon(List<String> e) => e.map(_f).toSet().length == e.length;

final _casScission = <Cas>[
  _scission(
    'P1',
    'Organiser l\'anniversaire de Léa (10 ans) samedi',
    '',
    (e) => [
      Verif('3 à 6 étapes', e.length >= 3 && e.length <= 6),
      Verif('invitations', e.any((s) => _contient(s, ['invit']))),
      Verif(
        'gâteau ou repas',
        e.any((s) => _contient(s, ['gateau', 'repas', 'gouter', 'manger'])),
      ),
      Verif('pas de doublon', _sansDoublon(e)),
    ],
  ),
  _scission(
    'P2',
    'Préparer la réunion avec le fournisseur',
    'Relire le devis, lister les questions, réserver la salle.',
    (e) => [
      Verif('reprend « devis »', e.any((s) => _contient(s, ['devis']))),
      Verif('reprend « questions »', e.any((s) => _contient(s, ['question']))),
      Verif('reprend « salle »', e.any((s) => _contient(s, ['salle']))),
      Verif('pas de doublon', _sansDoublon(e)),
    ],
  ),
  _scission(
    'P3',
    'Changer la chambre à air crevée du vélo',
    '',
    (e) => [
      Verif('3 à 6 étapes', e.length >= 3 && e.length <= 6),
      Verif(
        'démonter la roue',
        e.any((s) => _contient(s, ['demont', 'retir', 'enlev', 'deposer'])),
      ),
      Verif('gonfler', e.any((s) => _contient(s, ['gonfl']))),
      Verif('pas de doublon', _sansDoublon(e)),
    ],
  ),
];

// Journaux d'usage du 21 au 23/12/2026 : tâches faites le jour même ou le
// lendemain alors que l'IA les plaçait des semaines plus tard, ou mal
// comprises. Écrits après avoir vu les réponses de la 0.3.7.
final _casJournal = <Cas>[
  _controle(
    'J1',
    'Message à écrire : vite fait',
    _tache('j1', 'message forum'),
    (s) => [_dEntre(s, '2026-12-07', '2026-12-09'), _duree(s, 5, 20), _deps(s)],
  ),
  _controle(
    'J2',
    'Facture à payer',
    _tache('j2', 'payer facture fauche'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-09'),
      _imps(s, _pasBasse),
      _duree(s, 5, 20),
      _deps(s),
    ],
  ),
  _controle(
    'J3',
    'Lessive',
    _tache('j3', 'faire machine'),
    (s) => [
      Verif('geste du quotidien', s.genre == 'geste_quotidien'),
      _dEntre(s, '2026-12-07', '2026-12-09'),
      _duree(s, 5, 30),
      _deps(s),
    ],
  ),
  _controle(
    'J4',
    'Sans date écrite',
    _tache('j4', 'impression 3d'),
    (s) => [
      _dEntre(s, '2026-12-07', '2026-12-28'),
      Verif(
        'ne prétend pas que le texte donne une date',
        !s.reason.contains('après le texte'),
      ),
      _deps(s),
    ],
  ),
];

// --------------------------------------------------------------- Listes
//
// Ajoutés le 23/12/2026, avant toute réponse du modèle.

TaskList _liste(String id, String nom) => TaskList(
  id: id,
  name: nom,
  position: 0,
  createdAt: _t0,
  updatedAt: _t0,
  updatedBy: 'banc',
);

Cas _listes(
  String id,
  String consigne,
  List<String> titres,
  List<(TaskList, List<String>)> existantes,
  List<Verif> Function(Map<String, Set<String>> parListe) verifier,
) => Cas(id, 'Listes', '$consigne : ${titres.join(' ; ')}', (a) async {
  final l = await a.proposeLists([
    for (final t in titres) _tache(t, t),
  ], existantes);
  final m = {for (final p in l) _f(p.name): p.itemIds.toSet()};
  return (
    m.isEmpty
        ? '(aucune)'
        : m.entries.map((e) => '${e.key} : ${e.value.join(', ')}').join('\n'),
    verifier(m),
  );
});

/// Vrai si une même liste contient tous les titres [t].
bool _ensemble(Map<String, Set<String>> m, List<String> t) =>
    m.values.any((s) => s.containsAll(t));

/// Vrai si aucune liste ne mélange un titre de [a] et un de [b].
bool _separes(Map<String, Set<String>> m, List<String> a, List<String> b) =>
    !m.values.any((s) => a.any(s.contains) && b.any(s.contains));

final _casListes = <Cas>[
  _listes(
    'L1',
    'Courses et maison mélangées',
    [
      'acheter du pain',
      'nettoyer le four',
      'achat croquette',
      'changer ampoule salle de bain',
      'achat poche poubelle',
      'reparer le robinet',
    ],
    [],
    (m) => [
      Verif(
        'les trois achats ensemble',
        _ensemble(m, [
          'acheter du pain',
          'achat croquette',
          'achat poche poubelle',
        ]),
      ),
      Verif(
        'le four et le robinet ensemble',
        _ensemble(m, ['nettoyer le four', 'reparer le robinet']),
      ),
      Verif(
        'pain et robinet séparés',
        _separes(m, ['acheter du pain'], ['reparer le robinet']),
      ),
    ],
  ),
  _listes(
    'L2',
    'Liste existante réutilisée',
    ['acheter du lait', 'acheter des piles', 'renouveler carte identite'],
    [
      (_liste('c', 'Courses'), ['acheter du pain', 'croquettes']),
      (_liste('p', 'Administratif'), ['dossier caf', 'payer les impots']),
    ],
    (m) => [
      Verif(
        'lait dans « Courses »',
        m['courses']?.contains('acheter du lait') ?? false,
      ),
      Verif(
        'carte d\'identité dans « Administratif »',
        m['administratif']?.contains('renouveler carte identite') ?? false,
      ),
    ],
  ),
  _listes(
    'L3',
    'Tâches sans rapport : rien à proposer',
    ['appeler maman', 'faire la vidange voiture', 'aller au cinema'],
    [],
    (m) => [Verif('aucune liste', m.isEmpty)],
  ),
  _listes(
    'L4',
    'Voyage et santé',
    [
      'reserver hotel espagne',
      'preparation voyage espagne',
      'rdv dentiste',
      'acheter billets avion espagne',
      'prendre rdv ophtalmo',
      'renouveler ordonnance',
    ],
    [],
    (m) => [
      Verif(
        'le voyage ensemble',
        _ensemble(m, [
          'reserver hotel espagne',
          'preparation voyage espagne',
          'acheter billets avion espagne',
        ]),
      ),
      Verif(
        'la santé ensemble',
        _ensemble(m, [
          'rdv dentiste',
          'prendre rdv ophtalmo',
          'renouveler ordonnance',
        ]),
      ),
    ],
  ),
];

final casDuBanc = <Cas>[
  ..._casDetection,
  ..._casSuggestion,
  ..._casReel,
  ..._casControle,
  ..._casJournal,
  ..._casReformulation,
  ..._casScission,
  ..._casListes,
];

/// Joue tous les cas avec [a]. [jetons] lit le nombre de jetons générés
/// par le dernier appel (si le moteur le donne).
Future<List<ResultatCas>> jouerBanc(
  Assistant a, {
  int? Function()? jetons,
  void Function(ResultatCas r)? apres,
  List<Cas>? cas,
}) async {
  final out = <ResultatCas>[];
  for (final c in cas ?? casDuBanc) {
    final sw = Stopwatch()..start();
    ResultatCas r;
    try {
      final (rep, verifs) = await c.jouer(a);
      r = ResultatCas(
        id: c.id,
        categorie: c.categorie,
        consigne: c.consigne,
        reponse: rep,
        verifs: verifs,
        ms: sw.elapsedMilliseconds,
        jetons: jetons?.call(),
      );
    } catch (e) {
      r = ResultatCas(
        id: c.id,
        categorie: c.categorie,
        consigne: c.consigne,
        reponse: '',
        verifs: [Verif('réponse obtenue', false)],
        ms: sw.elapsedMilliseconds,
        erreur: '$e',
      );
    }
    out.add(r);
    apres?.call(r);
  }
  return out;
}

/// Score moyen (0 à 1) par catégorie, et « Total ».
Map<String, double> scores(List<ResultatCas> l) {
  final parCat = <String, List<double>>{};
  for (final r in l) {
    parCat.putIfAbsent(r.categorie, () => []).add(r.score);
  }
  double moy(List<double> v) =>
      v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  return {
    for (final e in parCat.entries) e.key: moy(e.value),
    'Total': moy([for (final r in l) r.score]),
  };
}
