/// Version destinée à Google Play, compilée avec
/// `--dart-define=PLAY_STORE=true` (voir docs/GOOGLE-PLAY.md).
///
/// Le même réglage choisit le manifeste Android
/// (android/app/build.gradle.kts). Sans lui : version diffusée sur GitHub.
const playStore = bool.fromEnvironment('PLAY_STORE');

/// Règles de confidentialité : Google Play exige un lien dans l'appli.
const privacyUrl =
    'https://github.com/Alfly-Alyx/taches-memos/blob/main/docs/CONFIDENTIALITE.md';
