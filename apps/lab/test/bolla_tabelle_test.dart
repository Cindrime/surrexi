import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/schermate/bolla.dart';

Future<void> mostra(WidgetTester tester, String testo) => tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: Bolla(Msg(false, testo, domanda: 'q')))),
    ));

String testi(WidgetTester tester) =>
    tester.widgetList<RichText>(find.byType(RichText)).map((r) => r.text.toPlainText()).join('\n');

void main() {
  testWidgets('tabella Markdown: diventa una tabella vera, senza barre', (tester) async {
    await mostra(tester, 'Ecco il confronto:\n\n| Città | Abitanti | Note |\n|:---|---:|:--:|\n| **Roma** | 2,8 mln | capitale |\n| Milano | 1,4 mln | `MI` |\n\nFine.');
    expect(find.byType(Table), findsOneWidget);
    final tabella = tester.widget<Table>(find.byType(Table));
    expect(tabella.children, hasLength(3), reason: 'intestazione + 2 righe');
    final s = testi(tester);
    expect(s, contains('Ecco il confronto:'));
    expect(s, contains('Città'));
    expect(s, contains('Roma'));
    expect(s, contains('capitale'));
    expect(s, contains('Fine.'));
    expect(s, isNot(contains('|')));
    expect(s, isNot(contains('---')));
    expect(s, isNot(contains('**')));
    // Allineamento dalle colonne «---:».
    final abitanti = tester.widgetList<RichText>(find.byType(RichText)).firstWhere((r) => r.text.toPlainText() == '2,8 mln');
    expect(abitanti.textAlign, TextAlign.right);
    expect(tester.takeException(), isNull);
  });

  testWidgets('righe corte o mancanti vengono completate; \\| resta una barra', (tester) async {
    await mostra(tester, '| A | B | C |\n| --- | --- | --- |\n| 1 |\n| x \\| y | 2 | 3 | 4 |');
    final tabella = tester.widget<Table>(find.byType(Table));
    expect(tabella.children.every((r) => r.children.length == 3), isTrue);
    expect(testi(tester), contains('x | y'));
  });

  testWidgets('mentre arriva (senza riga di separazione) resta testo; codice e tabella insieme', (tester) async {
    await mostra(tester, '| A | B |\n| 1 | 2');
    expect(find.byType(Table), findsNothing);
    await mostra(tester, '```dart\nvar a = 1 | 2;\n```\n| A | B |\n|---|---|\n| 1 | 2 |');
    expect(find.byType(Table), findsOneWidget);
    expect(testi(tester), contains('var a = 1 | 2;'));
  });

  testWidgets('una riga con | senza separazione o un --- da solo non diventano tabelle', (tester) async {
    await mostra(tester, 'Scegli A | B\n---\nAltro testo');
    expect(find.byType(Table), findsNothing);
    await mostra(tester, 'Testo con a | b qualunque.');
    expect(find.byType(Table), findsNothing);
  });

  testWidgets('tabella larga: si scorre di lato senza errori di layout', (tester) async {
    final intest = List.generate(9, (i) => 'Colonna numero $i').join(' | ');
    final sep = List.filled(9, '---').join('|');
    final riga = List.generate(9, (i) => 'valore piuttosto lungo $i').join(' | ');
    await mostra(tester, '| $intest |\n|$sep|\n| $riga |');
    expect(find.byType(Table), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
