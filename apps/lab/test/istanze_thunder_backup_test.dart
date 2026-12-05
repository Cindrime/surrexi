import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/schermate/istanze_thunder.dart';

void main() {
  final quando = DateTime(2026, 12, 5, 21, 43);
  Map<String, dynamic> stato() => {
        'archivioDisponibile': true,
        'archivioProvider': 'huggingface',
        'configurato': true,
        'ultimoBackup': quando.toUtc().toIso8601String(),
        'intervalloBackup': 30,
        'surrexiSu': 'pod-a',
        'miraSu': 'thunder-b',
        'istanze': [
          {'id': 'u1', 'numero': 1, 'gpu': 'A6000', 'fase': 'preparazione'}
        ],
        'preparazione': 'u1',
        'puoAnnullarePreparazione': true,
      };

  testWidgets('ultimo backup con data e ora, intervallo, acquisto con modelli scelti', (tester) async {
    final inviati = <(String, Map<String, dynamic>)>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: IstanzeThunder(
      stato: {...stato(), 'preparazione': null},
      leggi: (_) async => {
        'offerte': [
          {'gpu': 'a6000', 'nome': 'A6000', 'disco': 120, 'prezzoOra': 0.35}
        ]
      },
      invia: (p, c) async {
        inviati.add((p, c));
        return (200, <String, dynamic>{'ok': true});
      },
      aggiorna: () async {},
    )))));
    expect(find.text('Ultimo backup eseguito: 05/12/2026 21:43'), findsOneWidget);
    expect(find.text('Surrexi è su pod-a'), findsOneWidget);
    expect(find.text('Mira è su thunder-b'), findsOneWidget);

    await tester.tap(find.text('Ogni 30 minuti'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ogni ora').last);
    await tester.pumpAndSettle();
    expect(inviati.last.$1, '/api/surrexi/istanze-backup');
    expect(inviati.last.$2, {'intervalloMin': 60});

    await tester.tap(find.text('Acquista su Thunder Compute'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solo Mira'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A6000'));
    await tester.pumpAndSettle();
    expect(find.textContaining('carica Mira'), findsOneWidget);
    await tester.tap(find.text('Acquista'));
    await tester.pumpAndSettle();
    expect(inviati.last.$1, '/api/surrexi/istanze-crea');
    expect(inviati.last.$2['modelli'], 'mira');
  });

  testWidgets('un’istanza in preparazione si annulla dal cestino', (tester) async {
    final inviati = <Map<String, dynamic>>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: IstanzeThunder(
      stato: stato(),
      leggi: (_) async => {},
      invia: (p, c) async {
        inviati.add(c);
        return (200, <String, dynamic>{'ok': true, 'annullata': true});
      },
      aggiorna: () async {},
    )))));
    await tester.tap(find.byTooltip('Elimina istanza'));
    await tester.pumpAndSettle();
    expect(find.text('Annullare Thunder #1?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'u1');
    await tester.pump();
    await tester.tap(find.text('Elimina'));
    await tester.pumpAndSettle();
    expect(inviati.single, {'id': 'u1', 'conferma': 'u1'});
    expect(find.text('Preparazione annullata e istanza chiusa.'), findsOneWidget);
  });

  testWidgets('la scelta di Surrexi o Mira compare anche se Thunder non dà GPU', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: IstanzeThunder(
      stato: {...stato(), 'preparazione': null},
      leggi: (_) async => {'errore': 'Su Thunder manca il template'},
      invia: (p, c) async => (200, <String, dynamic>{}),
      aggiorna: () async {},
    )))));
    await tester.tap(find.text('Acquista su Thunder Compute'));
    await tester.pumpAndSettle();
    expect(find.text('Cosa caricare sulla nuova macchina?'), findsOneWidget);
    await tester.tap(find.text('Surrexi e Mira'));
    await tester.pumpAndSettle();
    expect(find.text('Su Thunder manca il template'), findsOneWidget);
  });

  test('data e ora', () {
    expect(dataOra(null), 'mai');
    expect(dataOra(DateTime(2026, 1, 2, 3, 4).toUtc().toIso8601String()), '02/01/2026 03:04');
  });
}
