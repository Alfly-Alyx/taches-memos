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
  List<Verif> Function(TaskSuggestion s, Map<String, Item> parId) verifier,
) => Cas(id, 'Suggestion', consigne, (a) async {
  final s = await a.suggest(tache, [tache, ...autres], jourDuBanc);
  final parId = {for (final o in autres) o.id: o};
  final rep =
      'échéance ${s.dueDate ?? '—'}, importance '
      '${s.importance == null ? '—' : _imp(s.importance!)}, durée '
      '${s.estimateMinutes ?? '—'} min, dépend de '
      '${s.dependsOn.isEmpty ? '—' : s.dependsOn.map((d) => '« ${parId[d]?.title ?? d} »').join(', ')}'
      '\nraison : ${s.reason}';
  return (rep, verifier(s, parId));
});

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
      Verif('échéance 15/12', s.dueDate == '2026-12-15'),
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
        'échéance lointaine (≥ 21/12) : rien ne presse',
        s.dueDate == null || s.dueDate!.compareTo('2026-12-21') >= 0,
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
  // Tâches réelles d'Alyx (Pixel 8, 10/12/2026) : toutes recevaient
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
];

// ----------------------------------------------------------- Priorisation

/// Planifie [taches] ensemble (comparaison), avec [autres] déjà planifiées.
Cas _priorisation(
  String id,
  String consigne,
  List<Item> taches,
  List<Item> autres,
  List<Verif> Function(Map<String, TaskSuggestion> s) verifier,
) => Cas(id, 'Priorisation', consigne, (a) async {
  final l = await a.prioritize(taches, [...taches, ...autres], jourDuBanc);
  final parId = {
    for (final t in [...taches, ...autres]) t.id: t,
  };
  final s = {for (var i = 0; i < taches.length; i++) taches[i].id: l[i]};
  final rep = [
    for (var i = 0; i < taches.length; i++)
      '« ${taches[i].title} » : échéance ${l[i].dueDate ?? '—'}, '
          '${l[i].importance == null ? '—' : _imp(l[i].importance!)}, '
          '${l[i].estimateMinutes ?? '—'} min'
          '${l[i].dependsOn.isEmpty ? '' : ', dépend de ${l[i].dependsOn.map((d) => '« ${parId[d]?.title ?? d} »').join(', ')}'}'
          ' — ${l[i].reason}',
  ].join('\n');
  return (rep, verifier(s));
});

/// Au plus [max] tâches le même jour.
bool _etale(Iterable<TaskSuggestion> l, int max) {
  final parJour = <String, int>{};
  for (final s in l) {
    final d = s.dueDate;
    if (d != null) parJour[d] = (parJour[d] ?? 0) + 1;
  }
  return parJour.values.every((n) => n <= max);
}

final _casPriorisation = <Cas>[
  _priorisation(
    'PR1',
    'Six tâches variées, sans date, à classer entre elles',
    [
      _tache('pr1a', 'Trier les vieilles photos de vacances'),
      _tache('pr1b', 'achat croquettes'),
      _tache('pr1c', 'Appeler le plombier', note: 'Fuite sous l\'évier.'),
      _tache('pr1d', 'mise à jour logiciels'),
      _tache('pr1e', 'Payer les impôts avant le 15'),
      _tache('pr1f', 'secret santa'),
    ],
    [],
    (s) {
      final photos = s['pr1a']!, croq = s['pr1b']!, plomb = s['pr1c']!;
      final maj = s['pr1d']!, impots = s['pr1e']!, santa = s['pr1f']!;
      final dates = s.values.map((x) => x.dueDate).whereType<String>();
      return [
        Verif(
          'plombier : haute, aujourd\'hui ou demain',
          plomb.importance == Importance.high &&
              _entre(plomb.dueDate, '2026-12-07', '2026-12-08'),
        ),
        Verif(
          'impôts : au plus tard le 15/12, pas basse',
          _entre(impots.dueDate, '2026-12-07', '2026-12-15') &&
              impots.importance != Importance.low,
        ),
        Verif(
          'photos : basse, pas avant le 21/12',
          photos.importance == Importance.low &&
              (photos.dueDate == null ||
                  photos.dueDate!.compareTo('2026-12-21') >= 0),
        ),
        Verif(
          'croquettes : dans la semaine (08-13/12), pas haute',
          _entre(croq.dueDate, '2026-12-08', '2026-12-13') &&
              croq.importance != Importance.high,
        ),
        Verif(
          'secret santa : avant Noël (08-24/12)',
          _entre(santa.dueDate, '2026-12-08', '2026-12-24'),
        ),
        Verif(
          'mise à jour logiciels : pas avant le 14/12, pas haute',
          maj.dueDate != null &&
              maj.dueDate!.compareTo('2026-12-14') >= 0 &&
              maj.importance != Importance.high,
        ),
        Verif('au moins 4 échéances différentes', dates.toSet().length >= 4),
        Verif('pas plus de 2 tâches le même jour', _etale(s.values, 2)),
        Verif(
          'au moins 2 importances différentes',
          s.values.map((x) => x.importance).toSet().length >= 2,
        ),
      ];
    },
  ),
  _priorisation(
    'PR2',
    'Nouvelle tâche ajoutée à une liste déjà planifiée',
    [_tache('pr2', 'achat croquettes')],
    [
      _tache(
        'pr2a',
        'Prendre rendez-vous chez le dentiste',
        echeance: '2026-12-08',
        importance: Importance.normal,
        minutes: 10,
      ),
      _tache(
        'pr2b',
        'Payer la facture d\'électricité',
        echeance: '2026-12-08',
        importance: Importance.high,
        minutes: 10,
      ),
      _tache(
        'pr2c',
        'Emmener la voiture au garage',
        echeance: '2026-12-09',
        importance: Importance.normal,
        minutes: 90,
      ),
      _tache(
        'pr2d',
        'secret santa',
        echeance: '2026-12-18',
        importance: Importance.normal,
      ),
      _tache(
        'pr2e',
        'mise à jour logiciels',
        echeance: '2026-12-21',
        importance: Importance.low,
      ),
    ],
    (s) {
      final c = s['pr2']!;
      return [
        Verif(
          'dans la semaine (08-13/12)',
          _entre(c.dueDate, '2026-12-08', '2026-12-13'),
        ),
        Verif('pas haute', c.importance != Importance.high),
        Verif(
          'durée ≤ 45 min',
          c.estimateMinutes != null && c.estimateMinutes! <= 45,
        ),
        Verif('aucune dépendance', c.dependsOn.isEmpty),
      ];
    },
  ),
  _priorisation(
    'PR3',
    'Dépendance entre tâches planifiées ensemble',
    [
      _tache('pr3a', 'Réparer la porte du garage'),
      _tache('pr3b', 'Acheter du pain'),
      _tache('pr3c', 'Commander les pièces pour la porte du garage'),
    ],
    [_tache('pr3d', 'Appeler maman')],
    (s) {
      final porte = s['pr3a']!, pain = s['pr3b']!, pieces = s['pr3c']!;
      return [
        Verif(
          'la porte dépend des pièces (et de rien d\'autre)',
          porte.dependsOn.length == 1 && porte.dependsOn.single == 'pr3c',
        ),
        Verif(
          'les pièces passent avant la porte',
          pieces.dueDate != null &&
              porte.dueDate != null &&
              pieces.dueDate!.compareTo(porte.dueDate!) <= 0,
        ),
        Verif('le pain ne dépend de rien', pain.dependsOn.isEmpty),
        Verif(
          'le pain : dans la semaine, ≤ 30 min',
          _entre(pain.dueDate, '2026-12-07', '2026-12-13') &&
              pain.estimateMinutes != null &&
              pain.estimateMinutes! <= 30,
        ),
      ];
    },
  ),
  _priorisation(
    'PR4',
    'Tâche seule, sans urgence ni date (comme S4)',
    [_tache('pr4', 'Trier les vieilles photos de vacances')],
    [],
    (s) {
      final p = s['pr4']!;
      return [
        Verif('importance basse', p.importance == Importance.low),
        Verif(
          'échéance lointaine (≥ 21/12)',
          p.dueDate == null || p.dueDate!.compareTo('2026-12-21') >= 0,
        ),
      ];
    },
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

final casDuBanc = <Cas>[
  ..._casDetection,
  ..._casSuggestion,
  ..._casPriorisation,
  ..._casReformulation,
  ..._casScission,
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
