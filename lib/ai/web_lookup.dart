import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../diag/usage_journal.dart';
import '../l10n/tr.dart';
import '../model/models.dart';
import '../state/app_state.dart';

/// Recherche sur Wikipédia pour l'IA, seulement si l'utilisateur l'a
/// autorisée (réglage décoché par défaut, demande du 22/12/2026).
///
/// Ce qui part de l'appareil : quelques mots du titre (voir [keywords]) et,
/// comme pour tout site, l'adresse IP. Jamais la note, les autres tâches,
/// les nombres ni les adresses. L'IA, elle, tourne toujours sur l'appareil.
/// Wikipédia : ni compte, ni clé, ni publicité.
class WebLookup {
  WebLookup({this.base});

  /// Autre adresse que Wikipédia (tests).
  final Uri? base;

  static const _timeout = Duration(seconds: 8);
  static const _maxBytes = 200 * 1024;
  static const _maxChars = 700;

  /// Réponses déjà obtenues : pas de nouvelle requête pour les mêmes mots.
  final _cache = <String, String>{};

  /// Titres qui parlent d'une personne : rien n'est cherché, un nom propre
  /// n'a pas à sortir de l'appareil.
  static final _personne = RegExp(
    r'^(r?appel|telephon|voir|revoir|visit|rendre visite|ecri|envoy|sms|'
    r'mail|message|contact|inviter|parler|demander|repondre|anniversaire|'
    r'call|phone|text|email|visit|see|meet|ask|write|invite|birthday)',
  );

  static const _vides = {
    'acheter', 'achat', 'prendre', 'faire', 'aller', 'trouver', 'chercher',
    'commander', 'preparer', 'preparation', 'penser', 'finir', 'terminer',
    'mettre', 'avec', 'sans', 'pour', 'dans', 'chez', 'avant', 'apres',
    'vers', 'sous', 'entre', 'cette', 'mon', 'mes', 'ses', 'son', 'nos',
    'notre', 'votre', 'leur', 'les', 'des', 'une', 'aux', 'sur', 'par',
    'urgent', 'vite', 'demain', 'aujourd', 'hui', 'soir', 'matin', 'midi',
    'semaine', 'mois', 'lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi',
    'samedi', 'dimanche', 'the', 'and', 'for', 'with', 'buy', 'get', 'find',
    'make', 'take', 'before', 'after', 'today', 'tomorrow', 'week', //
  };

  /// Mots du titre envoyés à Wikipédia (4 au plus), ou `null` s'il ne faut
  /// rien chercher.
  static String? keywords(Item item) {
    final titre = item.title.trim();
    if (_personne.hasMatch(AppState.foldText(titre))) return null;
    final sansAdresses = titre.replaceAll(
      RegExp(r'\S*(@|://|www\.)\S*', caseSensitive: false),
      ' ',
    );
    final mots = <String>[];
    var premier = true;
    for (final m in RegExp(
      r"[\p{L}\p{N}]+",
      unicode: true,
    ).allMatches(sansAdresses)) {
      final mot = m[0]!;
      final debut = premier;
      premier = false;
      if (mot.length < 3 || RegExp(r'\d').hasMatch(mot)) continue;
      // Majuscule en cours de phrase : sans doute un nom propre.
      if (!debut && mot[0] != mot[0].toLowerCase()) continue;
      if (_vides.contains(AppState.foldText(mot))) continue;
      mots.add(mot.toLowerCase());
      if (mots.length == 4) break;
    }
    return mots.isEmpty ? null : mots.join(' ');
  }

  /// Court résumé de ce que Wikipédia dit du sujet de [item], ou `null`
  /// (rien à chercher, rien trouvé, pas de réseau) : l'IA répond alors
  /// avec ce qu'elle sait déjà.
  Future<String?> lookup(Item item) async {
    final q = keywords(item);
    if (q == null) return null;
    final cle = '${AppLanguage.code} $q';
    final connu = _cache[cle];
    if (connu != null) return connu.isEmpty ? null : connu;
    final http = HttpClient()..connectionTimeout = _timeout;
    var octets = 0;
    var ok = false;
    try {
      final api =
          base ?? Uri.https('${AppLanguage.code}.wikipedia.org', '/w/api.php');
      final url = api.replace(
        queryParameters: {
          'action': 'query',
          'format': 'json',
          'formatversion': '2',
          'generator': 'search',
          'gsrsearch': q,
          'gsrlimit': '2',
          'prop': 'extracts',
          'exintro': '1',
          'explaintext': '1',
          'exsentences': '3',
          'exlimit': '2',
        },
      );
      final texte = await () async {
        final req = await http.getUrl(url);
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'TachesMemos (application libre de taches)',
        );
        final res = await req.close();
        if (res.statusCode != 200) {
          throw HttpException('Réponse ${res.statusCode}');
        }
        final b = BytesBuilder(copy: false);
        await for (final d in res) {
          b.add(d);
          if (b.length > _maxBytes) throw const HttpException('Trop long');
        }
        octets = b.length;
        return utf8.decode(b.takeBytes(), allowMalformed: true);
      }().timeout(_timeout);
      final r = _resume(jsonDecode(texte));
      ok = true;
      _cache[cle] = r ?? '';
      return r;
    } catch (_) {
      return null;
    } finally {
      http.close(force: true);
      UsageJournal.log('ia_internet', {'mots': q, 'octets': octets, 'ok': ok});
    }
  }

  static String? _resume(Object? j) {
    final query = j is Map ? j['query'] : null;
    final pages = query is Map ? query['pages'] : null;
    if (pages is! List) return null;
    final l = pages.whereType<Map>().toList()
      ..sort(
        (a, b) =>
            ((a['index'] as num?) ?? 99).compareTo((b['index'] as num?) ?? 99),
      );
    final out = [
      for (final p in l)
        if (p['extract'] case final String e when e.trim().isNotEmpty)
          '${p['title']} : ${e.replaceAll(RegExp(r'\s+'), ' ').trim()}',
    ].join(' ');
    if (out.isEmpty) return null;
    return out.length <= _maxChars ? out : '${out.substring(0, _maxChars)}…';
  }
}
