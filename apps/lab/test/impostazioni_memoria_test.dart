import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/schermate/memoria_personale.dart';
import 'package:surrexi_core/surrexi_core.dart';

void main() {
  testWidgets('Registro illeggibile: pagina accessibile e dati conservati',
      (tester) async {
    final archivio = ArchivioInMemoria();
    final memoria = MemoriaPersonale(archivio);
    await memoria.attivaMemoria(true);
    for (final raw in [
      '{',
      '[]',
      '{"voci":1}',
      '{"voci":[],"versione":"a"}',
      '{"voci":[{"tipo":"nome","id":"v1","valore":"Ada","revisione":"x"}]}'
    ]) {
      await archivio.scrivi('surrexi2-voci-personali', raw);
      await tester
          .pumpWidget(MaterialApp(home: PaginaMemoriaPersonale(memoria)));
      expect(find.textContaining('Impossibile leggere'), findsOneWidget);
      expect(await memoria.osserva('Mi chiamo Ada'), isNull);
      expect(memoria.pertinenti('Come mi chiamo?'), isEmpty);
      expect(archivio.leggi('surrexi2-voci-personali'), raw);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Interruttore, correzione, Annulla e cancellazione sul telefono',
      (tester) async {
    final memoria = MemoriaPersonale(ArchivioInMemoria());
    final pagina = MaterialApp(home: PaginaMemoriaPersonale(memoria));
    await tester.pumpWidget(pagina);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(memoria.attiva, isTrue);
    await memoria.osserva('Ho uno zio di nome Forest');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(pagina);
    await tester.tap(find.text('Ho uno zio di nome Forest'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Flavio');
    await tester.tap(find.text('Salva'));
    await tester.pumpAndSettle();
    expect(find.text('Ho uno zio di nome Flavio'), findsOneWidget);
    await tester.tap(find.text('Annulla'));
    await tester.pumpAndSettle();
    expect(find.text('Ho uno zio di nome Forest'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Ho uno zio di nome Forest'), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cancella voce'));
    await tester.pumpAndSettle();
    expect(find.text('Nessuna voce salvata'), findsOneWidget);
  });
}
