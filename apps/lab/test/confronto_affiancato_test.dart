import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/schermate/confronto_affiancato.dart';
import 'package:surrexi/servizi/confronto_affiancato.dart';
import 'package:surrexi_core/surrexi_core.dart';

void main() {
  test('acceso di default, si spegne', () async {
    final a = ArchivioInMemoria();
    expect(ConfrontoAffiancato.attivo(a), isTrue);
    await a.scrivi(ConfrontoAffiancato.kAttivo, '0');
    expect(ConfrontoAffiancato.attivo(a), isFalse);
  });

  test('raccoglie file in attesa, documento, risposte, foto e fonti senza doppioni', () {
    final foto = Uint8List.fromList([1, 2, 3]);
    final o = ConfrontoAffiancato.raccogli(
      messaggi: [
        (io: true, testo: 'Guarda questa', foto: [foto], fonti: const <FonteWeb>[]),
        (io: false, testo: 'Prima risposta', foto: const <Uint8List>[], fonti: const [
          FonteWeb('Pagina', 'https://esempio.it/a', passo: 'Il passo usato'),
          FonteWeb('Pagina doppia', 'https://esempio.it/a', passo: 'altro'),
          FonteWeb('Senza passo', 'https://esempio.it/b'),
        ]),
        (io: false, testo: 'Seconda risposta', foto: const <Uint8List>[], fonti: const <FonteWeb>[]),
      ],
      fileInAttesa: [(nome: 'contratto.pdf', testo: 'Testo del contratto')],
      documento: (nome: 'contratto.pdf', testo: 'Testo del contratto'),
    );
    final titoli = o.map((x) => x.titolo).toList();
    expect(titoli.first, '📎 contratto.pdf');
    expect(titoli.where((t) => t.contains('contratto')).length, 1);
    expect(titoli[1], startsWith('Risposta di Mira: Seconda'));
    expect(titoli, contains('Fonte: Pagina'));
    expect(titoli.where((t) => t.startsWith('Fonte')).length, 1);
    expect(o.last.foto, isTrue);
  });

  test('il testo per Mira chiama A e B, taglia i testi lunghi e numera le foto', () {
    final a = OggettoConfronto('Offerta 1', testo: 'x' * 6000);
    final b = OggettoConfronto('Foto 2', immagine: Uint8List(1));
    final r = RichiestaConfronto(a, b, 'Quale costa meno?');
    final t = r.perModello;
    expect(t, contains('A) Offerta 1'));
    expect(t, contains('B) Foto 2'));
    expect(t, contains('(è la foto allegata numero 1)'));
    expect(t, contains('[… testo tagliato]'));
    expect(t, contains('Richiesta: Quale costa meno?'));
    expect(t.length, lessThan(5000));
    expect(r.foto.length, 1);
    expect(r.visibile, startsWith('🔀 Offerta 1 ↔ Foto 2'));
    expect(ConfrontoAffiancato.perModello('', a, b), contains(ConfrontoAffiancato.domandaPredefinita));
  });

  testWidgets('la schermata mostra A e B, scambia e restituisce la richiesta', (t) async {
    RichiestaConfronto? esito;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => esito = await Navigator.of(c).push<RichiestaConfronto>(MaterialPageRoute(
              builder: (_) => const SchermataConfronto(oggetti: [
                    OggettoConfronto('Prima', testo: 'uno'),
                    OggettoConfronto('Seconda', testo: 'due'),
                  ]))),
          child: const Text('apri'),
        ),
      ),
    ));
    await t.tap(find.text('apri'));
    await t.pumpAndSettle();
    expect(find.text('Prima'), findsOneWidget);
    expect(find.text('Seconda'), findsOneWidget);
    await t.tap(find.byTooltip('Scambia A e B'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'differenze?');
    await t.tap(find.text('Chiedi a Mira'));
    await t.pumpAndSettle();
    expect(esito?.a.titolo, 'Seconda');
    expect(esito?.b.titolo, 'Prima');
    expect(esito?.domanda, 'differenze?');
  });
}
