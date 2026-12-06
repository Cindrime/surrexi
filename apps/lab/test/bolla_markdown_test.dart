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
}
