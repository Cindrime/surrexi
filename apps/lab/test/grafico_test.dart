import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/schermate/bolla.dart';
import 'package:surrexi/schermate/grafico.dart';

// Risposta vera di Mira sul pod (6/12/2026) alla domanda sulle spese di novembre.
const risposta = 'Ecco il riepilogo delle tue spese di novembre.\n\n'
    '```grafico\n{"tipo":"torta","titolo":"Spese di novembre","etichette":["Affitto","Spesa","Bollette","Svago","Trasporti"],'
    '"serie":[{"nome":"Importo","valori":[650,320,140,90,60]}]}\n```';

void main() {
  test('Si riconosce la richiesta di un grafico', () {
    expect(Grafici.richiesto('Fammi un grafico delle spese'), isTrue);
    expect(Grafici.richiesto('un istogramma dei voti'), isTrue);
    expect(Grafici.richiesto('Com\'è il tempo a Roma?'), isFalse);
  });

  test('Dati del grafico: tipo, valori mancanti e JSON non valido', () {
    final d = DatiGrafico.leggi('{"tipo":"bar","etichette":["a","b","c"],"serie":[{"nome":"x","valori":[1,"2,5"]}]}')!;
    expect(d.tipo, 'barre');
    expect(d.serie.single.valori, [1, 2.5, 0]);
    expect(DatiGrafico.leggi('{"tipo":"torta","etichette":["a"],"serie":[{"valori":[0]}]}'), isNull);
    expect(DatiGrafico.leggi('{"tipo":'), isNull);
  });

  test('La voce non legge il blocco del grafico, anche a metà streaming', () {
    expect(Grafici.senza(risposta).trim(), 'Ecco il riepilogo delle tue spese di novembre.');
    expect(Grafici.senza('Ecco.\n```grafico\n{"tipo":"ba').trim(), 'Ecco.');
    expect(Grafici.senza('niente'), 'niente');
  });

  testWidgets('La bolla disegna il grafico al posto del JSON', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Bolla(Msg(false, risposta, domanda: 'spese'))))));
    expect(find.byType(GraficoRisposta), findsOneWidget);
    expect(find.text('Spese di novembre'), findsOneWidget);
    expect(find.text('Affitto · 650'), findsOneWidget);
    expect(find.textContaining('"tipo"'), findsNothing);
    // durante lo streaming il JSON a metà non si vede
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Bolla(Msg(false, 'Ecco.\n```grafico\n{"tipo":"ba', inDiretta: true)))));
    expect(find.text('📊 Sto disegnando il grafico…'), findsOneWidget);
    // barre e linee si disegnano senza errori
    for (final tipo in ['barre', 'linee']) {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Bolla(Msg(false,
          '```grafico\n{"tipo":"$tipo","titolo":"T","etichette":["gen","feb","mar"],"serie":[{"nome":"2025","valori":[3,-1,4]},{"nome":"2026","valori":[2,5,1]}]}\n```')))));
      expect(find.byType(GraficoRisposta), findsOneWidget);
      expect(t.takeException(), isNull);
    }
  });

  test('Mira ricontrolla il grafico che ha scritto', () {
    expect(Grafici.controlla('Nessun grafico qui'), isNull);
    expect(Grafici.controlla(risposta), 'Grafico ricontrollato: 5 voci, ogni valore è un numero e le parti tornano.');
    final storto = Grafici.controlla('```grafico\n{"tipo":"barre","etichette":["a","b","c"],"serie":[{"nome":"x","valori":[1,"due"]}]}\n```')!;
    expect(storto, contains('la serie «x» ha 2 valori per 3 voci'));
    expect(storto, contains('1 valori che non sono numeri'));
    final perc = Grafici.controlla('```grafico\n{"tipo":"torta","titolo":"Quote %","etichette":["a","b"],"serie":[{"nome":"q","valori":[60,30]}]}\n```')!;
    expect(perc, contains('fanno 90,0 invece di 100'));
    expect(Grafici.controlla('```grafico\n{rotto\n```'), startsWith('Attenzione: i dati del grafico non sono validi'));
  });
}
