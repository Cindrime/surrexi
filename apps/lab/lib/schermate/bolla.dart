import 'dart:typed_data';
import 'package:surrexi_core/surrexi_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../tema.dart';
import 'grafico.dart';
import 'video_chat.dart';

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
  /// Pagine web usate per la risposta: si vedono come link sotto la bolla.
  final List<FonteWeb> fonti;
  /// Ricordi che Mira ha usato per rispondere (voci, note, chat passate).
  final List<String> ricordi;
  List<int> partiPersonali;
  /// Domande di approfondimento proposte da Mira sotto la risposta (6/12/2026).
  List<String> seguito = const [];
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
      this.fotoSalvate = 0, this.partiPersonali = const [], this.documento, this.fonti = const [], this.ricordi = const []});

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
        fonti: r.fonti,
        ricordi: r.ricordi,
        nota: switch (r.fonte) {
          Fonte.memoria => admin ? '📴 $perche\nIntanto ti dico ciò che ricordo:' : null,
          Fonte.rete => admin ? '📴 $perche\nIntanto una frase della mia piccola rete:' : null,
          Fonte.nessuna => null,
          Fonte.modello => r.fermata ? '⏹ risposta fermata' : null,
        });
  }

  MessaggioSalvato salvato() =>
      MessaggioSalvato(io, testo, partiPersonali:partiPersonali, domanda: domanda, ms: ms, foto: foto.isNotEmpty ? foto.length : fotoSalvate, documento: documento, fonti: fonti, ricordi: ricordi, msPrima: msPrima);

  static Msg daSalvato(MessaggioSalvato m) => Msg(m.io, m.testo, partiPersonali:m.partiPersonali, domanda: m.domanda, ms: m.ms, fotoSalvate: m.foto, documento: m.documento, fonti: m.fonti, ricordi: m.ricordi, msPrima: m.msPrima);
}

/// Riga dei tempi sotto la risposta: prima parola visibile e risposta completa,
/// entrambe dal tocco su Invia (misura chiesta in STATO.md).
String tempiRisposta(int ms, int? msPrima) {
  String s(int v) => '${(v / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';
  return msPrima == null ? '⏱ ${s(ms)}' : '⏱ prima parola ${s(msPrima)} · completa ${s(ms)}';
}

/// Pezzo di testo: normale, blocco di codice (tra ```), che ha il tasto copia,
/// oppure tabella Markdown (6/12/2026).
class _Pezzo {
  final String testo;
  final bool codice;
  final TabellaMd? tabella;
  /// Linguaggio scritto dopo ``` («grafico» = dati da disegnare, vedi grafico.dart).
  final String lingua;
  /// Il blocco è chiuso dalle ``` finali (durante lo streaming può non esserlo ancora).
  final bool chiuso;
  const _Pezzo(this.testo, this.codice, {this.tabella, this.lingua = '', this.chiuso = true});
}

List<_Pezzo> _pezzi(String t) {
  final out = <_Pezzo>[];
  final re = RegExp(r'```([a-zA-Z0-9_+-]*)\n?([\s\S]*?)(```|$)');
  var da = 0;
  for (final m in re.allMatches(t)) {
    if (m.start > da) out.addAll(_conTabelle(t.substring(da, m.start)));
    out.add(_Pezzo((m.group(2) ?? '').trimRight(), true, lingua: (m.group(1) ?? '').toLowerCase(), chiuso: m.group(3) == '```'));
    da = m.end;
  }
  if (da < t.length) out.addAll(_conTabelle(t.substring(da)));
  return out.where((p) => p.tabella != null || p.testo.isNotEmpty).toList();
}

/// Tabella Markdown: intestazione, allineamento delle colonne e righe.
class TabellaMd {
  final List<String> intestazione;
  /// -1 sinistra, 0 centro, 1 destra.
  final List<int> allineamento;
  final List<List<String>> righe;
  const TabellaMd(this.intestazione, this.allineamento, this.righe);
}

final _separatoreTabella = RegExp(r'^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$');

/// Celle di una riga «| a | b |» (il \| scritto dal modello resta una barra).
List<String> _celle(String riga) {
  var r = riga.trim();
  if (r.startsWith('|')) r = r.substring(1);
  if (r.endsWith('|') && !r.endsWith(r'\|')) r = r.substring(0, r.length - 1);
  final out = <String>[];
  final b = StringBuffer();
  for (var i = 0; i < r.length; i++) {
    if (r[i] == r'\' && i + 1 < r.length && r[i + 1] == '|') {
      b.write('|');
      i++;
    } else if (r[i] == '|') {
      out.add(b.toString().trim());
      b.clear();
    } else {
      b.write(r[i]);
    }
  }
  out.add(b.toString().trim());
  return out;
}

/// Separa le tabelle Markdown dal resto del testo. Una tabella comincia con una
/// riga con «|» seguita dalla riga di separazione («|---|:--:|»); mentre la
/// risposta arriva, finché manca la separazione, resta testo normale.
List<_Pezzo> _conTabelle(String t) {
  if (!t.contains('|')) return [_Pezzo(t.trim(), false)];
  final linee = t.split('\n');
  final out = <_Pezzo>[];
  final testo = <String>[];
  void chiudi() {
    final s = testo.join('\n').trim();
    if (s.isNotEmpty) out.add(_Pezzo(s, false));
    testo.clear();
  }
  var i = 0;
  while (i < linee.length) {
    final riga = linee[i];
    if (riga.contains('|') && i + 1 < linee.length && _separatoreTabella.hasMatch(linee[i + 1]) && linee[i + 1].contains('-')) {
      final intestazione = _celle(riga);
      final sep = _celle(linee[i + 1]);
      if ((intestazione.length >= 2 && sep.length >= 2) || (riga.trim().startsWith('|') && linee[i + 1].contains('|'))) {
        final n = intestazione.length;
        final allineamento = [
          for (var j = 0; j < n; j++)
            if (j >= sep.length) -1
            else if (sep[j].startsWith(':') && sep[j].endsWith(':')) 0
            else if (sep[j].endsWith(':')) 1
            else -1,
        ];
        final righe = <List<String>>[];
        i += 2;
        while (i < linee.length && linee[i].contains('|') && linee[i].trim().isNotEmpty) {
          final c = _celle(linee[i]);
          righe.add([for (var j = 0; j < n; j++) j < c.length ? c[j] : '']);
          i++;
        }
        chiudi();
        out.add(_Pezzo('', false, tabella: TabellaMd(intestazione, allineamento, righe)));
        continue;
      }
    }
    testo.add(riga);
    i++;
  }
  chiudi();
  return out;
}

/// Markdown semplice delle risposte (6/12/2026): **grassetto**, *corsivo*, `codice`,
/// titoli con # ed elenchi con - o *. Prima gli asterischi comparivano così com'erano.
TextSpan testoFormattato(String testo, TextStyle base, {void Function(int n)? suFonte}) {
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
    righe.addAll(_inline(riga, stile, suFonte));
    if (n < linee.length - 1) righe.add(const TextSpan(text: '\n'));
  }
  return TextSpan(style: base, children: righe);
}

List<InlineSpan> _inline(String riga, TextStyle stile, [void Function(int n)? suFonte]) {
  final out = <InlineSpan>[];
  final re = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])|`([^`]+)`' + (suFonte != null ? r'|\[(\d{1,2})\]' : ''));
  var da = 0;
  for (final m in re.allMatches(riga)) {
    if (m.start > da) out.add(TextSpan(text: riga.substring(da, m.start)));
    if (m.group(1) != null || m.group(2) != null) {
      out.add(TextSpan(children: _inline(m.group(1) ?? m.group(2)!, stile.copyWith(fontWeight: FontWeight.w700), suFonte),
          style: stile.copyWith(fontWeight: FontWeight.w700)));
    } else if (m.group(3) != null) {
      out.add(TextSpan(text: m.group(3), style: stile.copyWith(fontStyle: FontStyle.italic)));
    } else if (suFonte != null && m.groupCount >= 5 && m.group(5) != null) {
      // [n]: tocco = passo della fonte accanto alla risposta (14/12/2026).
      final n = int.parse(m.group(5)!);
      out.add(TextSpan(
          text: '[$n]',
          style: stile.copyWith(color: const Color(0xFF3B82F6), fontWeight: FontWeight.w600, fontSize: (stile.fontSize ?? 16) * .85),
          recognizer: (TapGestureRecognizer()..onTap = () => suFonte(n))));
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
  /// Apre la pagina Memoria dal segno «Ho usato dei ricordi».
  final VoidCallback? onApriMemoria;
  /// Tocco su una fonte: apre il passo usato (interruttore in Strumenti di Mira).
  final bool anteprimaFonti;
  const Bolla(this.msg,
      {super.key, this.onTieniPremuto, this.azioni, this.onRipetiFoto, this.scala = 1.0, this.mostraTempo = false,
      this.onAscolta, this.inLettura = false, this.onApriMemoria, this.anteprimaFonti = true});

  Widget _testo(BuildContext context, Tinte t) {
    final x = msg;
    final stile = TextStyle(
        fontSize: 16 * scala,
        height: 1.45,
        fontStyle: x.pensa ? FontStyle.italic : FontStyle.normal,
        color: x.pensa ? t.testo3 : t.testo);
    if (x.pensa || x.io) return Text(x.testo, style: stile);
    void Function(int)? suFonte = !x.inDiretta && anteprimaFonti && x.fonti.isNotEmpty
        ? (n) {
            if (n >= 1 && n <= x.fonti.length) mostraFonte(context, x.fonti[n - 1], n);
          }
        : null;
    if (!x.testo.contains('```') && !x.testo.contains('|')) return Text.rich(testoFormattato(x.testo, stile, suFonte: suFonte));
    final pezzi = _pezzi(x.testo);
    if (pezzi.length == 1 && !pezzi.first.codice && pezzi.first.tabella == null) return Text.rich(testoFormattato(x.testo, stile, suFonte: suFonte));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final p in pezzi)
        if (p.tabella != null)
          _Tabella(p.tabella!, stile: stile)
        else if (!p.codice)
          Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text.rich(testoFormattato(p.testo, stile, suFonte: suFonte)))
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
              Semantics(
                button: true,
                label: 'Foto. Tocca per ingrandirla',
                excludeSemantics: true,
                child: GestureDetector(
                onTap: () => apriFoto(context, f),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.memory(f,
                      width: x.foto.length == 1 ? 200 : 96,
                      height: x.foto.length == 1 ? null : 96,
                      fit: BoxFit.cover,
                      cacheWidth: 400),
                ),
              )),
          ]),
        ),
      if (VideoChat.eVideo(x.documento)) VideoChat(x.documento!, key: ValueKey(x.documento)),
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
      if (!x.io && x.fonti.isNotEmpty) _Fonti(x.fonti, scala: scala, anteprima: anteprimaFonti),
      if (!x.io && x.ricordi.isNotEmpty) _RicordiUsati(x.ricordi, scala: scala, onApri: onApriMemoria),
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
          // Tocco prolungato: «Modifica» e «Rigenera» compaiono sotto (6/12/2026).
          GestureDetector(
            onLongPress: onTieniPremuto,
            child: Container(
              margin: const EdgeInsets.only(top: 8, bottom: 2),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .8),
              decoration: BoxDecoration(color: t.miaBolla, borderRadius: BorderRadius.circular(20)),
              child: contenuto,
            ),
          ),
          if (azioni != null) azioni!,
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
    // VoiceOver (6/12/2026): la risposta si annuncia come tale e il tocco prolungato
    // ha un suggerimento («mostra le azioni»).
    return Semantics(
      container: true,
      onLongPressHint: onTieniPremuto == null ? null : 'mostra o nascondi le azioni',
      child: GestureDetector(
      onLongPress: onTieniPremuto,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 2),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [contenuto, if (azioni != null) azioni!]),
      ),
    ));
  }
}

/// «Ho usato dei ricordi» (14/12/2026): sotto la risposta Mira dichiara quali voci,
/// note o chat passate ha usato; un tocco li elenca e porta alla pagina Memoria
/// dove si cancellano.
class _RicordiUsati extends StatefulWidget {
  final List<String> ricordi;
  final double scala;
  final VoidCallback? onApri;
  const _RicordiUsati(this.ricordi, {this.scala = 1.0, this.onApri});
  @override
  State<_RicordiUsati> createState() => _RicordiUsatiState();
}

class _RicordiUsatiState extends State<_RicordiUsati> {
  bool _aperto = false;
  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    final n = widget.ricordi.length;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _aperto = !_aperto),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.psychology_alt_outlined, size: 15 * widget.scala, color: t.testo3),
              const SizedBox(width: 6),
              Text(n == 1 ? 'Ho usato 1 ricordo' : 'Ho usato $n ricordi',
                  style: TextStyle(fontSize: 12.5 * widget.scala, color: t.testo3)),
              Icon(_aperto ? Icons.expand_less : Icons.expand_more, size: 16 * widget.scala, color: t.testo3),
            ]),
          ),
        ),
        if (_aperto) ...[
          for (final r in widget.ricordi)
            Padding(
              padding: const EdgeInsets.only(left: 21, bottom: 3),
              child: Text(r, style: TextStyle(fontSize: 12.5 * widget.scala, color: t.testo3)),
            ),
          if (widget.onApri != null)
            TextButton(onPressed: widget.onApri, child: const Text('Vedi e cancella la memoria')),
        ],
      ]),
    );
  }
}

/// Link alle fonti sotto la risposta (6/12/2026): un tocco apre la pagina in
/// Safari, tenendo premuto si copia l'indirizzo.
class _Fonti extends StatelessWidget {
  final List<FonteWeb> fonti;
  final double scala;
  final bool anteprima;
  const _Fonti(this.fonti, {this.scala = 1.0, this.anteprima = true});

  static String _sito(String url) {
    final h = Uri.tryParse(url)?.host ?? url;
    return h.startsWith('www.') ? h.substring(4) : h;
  }

  Future<void> _apri(BuildContext context, String url) async {
    final u = Uri.tryParse(url);
    final ok = u != null && await launchUrl(u, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Non riesco ad aprire il link')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Fonti', style: TextStyle(fontSize: 12 * scala, fontWeight: FontWeight.w600, color: t.testo3)),
        for (var i = 0; i < fonti.length; i++)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => (anteprima || RevisioneConFonti.delDocumento(fonti[i].url)) && fonti[i].passo != null
                ? mostraFonte(context, fonti[i], i + 1)
                : RevisioneConFonti.delDocumento(fonti[i].url)
                    ? null
                    : _apri(context, fonti[i].url),
            onLongPress: () {
              final doc = RevisioneConFonti.delDocumento(fonti[i].url);
              Clipboard.setData(ClipboardData(text: doc ? fonti[i].passo ?? fonti[i].titolo : fonti[i].url));
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(doc ? 'Passo copiato' : 'Link copiato'), duration: const Duration(seconds: 1)));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 8),
                  child: Text('${i + 1}', style: TextStyle(fontSize: 11.5 * scala, color: t.testo3)),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(fonti[i].titolo,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5 * scala, color: Theme.of(context).colorScheme.primary, decoration: TextDecoration.underline,
                            decorationColor: Theme.of(context).colorScheme.primary.withValues(alpha: .4))),
                    Text(RevisioneConFonti.delDocumento(fonti[i].url) ? 'dal tuo documento' : _sito(fonti[i].url),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5 * scala, color: t.testo3)),
                  ]),
                ),
                Icon(RevisioneConFonti.delDocumento(fonti[i].url) ? Icons.description_outlined : Icons.open_in_new_rounded,
                    size: 14 * scala, color: t.testo3),
              ]),
            ),
          ),
      ]),
    );
  }
}

/// Tabella Markdown dentro la risposta: bordi sottili, intestazione in
/// grassetto, celle con **grassetto** e `codice`. Se è larga si scorre di lato.
class _Tabella extends StatelessWidget {
  final TabellaMd tabella;
  final TextStyle stile;
  const _Tabella(this.tabella, {required this.stile});

  Widget _cella(String testo, TextStyle s, int allineamento) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Text.rich(TextSpan(style: s, children: _inline(testo, s)),
              textAlign: switch (allineamento) { 0 => TextAlign.center, 1 => TextAlign.right, _ => TextAlign.left }),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = Tinte.di(context);
    final s = stile.copyWith(fontSize: (stile.fontSize ?? 16) * .9, height: 1.3);
    final grassetto = s.copyWith(fontWeight: FontWeight.w700);
    final n = tabella.intestazione.length;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: TableCellVerticalAlignment.top,
          border: TableBorder.all(color: t.bordo, width: 1, borderRadius: BorderRadius.circular(8)),
          children: [
            TableRow(
              decoration: BoxDecoration(color: t.barra, borderRadius: const BorderRadius.vertical(top: Radius.circular(8))),
              children: [for (var j = 0; j < n; j++) _cella(tabella.intestazione[j], grassetto, tabella.allineamento[j])],
            ),
            for (final r in tabella.righe)
              TableRow(children: [for (var j = 0; j < n; j++) _cella(r[j], s, tabella.allineamento[j])]),
          ],
        ),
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
              tooltip: 'Chiudi',
              icon: const Icon(Icons.close, color: Colors.white, size: 30),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Il passo della pagina usato da Mira (14/12/2026): foglio accanto alla risposta con il
/// testo già letto, il passo evidenziato e il link per aprire la pagina intera.
Future<void> mostraFonte(BuildContext context, FonteWeb f, int n) {
  final t = Tinte.di(context);
  final colore = Theme.of(context).colorScheme.primary;
  // Passo del documento o della foto dell'utente (revisione con fonti): niente pagina da aprire.
  final delDocumento = RevisioneConFonti.delDocumento(f.url);
  final sito = delDocumento ? 'Dal tuo documento: è il passo da cui viene il dato' : (Uri.tryParse(f.url)?.host ?? f.url).replaceFirst(RegExp(r'^www\.'), '');
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Fonte [$n]', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: t.testo3)),
          const SizedBox(height: 2),
          Text(f.titolo, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Text(sito, style: TextStyle(fontSize: 12.5, color: t.testo3)),
          const SizedBox(height: 12),
          if (f.passo != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFE066).withValues(alpha: .22),
                borderRadius: BorderRadius.circular(10),
                border: Border(left: BorderSide(color: const Color(0xFFF5B800), width: 3)),
              ),
              child: SelectableText.rich(passoEvidenziato(f.passo!, f.parole, TextStyle(fontSize: 15, height: 1.4, color: t.testo))),
            )
          else
            Text('Per questa fonte non ho un passo da mostrare: puoi aprire la pagina.', style: TextStyle(fontSize: 14, color: t.testo3)),
          const SizedBox(height: 14),
          if (!delDocumento) SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Apri la pagina'),
              style: FilledButton.styleFrom(backgroundColor: colore),
              onPressed: () async {
                final u = Uri.tryParse(f.url);
                final ok = u != null && await launchUrl(u, mode: LaunchMode.externalApplication);
                if (!ok && c.mounted) {
                  ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Non riesco ad aprire il link')));
                }
              },
            ),
          ),
        ]),
      ),
    ),
  );
}

/// Il passo con le parole della domanda in grassetto (senza badare ad accenti e maiuscole).
TextSpan passoEvidenziato(String passo, List<String> parole, TextStyle stile) {
  String norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[àáâä]'), 'a')
      .replaceAll(RegExp('[èéêë]'), 'e')
      .replaceAll(RegExp('[ìíîï]'), 'i')
      .replaceAll(RegExp('[òóôö]'), 'o')
      .replaceAll(RegExp('[ùúûü]'), 'u');
  final basso = norm(passo);
  final pezzi = <int>[];
  for (final w in parole) {
    final k = norm(w);
    if (k.length < 3) continue;
    for (var i = basso.indexOf(k); i >= 0; i = basso.indexOf(k, i + k.length)) {
      pezzi..add(i)..add(i + k.length);
    }
  }
  if (pezzi.isEmpty) return TextSpan(text: passo, style: stile);
  // Unisce gli intervalli sovrapposti.
  final iv = <List<int>>[for (var i = 0; i < pezzi.length; i += 2) [pezzi[i], pezzi[i + 1]]]..sort((a, b) => a[0].compareTo(b[0]));
  final u = <List<int>>[];
  for (final x in iv) {
    if (u.isNotEmpty && x[0] <= u.last[1]) {
      if (x[1] > u.last[1]) u.last[1] = x[1];
    } else {
      u.add([x[0], x[1]]);
    }
  }
  final out = <InlineSpan>[];
  var da = 0;
  for (final x in u) {
    if (x[0] > da) out.add(TextSpan(text: passo.substring(da, x[0])));
    out.add(TextSpan(text: passo.substring(x[0], x[1]), style: stile.copyWith(fontWeight: FontWeight.w800)));
    da = x[1];
  }
  if (da < passo.length) out.add(TextSpan(text: passo.substring(da)));
  return TextSpan(style: stile, children: out);
}
