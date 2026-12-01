import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:taches_memos/import/pdf_text.dart';
import 'package:taches_memos/import/text_import.dart';

void main() {
  setUpAll(() => pdfInitializer = pdfrxInitialize);

  test('extraction du texte d\'un PDF puis analyse', () async {
    final text = await extractPdfText('test/fixtures/todo.pdf');
    expect(text, contains('Finir le budget'));
    final r = parseImportText(text, DateTime(2026, 12, 1));
    expect(r.map((c) => c.title), [
      'Finir le budget',
      'Relire le contrat',
      'Envoyer la facture',
      'Appeler le garage',
    ]);
    expect(r[0].dueDate, '2026-12-15');
    expect(r[0].listName, 'Travail');
    expect(r[2].done, isTrue);
    expect(r[3].dueDate, '2026-12-02');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
