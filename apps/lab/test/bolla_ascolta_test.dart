import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/schermate/bolla.dart';

void main() {
  testWidgets('Ogni risposta ha il tasto «Ascolta questa risposta», che diventa «ferma»', (t) async {
    var tocchi = 0;
    Widget bolla(bool inLettura) => MaterialApp(
          home: Scaffold(
            body: Bolla(Msg(false, 'Ciao, sono Mira.', domanda: 'chi sei?'), onAscolta: () => tocchi++, inLettura: inLettura),
          ),
        );
    await t.pumpWidget(bolla(false));
    expect(find.byTooltip('Ascolta questa risposta'), findsOneWidget);
    await t.tap(find.byIcon(Icons.volume_up_outlined));
    expect(tocchi, 1);
    await t.pumpWidget(bolla(true));
    expect(find.byTooltip('Ferma la lettura'), findsOneWidget);
    // i messaggi dell'utente non hanno il tasto
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Bolla(Msg(true, 'ciao'), onAscolta: () {}))));
    expect(find.byIcon(Icons.volume_up_outlined), findsNothing);
  });
}
