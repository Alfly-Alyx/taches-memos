import 'package:pdfrx/pdfrx.dart';

bool _initialized = false;

/// Initialisation de PDFium. Les tests la remplacent par la version Dart
/// pure (`pdfrxInitialize`), qui ne dépend pas des plugins Flutter.
Future<void> Function() pdfInitializer = pdfrxFlutterInitialize;

/// Extrait le texte d'un PDF, page après page, sur l'appareil (PDFium).
///
/// Le texte obtenu passe ensuite par le même analyseur qu'un texte collé.
/// Un PDF scanné (image sans texte) renvoie un texte vide : la
/// reconnaissance de caractères n'est pas encore prise en charge.
Future<String> extractPdfText(String path) async {
  if (!_initialized) {
    await pdfInitializer();
    _initialized = true;
  }
  final doc = await PdfDocument.openFile(path);
  try {
    final pages = <String>[];
    for (final page in doc.pages) {
      final text = await page.loadSearchText(ensureLoaded: true);
      if (text != null && text.trim().isNotEmpty) pages.add(text.trim());
    }
    return pages.join('\n\n');
  } finally {
    await doc.dispose();
  }
}
