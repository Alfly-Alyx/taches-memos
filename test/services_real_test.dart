// Connecteurs CalDAV et Vikunja contre de vrais serveurs. Exemple :
//   CALDAV_TEST_URL=http://127.0.0.1:5232 CALDAV_TEST_USER=lea \
//   CALDAV_TEST_PASSWORD=secret flutter test test/services_real_test.dart
//   VIKUNJA_TEST_URL=http://127.0.0.1:3456 VIKUNJA_TEST_TOKEN=tk_…
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/services/caldav_service.dart';
import 'package:taches_memos/services/vikunja_service.dart';
import 'package:taches_memos/storage/storage_backend.dart';

import 'service_contract.dart';

void main() {
  setUpAll(() => HttpOverrides.global = null);
  final env = Platform.environment;

  final dav = env['CALDAV_TEST_URL'];
  CalDavService caldav({String? password}) => CalDavService(
    serverUrl: dav!,
    username: env['CALDAV_TEST_USER'] ?? '',
    password: password ?? env['CALDAV_TEST_PASSWORD'] ?? '',
  );
  final noDav = dav == null ? 'CALDAV_TEST_URL non défini' : null;
  serviceContract('CalDAV réel', caldav, skip: noDav);
  test('CalDAV réel : mot de passe refusé', () async {
    final s = caldav(password: 'faux');
    await expectLater(s.identify(), throwsA(isA<StorageException>()));
    s.close();
  }, skip: noDav);

  final vk = env['VIKUNJA_TEST_URL'];
  VikunjaService vikunja({String? token}) => VikunjaService(
    serverUrl: vk!,
    token: token ?? env['VIKUNJA_TEST_TOKEN'] ?? '',
  );
  final noVk = vk == null ? 'VIKUNJA_TEST_URL non défini' : null;
  serviceContract('Vikunja réel', vikunja, skip: noVk);
  test('Vikunja réel : jeton refusé', () async {
    final s = vikunja(token: 'tk_faux');
    await expectLater(s.identify(), throwsA(isA<StorageException>()));
    s.close();
  }, skip: noVk);
}
