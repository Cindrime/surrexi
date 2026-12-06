import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/schermate/admin.dart';

void main() {
  testWidgets('i messaggi del pannello admin compaiono davanti al foglio', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (_) => pannelloConMessaggi(Builder(
                builder: (ctx) => Container(
                  height: 400,
                  color: Colors.black,
                  child: TextButton(
                    onPressed: () => ScaffoldMessenger.of(ctx)
                        .showSnackBar(const SnackBar(content: Text('Template mancante su Thunder'))),
                    child: const Text('Acquista'),
                  ),
                ),
              )),
            ),
            child: const Text('Apri pannello'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Apri pannello'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acquista'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    // Il messaggio appartiene al foglio, quindi è visibile e toccabile sopra di esso.
    expect(find.text('Template mancante su Thunder').hitTestable(), findsOneWidget);
    // Toccando fuori dal pannello si chiude ancora.
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.text('Acquista'), findsNothing);
  });
}
