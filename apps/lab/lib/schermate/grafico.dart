import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../tema.dart';

/// Grafici nella risposta (6/12/2026): quando si chiede un grafico, Mira aggiunge
/// alla risposta un blocco ```grafico con i dati in JSON e l'app lo disegna
/// dentro la bolla. Nessun pacchetto in più: barre, linee e torta con un CustomPainter.
abstract final class Grafici {
  static final _richiesta = RegExp(r'\b(?:grafic[oi]|diagramm[ai]|istogramm[ai]|torta|chart|graph)\b', caseSensitive: false);

  /// La domanda chiede un grafico?
  static bool richiesto(String domanda) => _richiesta.hasMatch(domanda);

  /// Si aggiunge alla domanda mandata al modello (non a quella mostrata in chat).
  static const istruzione =
      '\n\n[Formato: se rispondi con dei dati numerici, aggiungi alla fine un solo blocco ```grafico con un JSON '
      '{"tipo":"barre|linee|torta","titolo":"...","etichette":["..."],"serie":[{"nome":"...","valori":[numeri]}]}. '
      'Usa "torta" per le parti di un totale, "linee" per l\'andamento nel tempo, altrimenti "barre". '
      'Al massimo 3 serie e 24 etichette; i valori sono numeri semplici, senza unità. '
      'L\'app disegna il grafico: non scrivere codice per disegnarlo e non descrivere il JSON.]';

  static final _blocco = RegExp(r'```grafico[^\n]*\n?[\s\S]*?(?:```|$)');

  /// Il testo senza i blocchi del grafico (per la voce): anche un blocco ancora
  /// aperto durante lo streaming viene tolto fino alla fine.
  static String senza(String testo) => testo.contains('```grafico') ? testo.replaceAll(_blocco, '') : testo;

  static final _bloccoChiuso = RegExp(r'```grafico[^\n]*\n([\s\S]*?)```');

  /// Mira ricontrolla il grafico che ha scritto (15/12/2026): una voce per ogni etichetta,
  /// solo numeri, torta senza parti negative e percentuali che fanno 100.
  /// null se nella risposta non c'è un grafico.
  static String? controlla(String testo) {
    final m = _bloccoChiuso.firstMatch(testo);
    if (m == null) return null;
    final difetti = <String>[];
    Map? j;
    try {
      final v = jsonDecode(m.group(1)!.trim());
      if (v is Map) j = v;
    } catch (_) {}
    final dati = DatiGrafico.leggi(m.group(1)!);
    if (j == null || dati == null) return 'Attenzione: i dati del grafico non sono validi, quindi non si può disegnare. Chiedimelo di nuovo.';
    final etichette = (j['etichette'] as List?)?.length ?? 0;
    for (final s in (j['serie'] as List? ?? const []).whereType<Map>().take(3)) {
      final nome = '${s['nome'] ?? ''}'.trim();
      final chi = nome.isEmpty ? 'una serie' : 'la serie «$nome»';
      final valori = s['valori'] is List ? s['valori'] as List : const [];
      if (valori.length != etichette) difetti.add('$chi ha ${valori.length} valori per $etichette voci');
      final nonNumeri = valori.where((v) => v is! num && double.tryParse('$v'.replaceAll(',', '.')) == null).length;
      if (nonNumeri > 0) difetti.add('$chi ha $nonNumeri valori che non sono numeri');
    }
    if (dati.tipo == 'torta') {
      final valori = dati.serie.first.valori;
      if (valori.any((v) => v < 0)) difetti.add('la torta ha parti negative');
      final somma = valori.fold<double>(0, (a, b) => a + b);
      if ('${dati.titolo} ${dati.serie.first.nome}'.contains('%') && (somma - 100).abs() > 1.5) {
        difetti.add('le percentuali fanno ${somma.toStringAsFixed(1).replaceAll('.', ',')} invece di 100');
      }
    }
    if (difetti.isNotEmpty) return 'Attenzione, nel grafico: ${difetti.take(3).join('; ')}.';
    final serie = dati.serie.length;
    return 'Grafico ricontrollato: ${dati.etichette.length} voci${serie > 1 ? ' e $serie serie' : ''}, ogni valore è un numero'
        '${dati.tipo == 'torta' ? ' e le parti tornano' : ''}.';
  }
}

class DatiGrafico {
  final String tipo;
  final String titolo;
  final List<String> etichette;
  final List<({String nome, List<double> valori})> serie;
  const DatiGrafico(this.tipo, this.titolo, this.etichette, this.serie);

  /// null se il JSON non è valido o non ci sono dati da disegnare.
  static DatiGrafico? leggi(String json) {
    try {
      final j = jsonDecode(json.trim());
      if (j is! Map) return null;
      final etichette = [for (final e in (j['etichette'] as List? ?? const []).take(24)) '$e'];
      if (etichette.isEmpty) return null;
      final serie = <({String nome, List<double> valori})>[];
      for (final s in (j['serie'] as List? ?? const []).take(3)) {
        if (s is! Map) continue;
        final valori = [
          for (var i = 0; i < etichette.length; i++)
            (() {
              final v = (s['valori'] as List?)?.elementAtOrNull(i);
              final d = v is num ? v.toDouble() : double.tryParse('$v'.replaceAll(',', '.')) ?? 0;
              return d.isFinite ? d : 0.0;
            })(),
        ];
        serie.add((nome: '${s['nome'] ?? ''}', valori: valori));
      }
      if (serie.isEmpty) return null;
      final tipo = switch ('${j['tipo']}'.toLowerCase()) { 'torta' || 'pie' => 'torta', 'linee' || 'linea' || 'line' => 'linee', _ => 'barre' };
      if (tipo == 'torta' && serie.first.valori.every((v) => v <= 0)) return null;
      return DatiGrafico(tipo, '${j['titolo'] ?? ''}', etichette, serie);
    } catch (_) {
      return null;
    }
  }
}

const _colori = [Color(0xFF8B7CF6), Color(0xFFE9A23B), Color(0xFF3BB4A0), Color(0xFFE5677D), Color(0xFF5B9BE6), Color(0xFF9CC24A)];

String _numero(double v) {
  final a = v.abs();
  String c(double x) => (x == x.roundToDouble() ? x.toStringAsFixed(0) : x.toStringAsFixed(1)).replaceAll('.', ',');
  if (a >= 1e9) return '${c(v / 1e9)} mld';
  if (a >= 1e6) return '${c(v / 1e6)} mln';
  if (a >= 1e4) return '${c(v / 1e3)}k';
  return c(v);
}

class GraficoRisposta extends StatelessWidget {
  final DatiGrafico dati;
  final double scala;
  const GraficoRisposta(this.dati, {super.key, this.scala = 1.0});

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    final d = dati;
    final torta = d.tipo == 'torta';
    final voci = torta
        ? [for (var i = 0; i < d.etichette.length; i++) (d.etichette[i], _colori[i % _colori.length])]
        : [for (var i = 0; i < d.serie.length; i++) (d.serie[i].nome, _colori[i % _colori.length])];
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(color: t.barra, borderRadius: BorderRadius.circular(12), border: Border.all(color: t.bordo)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (d.titolo.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(d.titolo, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14 * scala, color: t.testo)),
          ),
        SizedBox(
          height: 200,
          width: double.infinity,
          child: CustomPaint(painter: _Pittore(d, t.testo3, t.bordo)),
        ),
        if (voci.length > 1 || torta)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 12, runSpacing: 4, children: [
              for (final (i, (nome, colore)) in voci.indexed)
                if (nome.isNotEmpty)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: colore, borderRadius: BorderRadius.circular(2))),
                    const SizedBox(width: 4),
                    Text(torta ? '$nome · ${_numero(d.serie.first.valori[i])}' : nome, style: TextStyle(fontSize: 12, color: t.testo2)),
                  ]),
            ]),
          ),
      ]),
    );
  }
}

class _Pittore extends CustomPainter {
  final DatiGrafico d;
  final Color testo;
  final Color griglia;
  _Pittore(this.d, this.testo, this.griglia);

  void _scrivi(Canvas c, String s, Offset o, {double max = 60, TextAlign allinea = TextAlign.center, double dim = 10}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: dim, color: testo)),
      textDirection: TextDirection.ltr,
      textAlign: allinea,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: max);
    final dx = switch (allinea) { TextAlign.center => o.dx - tp.width / 2, TextAlign.right => o.dx - tp.width, _ => o.dx };
    tp.paint(c, Offset(dx, o.dy));
  }

  @override
  void paint(Canvas c, Size s) {
    if (d.tipo == 'torta') return _torta(c, s);
    final tutti = [for (final x in d.serie) ...x.valori];
    final massimo = math.max(0.0, tutti.reduce(math.max));
    final minimo = math.min(0.0, tutti.reduce(math.min));
    final ampiezza = (massimo - minimo) == 0 ? 1.0 : massimo - minimo;
    const sinistra = 40.0, basso = 22.0;
    final area = Rect.fromLTRB(sinistra, 6, s.width - 4, s.height - basso);
    double y(double v) => area.bottom - (v - minimo) / ampiezza * area.height;
    final linea = Paint()
      ..color = griglia
      ..strokeWidth = 1;
    for (var k = 0; k <= 4; k++) {
      final v = minimo + ampiezza * k / 4;
      c.drawLine(Offset(area.left, y(v)), Offset(area.right, y(v)), linea);
      _scrivi(c, _numero(v), Offset(area.left - 4, y(v) - 6), allinea: TextAlign.right, max: sinistra - 4);
    }
    final n = d.etichette.length;
    final passo = area.width / n;
    final ogni = (n / (area.width / 46)).ceil().clamp(1, n); // etichette che non si sovrappongono
    for (var i = 0; i < n; i += ogni) {
      _scrivi(c, d.etichette[i], Offset(area.left + passo * (i + .5), area.bottom + 5), max: passo * ogni - 2);
    }
    if (d.tipo == 'linee') {
      for (final (k, serie) in d.serie.indexed) {
        final p = Paint()
          ..color = _colori[k % _colori.length]
          ..strokeWidth = 2.2
          ..style = PaintingStyle.stroke;
        final percorso = Path();
        for (var i = 0; i < n; i++) {
          final o = Offset(area.left + passo * (i + .5), y(serie.valori[i]));
          i == 0 ? percorso.moveTo(o.dx, o.dy) : percorso.lineTo(o.dx, o.dy);
          c.drawCircle(o, 2.6, Paint()..color = p.color);
        }
        c.drawPath(percorso, p);
      }
      return;
    }
    final gruppo = passo * .74;
    final barra = gruppo / d.serie.length;
    for (final (k, serie) in d.serie.indexed) {
      final p = Paint()..color = _colori[k % _colori.length];
      for (var i = 0; i < n; i++) {
        final x = area.left + passo * i + (passo - gruppo) / 2 + barra * k;
        final r = Rect.fromLTRB(x + .5, math.min(y(serie.valori[i]), y(0)), x + barra - .5, math.max(y(serie.valori[i]), y(0)));
        c.drawRRect(RRect.fromRectAndCorners(r, topLeft: const Radius.circular(2), topRight: const Radius.circular(2)), p);
        if (d.serie.length == 1 && n <= 8) _scrivi(c, _numero(serie.valori[i]), Offset(r.center.dx, r.top - 12), max: passo);
      }
    }
  }

  void _torta(Canvas c, Size s) {
    final valori = [for (final v in d.serie.first.valori) math.max(0.0, v)];
    final totale = valori.fold(0.0, (a, b) => a + b);
    if (totale <= 0) return;
    final raggio = math.min(s.width, s.height) / 2 - 4;
    final centro = Offset(s.width / 2, s.height / 2);
    var inizio = -math.pi / 2;
    for (final (i, v) in valori.indexed) {
      final angolo = v / totale * 2 * math.pi;
      c.drawArc(Rect.fromCircle(center: centro, radius: raggio), inizio, angolo, true, Paint()..color = _colori[i % _colori.length]);
      if (angolo > .35) {
        final m = inizio + angolo / 2;
        final o = centro + Offset(math.cos(m), math.sin(m)) * raggio * .64;
        final tp = TextPainter(
          text: TextSpan(text: '${(v / totale * 100).round()}%', style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w700)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(c, o - Offset(tp.width / 2, tp.height / 2));
      }
      inizio += angolo;
    }
  }

  @override
  bool shouldRepaint(_Pittore old) => old.d != d || old.testo != testo;
}
