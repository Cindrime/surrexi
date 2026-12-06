import 'dart:typed_data';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../tema.dart';
import 'grafico.dart';

/// Un messaggio della chat.
class Msg {
  final bool io;
  final String testo;
  final String? nota;
  final bool pensa;
  /// Per le risposte di Surrexi: la domanda a cui rispondono (serve per correggerle).
  final String? domanda;
  /// Risposta che Surrexi sta ancora scrivendo (streaming).
  final bool inDiretta;
  /// Foto mandate con il messaggio (fino a 10 con Mira, solo per mostrarle).
  final List<Uint8List> foto;
  /// Millisecondi impiegati a rispondere (si vedono solo da admin).
  final int? ms;
  /// Millisecondi fino alla prima parola visibile (si vedono solo da admin).
  final int? msPrima;
  /// La risposta è stata fermata a metà.
  final bool fermata;
  /// Risposta di riserva (senza modello): si può riprovare.
  final bool riprova;
  /// Voto dato con i pollici: true su, false giù, null nessuno.
  bool? voto;
  /// Foto che il messaggio aveva quando è stato salvato (ma non più in memoria).
  final int fotoSalvate;
  final String? documento;
  List<int> partiPersonali;
  Msg(this.io, this.testo,
      {this.nota,
      this.pensa = false,
      this.domanda,
      this.inDiretta = false,
      this.foto = const [],
      this.ms,
      this.msPrima,
      this.fermata = false,
      this.riprova = false,
      this.voto,
      this.fotoSalvate = 0, this.partiPersonali = const [], this.documento});

  /// Messaggio di Surrexi con la nota giusta secondo da dove arriva la risposta.
  /// 2/12/2026: perché la risposta arriva dalla memoria o dalla piccola rete (pod spento,
  /// errori del server) lo vede solo l'admin; gli altri vedono solo la risposta.
  /// [ms] e [msPrima], se misurati dalla chat, contano dal tocco su Invia.
  factory Msg.daRisposta(Risposta r, String domanda, {bool admin = false, int? ms, int? msPrima}) {
    final perche = r.motivo == null ? '' : '${r.motivo} ';
    return Msg(false, r.testo,
        domanda: domanda,
        ms: r.fonte == Fonte.modello ? (ms ?? r.ms) : r.ms,
        msPrima: r.fonte == Fonte.modello ? msPrima : null,
        fermata: r.fermata,
        riprova: r.fonte != Fonte.modello,
        nota: switch (r.fonte) {
          Fonte.memoria => admin ? '📴 $perche\nIntanto ti dico ciò che ricordo:' : null,
          Fonte.rete => admin ? '📴 $perche\nIntanto una frase della mia piccola rete:' : null,
          Fonte.nessuna => null,
          Fonte.modello => r.fermata ? '⏹ risposta fermata' : null,
        });
  }

  MessaggioSalvato salvato() =>
      MessaggioSalvato(io, testo, partiPersonali:partiPersonali, domanda: domanda, ms: ms, msPrima: msPrima, foto: foto.isNotEmpty ? foto.length : fotoSalvate, documento: documento);

  static Msg daSalvato(MessaggioSalvato m) => Msg(m.io, m.testo, partiPersonali:m.partiPersonali, domanda: m.domanda, ms: m.ms, msPrima: m.msPrima, fotoSalvate: m.foto, documento: m.documento);
}

/// Riga dei tempi sotto la risposta: prima parola visibile e risposta completa,
/// entrambe dal tocco su Invia (misura chiesta in STATO.md).
String tempiRisposta(int ms, int? msPrima) {
  String s(int v) => '${(v / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';
  return msPrima == null ? '⏱ ${s(ms)}' : '⏱ prima parola ${s(msPrima)} · completa ${s(ms)}';
}

/// Pezzo di testo: normale o blocco di codice (tra ```), che ha il tasto copia.
class _Pezzo {
  final String testo;
  final bool codice;
  /// Linguaggio scritto dopo ``` («grafico» = dati da disegnare, vedi grafico.dart).
  final String lingua;
  /// Il blocco è chiuso dalle ``` finali (durante lo streaming può non esserlo ancora).
  final bool chiuso;
  const _Pezzo(this.testo, this.codice, [this.lingua = '', this.chiuso = true]);
}

List<_Pezzo> _pezzi(String t) {
  final out = <_Pezzo>[];
  final re = RegExp(r'```([a-zA-Z0-9_+-]*)\n?([\s\S]*?)(```|$)');
  var da = 0;
  for (final m in re.allMatches(t)) {
    if (m.start > da) out.add(_Pezzo(t.substring(da, m.start).trim(), false));
    out.add(_Pezzo((m.group(2) ?? '').trimRight(), true, (m.group(1) ?? '').toLowerCase(), m.group(3) == '```'));
    da = m.end;
  }
  if (da < t.length) out.add(_Pezzo(t.substring(da).trim(), false));
  return out.where((p) => p.testo.isNotEmpty).toList();
}

/// Markdown semplice delle risposte (6/12/2026): **grassetto**, *corsivo*, `codice`,
/// titoli con # ed elenchi con - o *. Prima gli asterischi comparivano così com'erano.
TextSpan testoFormattato(String testo, TextStyle base) {
  final righe = <InlineSpan>[];
  final linee = testo.split('\n');
  for (var n = 0; n < linee.length; n++) {
    var riga = linee[n];
    var stile = base;
    final titolo = RegExp(r'^\s{0,3}(#{1,6})\s+(.*)$').firstMatch(riga);
    if (titolo != null) {
      riga = titolo.group(2)!.replaceAll(RegExp(r'\s#+\s*$'), '');
      stile = base.copyWith(fontWeight: FontWeight.w700, fontSize: (base.fontSize ?? 16) * (titolo.group(1)!.length <= 2 ? 1.15 : 1.05));
    } else if (RegExp(r'^\s*([-*_])(\s*\1){2,}\s*$').hasMatch(riga)) {
      riga = '────────';
    } else {
      final elenco = RegExp(r'^(\s*)[-*+]\s+(.*)$').firstMatch(riga);
      if (elenco != null) riga = '${elenco.group(1)}• ${elenco.group(2)}';
    }
    righe.addAll(_inline(riga, stile));
    if (n < linee.length - 1) righe.add(const TextSpan(text: '\n'));
  }
  return TextSpan(style: base, children: righe);
}

List<InlineSpan> _inline(String riga, TextStyle stile) {
  final out = <InlineSpan>[];
  final re = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])|`([^`]+)`');
  var da = 0;
  for (final m in re.allMatches(riga)) {
    if (m.start > da) out.add(TextSpan(text: riga.substring(da, m.start)));
    if (m.group(1) != null || m.group(2) != null) {
      out.add(TextSpan(children: _inline(m.group(1) ?? m.group(2)!, stile.copyWith(fontWeight: FontWeight.w700)),
          style: stile.copyWith(fontWeight: FontWeight.w700)));
    } else if (m.group(3) != null) {
      out.add(TextSpan(text: m.group(3), style: stile.copyWith(fontStyle: FontStyle.italic)));
    } else {
      out.add(TextSpan(text: m.group(4), style: stile.copyWith(fontFamily: 'monospace')));
    }
    da = m.end;
  }
  if (da < riga.length) out.add(TextSpan(text: riga.substring(da)));
  return [TextSpan(style: stile, children: out)];
}

class Bolla extends StatelessWidget {
  final Msg msg;
  final VoidCallback? onTieniPremuto;
  /// Riga di azioni sotto la risposta (pollici, copia…), costruita dalla chat.
  final Widget? azioni;
  /// Tocca una foto del messaggio (per ingrandirla).
  final VoidCallback? onRipetiFoto;
  /// Fattore della dimensione del testo.
  final double scala;
  /// Mostra il tempo di risposta (solo admin).
  final bool mostraTempo;
  /// Tasto altoparlante sotto la risposta: legge solo questa (6/12/2026).
  final VoidCallback? onAscolta;
  /// Questa risposta si sta leggendo: il tasto diventa «ferma».
  final bool inLettura;
  const Bolla(this.msg,
      {super.key, this.onTieniPremuto, this.azioni, this.onRipetiFoto, this.scala = 1.0, this.mostraTempo = false,
      this.onAscolta, this.inLettura = false});

  Widget _testo(BuildContext context, Tinte t) {
    final x = msg;
    final stile = TextStyle(
        fontSize: 16 * scala,
        height: 1.45,
        fontStyle: x.pensa ? FontStyle.italic : FontStyle.normal,
        color: x.pensa ? t.testo3 : t.testo);
    if (x.pensa || x.io) return Text(x.testo, style: stile);
    if (!x.testo.contains('```')) return Text.rich(testoFormattato(x.testo, stile));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final p in _pezzi(x.testo))
        if (!p.codice)
          Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text.rich(testoFormattato(p.testo, stile)))
        else if (p.lingua == 'grafico' && DatiGrafico.leggi(p.testo) != null)
          GraficoRisposta(DatiGrafico.leggi(p.testo)!, scala: scala)
        else if (p.lingua == 'grafico' && (x.inDiretta || !p.chiuso))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('📊 Sto disegnando il grafico…', style: stile.copyWith(color: t.testo3, fontStyle: FontStyle.italic)),
          )
        else
          _BloccoCodice(p.testo, scala: scala),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final x = msg;
    final t = Tinte.di(context);
    final contenuto = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (x.foto.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final f in x.foto)
              // Tocca la foto per vederla a tutto schermo e ingrandirla.
              GestureDetector(
                onTap: () => apriFoto(context, f),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.memory(f,
                      width: x.foto.length == 1 ? 200 : 96,
                      height: x.foto.length == 1 ? null : 96,
                      fit: BoxFit.cover,
                      cacheWidth: 400),
                ),
              ),
          ]),
        ),
      if (x.foto.isEmpty && x.fotoSalvate > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text('🖼 ${x.fotoSalvate == 1 ? 'una foto' : '${x.fotoSalvate} foto'} (non salvata)',
              style: TextStyle(fontSize: 12, color: t.testo3)),
        ),
      if (x.nota != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(x.nota!, style: TextStyle(fontSize: 12.5 * scala, color: t.testo3)),
        ),
      _testo(context, t),
      if ((mostraTempo && x.ms != null) || (!x.io && onAscolta != null))
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (!x.io && onAscolta != null)
            IconButton(
              icon: Icon(inLettura ? Icons.stop_circle_outlined : Icons.volume_up_outlined, size: 18, color: inLettura ? kOro : t.testo3),
              tooltip: inLettura ? 'Ferma la lettura' : 'Ascolta questa risposta',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              onPressed: onAscolta,
            ),
          if (mostraTempo && x.ms != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(tempiRisposta(x.ms!, x.msPrima), style: TextStyle(fontSize: 11, color: t.testo3)),
            ),
        ]),
    ]);
    // Stile minimale: i tuoi messaggi in una bolla discreta a destra, le
    // risposte di Surrexi come semplice testo a tutta larghezza.
    if (x.io) {
      return Align(
        alignment: Alignment.centerRight,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            margin: const EdgeInsets.only(top: 8, bottom: 2),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .8),
            decoration: BoxDecoration(color: t.miaBolla, borderRadius: BorderRadius.circular(20)),
            child: contenuto,
          ),
          // Foto: «ripeti con foto» rimette le stesse foto pronte da mandare.
          if (x.foto.isNotEmpty && onRipetiFoto != null)
            TextButton.icon(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: t.testo3),
              onPressed: onRipetiFoto,
              icon: const Icon(Icons.replay, size: 15),
              label: const Text('Ripeti con foto', style: TextStyle(fontSize: 12)),
            ),
        ]),
      );
    }
    return GestureDetector(
      onLongPress: onTieniPremuto,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [contenuto, if (azioni != null) azioni!]),
      ),
    );
  }
}

class _BloccoCodice extends StatelessWidget {
  final String codice;
  final double scala;
  const _BloccoCodice(this.codice, {this.scala = 1.0});
  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      width: double.infinity,
      decoration: BoxDecoration(color: t.barra, borderRadius: BorderRadius.circular(10), border: Border.all(color: t.bordo)),
      child: Stack(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 12, 44, 12),
          child: Text(codice, style: TextStyle(fontFamily: 'Menlo', fontFamilyFallback: const ['Courier', 'monospace'], fontSize: 13.5 * scala, color: t.testo)),
        ),
        Positioned(
          right: 2,
          top: 2,
          child: IconButton(
            icon: Icon(Icons.copy_rounded, size: 17, color: t.testo3),
            tooltip: 'Copia',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: codice));
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copiato'), duration: Duration(seconds: 1)));
            },
          ),
        ),
      ]),
    );
  }
}

/// Foto a tutto schermo: si ingrandisce con due dita (o doppio tocco) e si chiude
/// con la X o trascinando verso il basso.
void apriFoto(BuildContext context, Uint8List dati) {
  Navigator.of(context).push(PageRouteBuilder(
    opaque: false,
    barrierColor: Colors.black,
    pageBuilder: (_, __, ___) => _FotoGrande(dati),
    transitionsBuilder: (_, a, __, figlio) => FadeTransition(opacity: a, child: figlio),
  ));
}

class _FotoGrande extends StatefulWidget {
  final Uint8List dati;
  const _FotoGrande(this.dati);
  @override
  State<_FotoGrande> createState() => _FotoGrandeState();
}

class _FotoGrandeState extends State<_FotoGrande> {
  final _ctl = TransformationController();
  double _giu = 0;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  bool get _ingrandita => _ctl.value.getMaxScaleOnAxis() > 1.01;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: (1 - _giu / 400).clamp(0.3, 1.0)),
      body: Stack(children: [
        GestureDetector(
          onDoubleTap: () => setState(() => _ctl.value = _ingrandita ? Matrix4.identity() : (Matrix4.identity()..scale(2.5))),
          onVerticalDragUpdate: _ingrandita ? null : (d) => setState(() => _giu = (_giu + d.delta.dy).clamp(0, 600)),
          onVerticalDragEnd: _ingrandita
              ? null
              : (_) {
                  if (_giu > 120) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() => _giu = 0);
                  }
                },
          child: Transform.translate(
            offset: Offset(0, _giu),
            child: InteractiveViewer(
              transformationController: _ctl,
              minScale: 1,
              maxScale: 6,
              onInteractionEnd: (_) => setState(() {}),
              child: Center(child: Image.memory(widget.dati, fit: BoxFit.contain)),
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: IconButton(
              icon: const Icon(Icons.close, color: Colors.white, size: 30),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ]),
    );
  }
}
