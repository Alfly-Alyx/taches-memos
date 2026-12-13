import 'package:pdfrx/pdfrx.dart';

bool _initialized = false;

/// Initialisation de PDFium. Les tests la remplacent par la version Dart
/// pure (`pdfrxInitialize`), qui ne dépend pas des plugins Flutter.
Future<void> Function() pdfInitializer = pdfrxFlutterInitialize;

/// Ligne de texte d'une page PDF, avec sa position.
class PdfLine {
  PdfLine(this.text, {this.left = 0, this.top = 0, this.height = 0});

  final String text;

  /// Bord gauche du premier caractère visible (points PDF).
  final double left;

  /// Haut de la ligne (points PDF, l'origine est en bas de la page).
  final double top;

  /// Hauteur des caractères (taille de police approchée).
  final double height;
}

/// Extrait le texte d'un PDF, page après page, sur l'appareil (PDFium), en
/// gardant la mise en page utile à l'analyse :
/// - le retrait de chaque ligne (étapes et notes sous une tâche) ;
/// - les grands espaces verticaux (paragraphes) ;
/// - les en-têtes et pieds de page répétés (date d'impression, adresse,
///   numéro de page) sont retirés ;
/// - un mot coupé en fin de ligne (« pré-\nparer ») est recollé.
///
/// Le texte obtenu passe ensuite par le même analyseur qu'un texte collé.
/// Un PDF scanné (image sans texte) renvoie un texte vide : la
/// reconnaissance de caractères n'est pas prise en charge.
Future<String> extractPdfText(String path) async {
  if (!_initialized) {
    await pdfInitializer();
    _initialized = true;
  }
  final doc = await PdfDocument.openFile(path);
  try {
    final pages = <List<PdfLine>>[];
    for (final page in doc.pages) {
      final text = await page.loadStructuredText(ensureLoaded: true);
      pages.add(pdfLines(text.fullText, text.charRects));
    }
    return layoutPdfPages(pages);
  } finally {
    await doc.dispose();
  }
}

/// Découpe le texte d'une page en lignes positionnées.
List<PdfLine> pdfLines(String fullText, List<PdfRect> rects) {
  final result = <PdfLine>[];
  var start = 0;
  while (start <= fullText.length) {
    var end = fullText.indexOf('\n', start);
    if (end < 0) end = fullText.length;
    final raw = fullText.substring(start, end).replaceAll('\r', '');
    double? left;
    double top = 0;
    double height = 0;
    for (var i = start; i < end && i < rects.length; i++) {
      final ch = fullText[i];
      if (ch.trim().isEmpty) continue;
      final r = rects[i];
      if (r.isEmpty) continue;
      left ??= r.left;
      if (r.top > top) top = r.top;
      if (r.height > height) height = r.height;
    }
    if (raw.trim().isNotEmpty) {
      result.add(
        PdfLine(raw.trim(), left: left ?? 0, top: top, height: height),
      );
    }
    start = end + 1;
  }
  return result;
}

/// Assemble les pages en un texte : retrait (2 espaces par niveau),
/// lignes vides entre paragraphes, en-têtes et pieds de page retirés.
String layoutPdfPages(List<List<PdfLine>> pages) {
  final cleaned = _dropRunningHeaders(pages);
  final out = StringBuffer();
  for (final lines in cleaned) {
    if (lines.isEmpty) continue;
    final positioned = lines.where((l) => l.height > 0).toList();
    final minLeft = positioned.isEmpty
        ? 0.0
        : positioned.map((l) => l.left).reduce((a, b) => a < b ? a : b);
    final heights = positioned.map((l) => l.height).toList()..sort();
    final median = heights.isEmpty ? 0.0 : heights[heights.length ~/ 2];
    PdfLine? prev;
    for (final l in lines) {
      if (prev != null && median > 0 && l.height > 0 && prev.height > 0) {
        final gap = prev.top - prev.height - l.top;
        // Un écart de plus d'une ligne : nouveau paragraphe.
        if (gap > median * 1.4) out.write('\n');
      }
      final step = median > 0 ? median * 1.2 : 12;
      final level = l.height > 0
          ? ((l.left - minLeft) / step).round().clamp(0, 6)
          : 0;
      out.write('${'  ' * level}${l.text}\n');
      prev = l;
    }
  }
  return _joinHyphenated(out.toString()).trim();
}

/// Retire les lignes qui reviennent en haut ou en bas de plusieurs pages
/// (aux chiffres près : « Page 1 sur 3 », date d'impression).
List<List<PdfLine>> _dropRunningHeaders(List<List<PdfLine>> pages) {
  if (pages.length < 2) {
    return [
      for (final p in pages) p.where((l) => !_isPageNumber(l.text)).toList(),
    ];
  }
  // Seul le numéro de page change d'une page à l'autre (« 2/3 »,
  // « Page 2 sur 3 ») : le reste de la ligne doit être identique.
  String key(String s) => s
      .replaceAll(
        RegExp(
          r'(?:page\s*)?\d+\s*(?:/|sur|of)\s*\d+|page\s*\d+',
          caseSensitive: false,
        ),
        '#',
      )
      .trim()
      .toLowerCase();
  const edge = 3;
  final counts = <String, int>{};
  for (final p in pages) {
    final seen = <String>{};
    for (var i = 0; i < p.length; i++) {
      if (i >= edge && i < p.length - edge) continue;
      seen.add(key(p[i].text));
    }
    for (final k in seen) {
      counts[k] = (counts[k] ?? 0) + 1;
    }
  }
  final threshold = pages.length >= 3 ? (pages.length * 0.6).ceil() : 2;
  return [
    for (final p in pages)
      [
        for (var i = 0; i < p.length; i++)
          if (!((i < edge || i >= p.length - edge) &&
                  (counts[key(p[i].text)] ?? 0) >= threshold) &&
              !_isPageNumber(p[i].text))
            p[i],
      ],
  ];
}

bool _isPageNumber(String s) => RegExp(
  r'^(?:-\s*)?(?:page\s*)?\d{1,3}(?:\s*(?:/|sur|of)\s*\d{1,3})?(?:\s*-)?$',
  caseSensitive: false,
).hasMatch(s.trim());

/// « pré-\nparer » → « préparer » (mot coupé par la mise en page).
String _joinHyphenated(String s) => s.replaceAllMapped(
  RegExp(r'(\p{Ll})-\n[ ]*(\p{Ll})', unicode: true),
  (m) => '${m[1]}${m[2]}',
);
