import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/schermate/bolla.dart';

String piatto(InlineSpan s) => s.toPlainText();
List<TextSpan> foglie(InlineSpan s) {
  final out = <TextSpan>[];
  s.visitChildren((c) {
    if (c is TextSpan && c.text != null) out.add(c);
    return true;
  });
  return out;
}
TextStyle? stileDi(InlineSpan radice, String testo) {
  TextStyle? trovato;
  void giro(InlineSpan s, TextStyle? eredita) {
    if (s is! TextSpan) return;
    final st = eredita == null ? s.style : eredita.merge(s.style);
    if (s.text == testo) trovato = st;
    for (final c in s.children ?? const <InlineSpan>[]) giro(c, st);
  }
  giro(radice, null);
  return trovato;
}

void main() {
  const base = TextStyle(fontSize: 16);
  test('niente asterischi: grassetto, corsivo, titoli ed elenchi', () {
    final t = testoFormattato('# Ricetta\nUsa **farina** e *acqua*.\n* uova\n- sale\n---\nCosto 2*3 = 6', base);
    final s = piatto(t);
    expect(s, isNot(contains('**')));
    expect(s, isNot(contains('# ')));
    expect(s, contains('Ricetta'));
    expect(s, contains('• uova'));
    expect(s, contains('• sale'));
    expect(s, contains('2*3 = 6'), reason: 'un asterisco da solo resta');
    expect(stileDi(t, 'farina')!.fontWeight, FontWeight.w700);
    expect(stileDi(t, 'acqua')!.fontStyle, FontStyle.italic);
    expect(stileDi(t, 'Ricetta')!.fontWeight, FontWeight.w700);
    expect(foglie(t).map((f) => f.text).join(), s);
  });

  test('[n] diventa un tocco solo se la risposta ha fonti', () {
    final toccati = <int>[];
    final con = testoFormattato('Costa 18 euro [1] e apre alle 9 [2].', base, suFonte: toccati.add);
    final tocchi = foglie(con).where((s) => s.recognizer != null).toList();
    expect(tocchi.map((s) => s.text), ['[1]', '[2]']);
    (tocchi.first.recognizer as dynamic).onTap();
    expect(toccati, [1]);
    final senza = testoFormattato('Costa 18 euro [1].', base);
    expect(foglie(senza).any((s) => s.recognizer != null), isFalse);
    expect(piatto(senza), 'Costa 18 euro [1].');
  });

  test('il passo evidenzia le parole della domanda senza badare ad accenti e maiuscole', () {
    final r = passoEvidenziato('Il Biglietto è già COSTATO 18 euro.', ['biglietto', 'costa'], base);
    expect(piatto(r), 'Il Biglietto è già COSTATO 18 euro.');
    expect(stileDi(r, 'Biglietto')?.fontWeight, FontWeight.w800);
    expect(stileDi(r, 'COSTA')?.fontWeight, FontWeight.w800);
    expect(piatto(passoEvidenziato('niente', const [], base)), 'niente');
  });
}
