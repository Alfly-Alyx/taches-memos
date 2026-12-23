import 'dart:convert';
import 'dart:io';

import 'package:taches_memos/l10n/tr.dart';
import 'package:xml/xml.dart';

import '../storage/storage_backend.dart';
import 'ics.dart';
import 'service_http.dart';
import 'task_service.dart';

/// Serveur CalDAV (Nextcloud Tasks, Radicale, Baïkal, Synology…), le même
/// que celui d'un agenda Thunderbird en réseau.
///
/// Une liste = un calendrier qui accepte les tâches ; une étape = une
/// sous-tâche (RELATED-TO). Seuls les calendriers changés depuis la
/// dernière fois sont relus (`getctag`, puis `getetag` de chaque tâche).
class CalDavService extends TaskService {
  CalDavService({
    required String serverUrl,
    required this.username,
    required String password,
    this.preferredList,
    String? trustedCertificate,
    HttpClient? client,
  }) : _server = parseServerUrl(serverUrl),
       _http = ServiceHttp(
         'CalDAV',
         ServiceHttp.basic(username, password),
         trustedCertificate: trustedCertificate,
         client: client,
       );

  final Uri _server;
  final String username;

  /// Calendrier des tâches sans liste, choisi à la connexion.
  final String? preferredList;
  final ServiceHttp _http;

  static const _dav = 'DAV:';
  static const _cal = 'urn:ietf:params:xml:ns:caldav';

  /// Dossier des calendriers (null : l'adresse saisie est un calendrier).
  Uri? _home;
  bool _located = false;

  /// href du calendrier → (nom, ctag, tâches : href → [etag, contenu]).
  final _calendars = <String, _Calendar>{};

  @override
  String? get cache => jsonEncode({
    'home': _home?.toString(),
    'located': _located,
    'calendars': {
      for (final c in _calendars.values)
        c.href: {'name': c.name, 'ctag': c.ctag, 'todos': c.todos},
    },
  });

  @override
  set cache(String? value) {
    _calendars.clear();
    if (value == null) return;
    try {
      final j = jsonDecode(value) as Map<String, dynamic>;
      _home = j['home'] == null ? null : Uri.parse(j['home'] as String);
      _located = j['located'] == true;
      for (final e in (j['calendars'] as Map<String, dynamic>).entries) {
        final c = e.value as Map<String, dynamic>;
        _calendars[e.key] = _Calendar(e.key, c['name'] as String)
          ..ctag = c['ctag'] as String?
          ..todos.addAll({
            for (final t in (c['todos'] as Map<String, dynamic>).entries)
              t.key: (t.value as List).cast<String>(),
          });
      }
    } catch (_) {
      _calendars.clear();
      _located = false;
    }
  }

  // ---------------------------------------------------------- Requêtes

  Future<ServiceResponse> _xml(
    String method,
    Uri url,
    String body, {
    String depth = '0',
  }) async {
    var target = url;
    for (var i = 0; i < 5; i++) {
      final r = await _http.send(
        method,
        target,
        headers: {
          'Depth': depth,
          'Content-Type': 'application/xml; charset=utf-8',
        },
        body: utf8.encode('<?xml version="1.0" encoding="utf-8"?>$body'),
      );
      final location = r.headers.value('location');
      if (r.status < 300 || r.status >= 400 || location == null) return r;
      final next = target.resolve(location);
      // Le mot de passe n'est jamais envoyé à un autre serveur, ni en
      // clair après une adresse https.
      if (next.host != _server.host ||
          (target.scheme == 'https' && next.scheme != 'https')) {
        throw StorageException(
          tr(
            'Le serveur renvoie vers une autre adresse ({host}). Saisissez-la directement.',
            {'host': '${next.scheme}://${next.host}'},
          ),
        );
      }
      target = next;
    }
    throw StorageException(tr('Trop de redirections.'));
  }

  static const _props =
      '<d:propfind xmlns:d="DAV:" xmlns:c="$_cal" '
      'xmlns:cs="http://calendarserver.org/ns/"><d:prop>'
      '<d:resourcetype/><d:displayname/><cs:getctag/><d:sync-token/>'
      '<d:current-user-principal/><c:calendar-home-set/>'
      '<c:supported-calendar-component-set/>'
      '</d:prop></d:propfind>';

  /// Réponses d'un « multistatus » : adresse → propriétés trouvées.
  List<(Uri, List<XmlElement>)> _responses(ServiceResponse r, Uri base) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(r.text);
    } on XmlException catch (e) {
      throw StorageException(tr('Réponse CalDAV illisible.'), e);
    }
    return [
      for (final resp in doc.findAllElements('response', namespaceUri: _dav))
        if (resp.getElement('href', namespaceUri: _dav) case final href?)
          (
            base.resolve(href.innerText.trim()),
            [
              for (final ps in resp.findElements(
                'propstat',
                namespaceUri: _dav,
              ))
                if ((ps.getElement('status', namespaceUri: _dav)?.innerText ??
                        '200')
                    .contains('200'))
                  ...?ps.getElement('prop', namespaceUri: _dav)?.childElements,
            ],
          ),
    ];
  }

  static XmlElement? _prop(List<XmlElement> props, String name) =>
      props.where((p) => p.localName == name).firstOrNull;

  static bool _isTaskCalendar(List<XmlElement> props) {
    final type = _prop(props, 'resourcetype');
    if (type == null ||
        type.findElements('calendar', namespaceUri: _cal).isEmpty) {
      return false;
    }
    final set = _prop(props, 'supported-calendar-component-set');
    if (set == null) return true;
    return set
        .findElements('comp', namespaceUri: _cal)
        .any((c) => c.getAttribute('name')?.toUpperCase() == 'VTODO');
  }

  /// Trouve les calendriers à partir de l'adresse saisie : calendrier,
  /// dossier de calendriers, ou serveur seul (adresses usuelles essayées).
  Future<void> _locate() async {
    if (_located) return;
    ServiceResponse? last;
    for (final start in {
      _server,
      _server.resolve('/.well-known/caldav'),
      _server.resolve('/remote.php/dav/'),
      _server.resolve('/dav/'),
    }) {
      final r = await _xml('PROPFIND', start, _props);
      last ??= r;
      if (r.status == 401) _http.check(r, tr('connexion'));
      if (r.status != 207) continue;
      final found = _responses(r, start);
      if (found.isEmpty) continue;
      final props = found.first.$2;
      if (_isTaskCalendar(props)) {
        _home = null;
        _located = true;
        return;
      }
      var home = _href(props, 'calendar-home-set', start);
      final principal = _href(props, 'current-user-principal', start);
      if (home == null && principal != null) {
        final p = await _xml('PROPFIND', principal, _props);
        if (p.status == 207) {
          final pr = _responses(p, principal);
          if (pr.isNotEmpty) {
            home = _href(pr.first.$2, 'calendar-home-set', principal);
          }
        }
      }
      if (home != null) {
        _home = home;
        _located = true;
        return;
      }
    }
    if (last != null && last.status != 207) _http.check(last, tr('connexion'));
    throw StorageException(
      tr(
        'Aucun calendrier CalDAV trouvé à cette adresse. Avec Nextcloud : l\'adresse du serveur, par exemple https://cloud.exemple.fr.',
      ),
    );
  }

  Uri? _href(List<XmlElement> props, String name, Uri base) {
    final h = _prop(
      props,
      name,
    )?.findElements('href', namespaceUri: _dav).firstOrNull?.innerText.trim();
    if (h == null || h.isEmpty) return null;
    final u = base.resolve(h);
    // Même serveur seulement (le mot de passe y est envoyé).
    return u.host == _server.host ? u : null;
  }

  /// Met à jour la liste des calendriers ; renvoie ceux qui ont changé.
  Future<Set<String>> _refreshCalendars() async {
    await _locate();
    final url = _home ?? _server;
    final r = await _xml(
      'PROPFIND',
      url,
      _props,
      depth: _home == null ? '0' : '1',
    );
    _http.check(r, tr('listes'));
    final seen = <String>{};
    final changed = <String>{};
    for (final (href, props) in _responses(r, url)) {
      if (!_isTaskCalendar(props)) continue;
      final key = href.toString();
      seen.add(key);
      final name = _prop(props, 'displayname')?.innerText.trim() ?? '';
      final segments = href.pathSegments.where((s) => s.isNotEmpty);
      final cal = _calendars[key] ??= _Calendar(key, '');
      cal.name = name.isNotEmpty
          ? name
          : segments.isEmpty
          ? tr('Tâches')
          : segments.last;
      final tag =
          _prop(props, 'getctag')?.innerText ??
          _prop(props, 'sync-token')?.innerText;
      if (tag == null || tag.isEmpty || tag != cal.ctag) {
        changed.add(key);
        cal.nextCtag = tag;
      }
    }
    _calendars.removeWhere((k, _) => !seen.contains(k));
    if (_calendars.isEmpty) {
      throw StorageException(
        tr('Aucun calendrier de ce serveur n\'accepte les tâches.'),
      );
    }
    return changed;
  }

  /// Calendrier des tâches sans liste.
  String get _default => _calendars.containsKey(preferredList)
      ? preferredList!
      : _calendars.keys.first;

  @override
  Future<String> identify() async {
    await _refreshCalendars();
    return '${(_home ?? _server).replace(userInfo: '')}|${username.toLowerCase()}';
  }

  @override
  Future<List<RemoteList>> lists() async => [
    for (final c in _calendars.values) RemoteList(id: c.href, name: c.name),
  ];

  // ----------------------------------------------------------- Lecture

  @override
  Future<RemoteSnapshot> pull() async {
    for (final key in await _refreshCalendars()) {
      await _readCalendar(_calendars[key]!);
    }
    final nodes = <TaskNode>[];
    final seen = <String>{};
    for (final c in _calendars.values) {
      for (final t in c.todos.values) {
        final todo = IcsTodo.parse(t[1]);
        if (todo == null || todo.uid.isEmpty || !seen.add(todo.uid)) continue;
        nodes.add(_node(todo, c.href));
      }
    }
    return RemoteSnapshot(
      tasks: assembleTasks(nodes),
      lists: await lists(),
      defaultList: _default,
    );
  }

  static TaskNode _node(IcsTodo t, String calendar) => TaskNode(
    id: t.uid,
    parent: t.parent,
    updatedAt: t.modified,
    data: t.data(calendar),
  );

  Future<void> _readCalendar(_Calendar cal) async {
    final url = Uri.parse(cal.href);
    final r = await _xml(
      'REPORT',
      url,
      '<c:calendar-query xmlns:d="DAV:" xmlns:c="$_cal"><d:prop><d:getetag/>'
          '</d:prop><c:filter><c:comp-filter name="VCALENDAR">'
          '<c:comp-filter name="VTODO"/></c:comp-filter></c:filter>'
          '</c:calendar-query>',
      depth: '1',
    );
    _http.check(r, cal.name);
    final etags = <String, String>{
      for (final (href, props) in _responses(r, url))
        href.toString(): _prop(props, 'getetag')?.innerText ?? '',
    };
    cal.todos.removeWhere((h, _) => !etags.containsKey(h));
    final wanted = [
      for (final e in etags.entries)
        if (e.value.isEmpty || cal.todos[e.key]?.first != e.value) e.key,
    ];
    for (var i = 0; i < wanted.length; i += 50) {
      final hrefs = wanted
          .skip(i)
          .take(50)
          .map((h) => '<d:href>${_escape(Uri.parse(h).path)}</d:href>')
          .join();
      final m = await _xml(
        'REPORT',
        url,
        '<c:calendar-multiget xmlns:d="DAV:" xmlns:c="$_cal"><d:prop>'
            '<d:getetag/><c:calendar-data/></d:prop>$hrefs'
            '</c:calendar-multiget>',
        depth: '1',
      );
      _http.check(m, cal.name);
      for (final (href, props) in _responses(m, url)) {
        final data = _prop(props, 'calendar-data')?.innerText;
        if (data == null) continue;
        cal.todos[href.toString()] = [
          _prop(props, 'getetag')?.innerText ?? '',
          data,
        ];
      }
    }
    cal.ctag = cal.nextCtag;
  }

  static String _escape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  (_Calendar, String, List<String>)? _locateTask(String uid) {
    for (final c in _calendars.values) {
      for (final e in c.todos.entries) {
        if (IcsTodo.parse(e.value[1])?.uid == uid) return (c, e.key, e.value);
      }
    }
    return null;
  }

  @override
  Future<Absence> checkAbsent(String remoteId) async {
    // Le contenu de chaque calendrier vient d'être lu en entier : la tâche
    // est supprimée, ou devenue la sous-tâche d'une autre.
    return const Absence.deleted();
  }

  // ---------------------------------------------------------- Écriture

  Future<void> _put(
    _Calendar cal,
    String href,
    IcsTodo todo, {
    String? etag,
    bool create = false,
  }) async {
    final text = todo.build();
    final r = await _http.send(
      'PUT',
      Uri.parse(href),
      headers: {
        'Content-Type': 'text/calendar; charset=utf-8',
        if (create) 'If-None-Match': '*',
        if (!create && etag != null && etag.isNotEmpty) 'If-Match': etag,
      },
      body: utf8.encode(text),
    );
    if (r.status == 412) throw ServiceConflict();
    _http.check(r, unescapedTitle(todo));
    // Le serveur peut réécrire le fichier : sans ETag dans la réponse, il
    // est relu à la prochaine synchronisation.
    cal.todos[href] = [r.headers.value('etag') ?? '', text];
    cal.ctag = null;
  }

  static String unescapedTitle(IcsTodo t) =>
      IcsTodo.unescape(t.value('SUMMARY') ?? '');

  Future<void> _remove(String uid) async {
    final found = _locateTask(uid);
    if (found == null) return;
    final (cal, href, _) = found;
    final r = await _http.send('DELETE', Uri.parse(href));
    _http.check(r, tr('suppression'), ok: [404, 410]);
    cal.todos.remove(href);
    cal.ctag = null;
  }

  _Calendar _calendar(String? id) => _calendars[id] ?? _calendars[_default]!;

  String _newHref(_Calendar cal, String uid) =>
      Uri.parse(cal.href).resolve('${Uri.encodeComponent(uid)}.ics').toString();

  static void _fill(IcsTodo t, TaskData? before, TaskData after, DateTime now) {
    if (before?.title != after.title) {
      t.set('SUMMARY', IcsTodo.escape(after.title));
    }
    if (before?.body != after.body && (before != null || after.body != '')) {
      t.set(
        'DESCRIPTION',
        after.body.isEmpty ? null : IcsTodo.escape(after.body),
      );
    }
    if (before?.importance != after.importance) {
      t.setImportance(after.importance);
    }
    if (before?.due != after.due) t.setDue(after.due);
    if ((before?.done ?? false) != after.done || before == null) {
      t.setDone(after.done, now);
    }
  }

  Future<StepData> _createStep(
    _Calendar cal,
    String parent,
    StepData s,
    DateTime now,
  ) async {
    final uid = s.local ?? '$parent-${now.microsecondsSinceEpoch}';
    final t = IcsTodo.create(uid, now)
      ..set('SUMMARY', IcsTodo.escape(s.title))
      ..setDone(s.done, now)
      ..setParent(parent);
    try {
      await _put(cal, _newHref(cal, uid), t, create: true);
    } on ServiceConflict {
      // Déjà créée par une synchronisation interrompue.
    }
    return s.copyWith(remote: uid);
  }

  @override
  Future<RemoteTask> create(String localId, TaskData data) async {
    final now = DateTime.now();
    final cal = _calendar(data.list);
    final t = IcsTodo.create(localId, now);
    _fill(t, null, data, now);
    try {
      await _put(cal, _newHref(cal, localId), t, create: true);
    } on ServiceConflict {
      // Déjà créée (synchronisation interrompue, autre appareil).
    }
    final steps = [
      for (final s in data.steps) await _createStep(cal, localId, s, now),
    ];
    return RemoteTask(
      id: localId,
      updatedAt: now,
      data: data.copyWith(list: cal.href, steps: steps),
    );
  }

  /// Relit une tâche modifiée entre-temps par un autre logiciel.
  Future<List<String>?> _reload(_Calendar cal, String href) async {
    final r = await _http.send('GET', Uri.parse(href));
    if (r.status == 404 || r.status == 410) return null;
    _http.check(r, cal.name);
    return cal.todos[href] = [r.headers.value('etag') ?? '', r.text];
  }

  Future<IcsTodo?> _edit(String uid, void Function(IcsTodo) change) async {
    final found = _locateTask(uid);
    if (found == null) return null;
    final (cal, href, stored) = found;
    List<String>? cur = stored;
    for (var i = 0; ; i++) {
      final t = IcsTodo.parse(cur![1])!;
      change(t);
      try {
        await _put(cal, href, t, etag: cur[0]);
        return t;
      } on ServiceConflict {
        // Autre version sur le serveur : la modification est refaite dessus.
        if (i >= 2) rethrow;
        cur = await _reload(cal, href);
        if (cur == null) return null;
      }
    }
  }

  @override
  Future<RemoteTask> update(
    String remoteId,
    TaskData before,
    TaskData after,
  ) async {
    final now = DateTime.now();
    // Autre calendrier : la tâche et ses étapes y sont recopiées, puis
    // retirées de l'ancien.
    final target = _calendar(after.list);
    if (target.href != _calendar(before.list).href) {
      for (final uid in [remoteId, for (final s in before.steps) ?s.remote]) {
        final found = _locateTask(uid);
        if (found == null || found.$1.href == target.href) continue;
        final (cal, href, stored) = found;
        // Certains serveurs refusent deux tâches de même UID : l'ancienne
        // est retirée d'abord, et remise si la copie échoue.
        final r = await _http.send('DELETE', Uri.parse(href));
        _http.check(r, tr('suppression'), ok: [404, 410]);
        cal.todos.remove(href);
        cal.ctag = null;
        final t = IcsTodo.parse(stored[1])!;
        try {
          await _put(target, _newHref(target, uid), t, create: true);
        } catch (_) {
          await _put(cal, href, t);
          rethrow;
        }
      }
    }
    IcsTodo? written;
    final onlySteps =
        before.title == after.title &&
        before.body == after.body &&
        before.due == after.due &&
        before.importance == after.importance &&
        before.done == after.done;
    if (!onlySteps) {
      written = await _edit(remoteId, (t) {
        _fill(t, before, after, now);
        t.touch(now);
      });
    }
    final cal = _locateTask(remoteId)?.$1 ?? target;
    final old = {for (final s in before.steps) s.remote: s};
    final steps = <StepData>[];
    for (final s in after.steps) {
      final was = old.remove(s.remote);
      if (s.remote == null || was == null) {
        steps.add(await _createStep(cal, remoteId, s, now));
        continue;
      }
      if (was.title != s.title || was.done != s.done) {
        await _edit(s.remote!, (t) {
          if (was.title != s.title) {
            t.set('SUMMARY', IcsTodo.escape(s.title));
          }
          if (was.done != s.done) t.setDone(s.done, now);
          t.touch(now);
        });
      }
      steps.add(s);
    }
    for (final uid in old.keys.whereType<String>()) {
      await _remove(uid);
    }
    final data = written?.data(cal.href) ?? after.copyWith(list: cal.href);
    return RemoteTask(
      id: remoteId,
      updatedAt: now,
      data: data.copyWith(steps: steps),
    );
  }

  @override
  Future<void> delete(String remoteId) async {
    // Les sous-tâches partent avec leur tâche, à tous les niveaux.
    final children = <String, List<String>>{};
    for (final c in _calendars.values) {
      for (final v in c.todos.values) {
        final t = IcsTodo.parse(v[1]);
        final p = t?.parent;
        if (t != null && p != null) {
          children.putIfAbsent(p, () => []).add(t.uid);
        }
      }
    }
    final doomed = <String>{};
    void visit(String uid) {
      if (doomed.add(uid)) children[uid]?.forEach(visit);
    }

    visit(remoteId);
    for (final uid in doomed.toList().reversed) {
      await _remove(uid);
    }
  }

  @override
  Future<RemoteList?> createList(String name) async {
    final home = _home;
    if (home == null) return null;
    final slug = 'taches-${DateTime.now().microsecondsSinceEpoch}';
    final url = home.resolve('$slug/');
    final r = await _xml(
      'MKCALENDAR',
      url,
      '<c:mkcalendar xmlns:d="DAV:" xmlns:c="$_cal"><d:set><d:prop>'
          '<d:displayname>${_escape(name)}</d:displayname>'
          '<c:supported-calendar-component-set><c:comp name="VTODO"/>'
          '</c:supported-calendar-component-set>'
          '</d:prop></d:set></c:mkcalendar>',
    );
    // Création de calendrier refusée ou inconnue de ce serveur.
    if (!r.ok) return null;
    final key = url.toString();
    _calendars[key] = _Calendar(key, name);
    return RemoteList(id: key, name: name);
  }

  @override
  Future<void> renameList(String id, String name) async {
    final r = await _xml(
      'PROPPATCH',
      Uri.parse(id),
      '<d:propertyupdate xmlns:d="DAV:"><d:set><d:prop><d:displayname>'
          '${_escape(name)}</d:displayname></d:prop></d:set>'
          '</d:propertyupdate>',
    );
    _http.check(r, name);
    _calendars[id]?.name = name;
  }

  @override
  void close() => _http.close();
}

class _Calendar {
  _Calendar(this.href, this.name);
  final String href;
  String name;
  String? ctag;
  String? nextCtag;
  final todos = <String, List<String>>{};
}

/// La tâche a changé sur le service depuis sa lecture.
class ServiceConflict extends StorageException {
  ServiceConflict() : super(tr('Tâche modifiée ailleurs au même moment.'));
}
