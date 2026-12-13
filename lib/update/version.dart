/// Version de l'application (x.y.z).
///
/// Les versions publiées sont compilées avec
/// `--dart-define=APP_VERSION=<version de l'étiquette>` (voir
/// .github/workflows/build.yml) ; sinon, celle de pubspec.yaml (un test
/// vérifie qu'elles concordent).
const appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '0.2.13',
);

/// Dépôt GitHub dont les publications (releases) servent aux mises à jour.
const updateRepository = 'Alfly-Alyx/taches-memos';

/// Partie numérique d'une version (« v0.2.1-test » → [0, 2, 1]), ou null.
List<int>? parseVersion(String v) {
  final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(v.trim());
  if (m == null) return null;
  return [for (var i = 1; i <= 3; i++) int.parse(m[i]!)];
}

/// Vrai si [candidate] est plus récente que [current] (partie numérique).
bool isNewer(String candidate, String current) {
  final a = parseVersion(candidate), b = parseVersion(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}
