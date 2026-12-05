import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/schermate/istanze_thunder.dart';

void main() {
  testWidgets(
      'Acquista solo al prezzo confermato e richiede conferma per l’istanza attiva',
      (t) async {
    final richieste = <Map<String, dynamic>>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: IstanzeThunder(
      stato: const {
        'configurato': true,
        'archivioDisponibile': true,
        'istanze': [
          {'numero': 0, 'id': 'abc', 'gpu': 'A6000', 'fase': 'attiva'}
        ]
      },
      leggi: (_) async => {
        'offerte': [
          {'gpu': 'a6000', 'nome': 'A6000', 'disco': 120, 'prezzoOra': 0.386}
        ]
      },
      invia: (url, body) async {
        richieste.add(body);
        return (200, <String, dynamic>{'ok': true});
      },
      aggiorna: () async {},
    ))));
    expect(t.widget<IconButton>(find.byType(IconButton)).onPressed, isNotNull);
    await t.tap(find.text('Acquista su Thunder Compute'));
    await t.pumpAndSettle();
    await t.tap(find.text('0.386 USD/h'));
    await t.pumpAndSettle();
    expect(richieste, isEmpty);
    await t.tap(find.text('Surrexi e Mira'));
    await t.pumpAndSettle();
    expect(richieste, isEmpty);
    await t.tap(find.text('Acquista'));
    await t.pumpAndSettle();
    expect(richieste.single, {'gpu': 'a6000', 'prezzoOra': 0.386, 'modelli': 'entrambe'});
  });
  testWidgets('Elimina solo dopo aver confermato l’identificativo esatto',
      (t) async {
    final richieste = <String>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: IstanzeThunder(
      stato: const {
        'configurato': true,
        'archivioDisponibile': true,
        'istanze': [
          {'numero': 1, 'id': 'uuid-test', 'gpu': 'A100', 'fase': 'inattiva'}
        ]
      },
      leggi: (_) async => {},
      invia: (url, body) async {
        richieste.add("${body['conferma']}");
        return (200, <String, dynamic>{'ok': true});
      },
      aggiorna: () async {},
    ))));
    await t.tap(find.byTooltip('Elimina istanza'));
    await t.pumpAndSettle();
    expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, 'Elimina'))
            .onPressed,
        isNull);
    await t.enterText(find.byType(TextField), 'uuid-test');
    await t.pumpAndSettle();
    await t.tap(find.text('Elimina'));
    await t.pumpAndSettle();
    expect(richieste, ['uuid-test']);
  });
}
