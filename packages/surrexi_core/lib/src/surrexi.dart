import 'dart:convert';
import 'dart:async';
import 'nota_contesto.dart';
import 'quaderno.dart';
import 'lavori_in_corso.dart';
import 'diario_mira.dart';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'archivio.dart';
import 'archivio_fatti.dart';
import 'documento_lungo.dart';
import 'contenuti.dart';
import 'conversazioni.dart';
import 'feedback.dart';
import 'memoria.dart';
import 'memoria_personale.dart';
import 'memoria_significato.dart';
import 'modello.dart';
import 'nlm.dart';
import 'personaggi.dart';
import 'server.dart';
import 'stile.dart';

/// Da dove arriva una risposta di Surrexi.
enum Fonte {
  /// Dal suo modello linguistico, addestrato appositamente: la Surrexi vera.
  modello,

  /// Senza collegamento: una risposta che ricordava.
  memoria,

  /// Senza collegamento: frase della piccola rete linguistica locale.
  rete,

  /// Nessuna risposta.
  nessuna,
}

class Risposta {
  final String testo;
  final Fonte fonte;
  /// Millisecondi tra domanda e risposta (solo per le risposte del modello).
  final int? ms;
  /// La risposta è stata fermata a metà con il tasto «ferma».
  final bool fermata;
  /// Perché non ha risposto il modello (rete assente, pod spento…): l'app lo
  /// mostra sopra la risposta di riserva, con il tasto «riprova».
  final String? motivo;
  /// Pagine web usate per la risposta (ricerca o link incollato): l'app le mostra come link.
  final List<FonteWeb> fonti;
  /// Ricordi (voci, note, chat passate) che Mira ha usato: l'app li mostra sotto la risposta.
  final List<String> ricordi;
  const Risposta(this.testo, this.fonte, {this.ms, this.fermata = false, this.motivo, this.fonti = const [], this.ricordi = const []});
}

/// Surrexi, la IA centrale: è l'unico punto da cui le app passano.
///
/// Il suo cervello è il modello servito sul server di Andrei. Se il server non
/// risponde, se la cava da sola sul telefono con memoria e piccola rete.
/// In futuro qui sotto lavoreranno anche bot e personaggi, guidati da lei.
class Surrexi {
  static const _maxStoria = 12;
  static int limiteFoto(String personalita) => personalita == 'surrexi2' ? 10 : 3;

  final Memoria memoria;
  final Modello modello;
  final Contenuti contenuti;
  final CodaFeedback feedback;
  final Archivio archivio;
  Nlm? rete;
  final List<Turno> storia = [];
  late final personale = MemoriaPersonale(archivio);
  /// Quaderno di Mira: note per argomento che Mira scrive e rilegge (vedi quaderno.dart).
  late final quaderno = Quaderno(archivio);
  /// Lavori rimasti a metà, riproposti da Mira nelle chat nuove (vedi lavori_in_corso.dart).
  late final lavori = LavoriInCorso(archivio);
  /// Diario di Mira: una pagina per giorno, a richiesta dell'utente (vedi diario_mira.dart).
  late final diario = DiarioMira(archivio);

  /// «Cosa ho imparato oggi su di te?»: Mira scrive la pagina di oggi. Restituisce null se il
  /// diario è spento o la pagina non è utilizzabile; gli errori di rete risalgono a chi chiama.
  Future<PaginaDiarioMira?> scriviDiario({DateTime? oggi}) async {
    if (!diario.attivo) return null;
    final giorno = oggi ?? DateTime.now();
    final dati = DiarioMira.raccogli(conversazioni.elenco(), giorno);
    final g = DiarioMira.giornoDi(giorno);
    final testo = await modello.chiediMira(DiarioMira.richiesta(dati.messaggi, dati.ricordi, g),
        maxToken: 400, temperatura: 0.5, attesa: const Duration(seconds: 60));
    return diario.aggiungi(g, testo, dati.ricordi);
  }
  /// Chiamata quando Mira cambia il quaderno (titoli delle note), per un avviso in chat.
  void Function(List<String> titoli)? onQuaderno;
  final _quadernoInCorso = <String>{};
  late final Stile stile = Stile(archivio);
  final ArchivioFatti? fattiChat;
  late final Conversazioni conversazioni = Conversazioni(archivio, fatti: fattiChat);

  /// Modalità prova (solo admin): le risposte non finiscono nei feedback né
  /// nella memoria, e l'app non salva la conversazione.
  bool prova = false;

  /// Foto dell'ultima domanda che ne aveva: si riattaccano alle 3 domande
  /// successive, così «Altro?» o «cosa c'è scritto in basso?» funzionano
  /// (2/12/2026). Una nuova foto le sostituisce; nuovaChat() le dimentica.
  static const domandeConFoto = 3;
  List<String> _fotoRecenti = const [];
  int _domandeDopoFoto = 0;
  bool get haFotoRecenti => _fotoRecenti.isNotEmpty && _domandeDopoFoto < domandeConFoto;

  Surrexi(
      {required this.memoria,
      required this.modello,
      required this.contenuti,
      required this.feedback,
      required this.archivio,
      this.fattiChat,
      this.rete});

  final _valutazioni = <String>{};

  Future<void> _valuta(Conversazione c, ArchivioFatti db) async {
    if (!_valutazioni.add(c.id)) return;
    try {
      await NotaContesto.valutaNuovi(c,db,modello.selezionaRicordi);
    } catch (_) {
      // La chat ha già ricevuto la risposta. Il cursore verrà ritentato.
    } finally { _valutazioni.remove(c.id); }
  }

  static final _annota = RegExp(r'\b(annota|annotati|quaderno|segnati|tieni nota|prendi nota|appunt\w*)\b', caseSensitive: false);

  /// Dopo la risposta Mira decide da sola se aggiornare il quaderno. Solo con la
  /// memoria personale accesa, e solo per messaggi che possono contenere qualcosa
  /// da ricordare (la GPU serve una richiesta alla volta).
  Future<void> _scriviQuaderno(String chat, String domanda, String risposta) async {
    if (!personale.attiva || (!quaderno.attivo && !lavori.attivo) || risposta.trim().isEmpty) return;
    if (domanda.contains('Considera questo estratto del file')) return;
    if (domanda.trim().length < 40 && !_annota.hasMatch(domanda)) return;
    if (!_quadernoInCorso.add(chat)) return;
    try {
      final note = quaderno.note;
      final aperte = quaderno.pertinentiPerParole('$domanda $risposta', MemoriaPersonale.paroleChiave);
      String corto(String t, int n) => t.length > n ? '${t.substring(0, n)}…' : t;
      final azioni = await modello.aggiornaQuaderno(corto(domanda, 2000), corto(risposta, 2500), quaderno.indice,
          {for (final n in aperte) n.argomento: n.testo},
          lavoriAperti: lavori.attivo ? lavori.perAggiornamento : null);
      if (lavori.attivo) await lavori.applica(azioni, chat);
      if (!quaderno.attivo) return;
      if (note.length != quaderno.note.length) return; // cambiato nel frattempo dall'utente
      final cambiate = await quaderno.applica(azioni);
      if (cambiate.isNotEmpty) onQuaderno?.call(cambiate);
    } catch (_) {
      // Il quaderno è un di più: la risposta è già arrivata.
    } finally {
      _quadernoInCorso.remove(chat);
    }
  }

  /// Prepara Surrexi: [cartella] è dove tenere i file scaricati dal server.
  static Future<Surrexi> avvia(
      {required Archivio archivio, required Directory cartella, Server? server, http.Client? client}) async {
    await migraArchivioSurrexi(archivio);
    final s = server ?? Server();
    final a = Surrexi(
      fattiChat: ArchivioFatti(File('${cartella.path}/mira/memoria.sqlite')),
      memoria: Memoria(archivio),
      modello: Modello(archivio, client: client, serverBase: s.base),
      contenuti: Contenuti(cartella, archivio, s),
      feedback: CodaFeedback(cartella, archivio, s),
      archivio: archivio,
    );
    // Memoria per significato di Mira: vettori sul telefono, calcolati dal pod.
    final sig = MemoriaSignificato(File('${cartella.path}/mira/significato.sqlite'), archivio, a.modello.vettoriTesti);
    a.modello.significato = sig;
    a.modello.quaderno = a.quaderno;
    a.modello.lavori = a.lavori;
    a.conversazioni.significato = sig;
    // Le chat salvate prima di questa funzione ricevono i vettori in sottofondo.
    unawaited(Future.delayed(const Duration(seconds: 20), a.recuperaSignificato).catchError((Object _) {}));
    await a.ricaricaFile();
    return a;
  }

  /// Dà i vettori alle chat di Mira salvate prima della memoria per significato
  /// (o mentre il pod era spento). Si chiama in sottofondo quando Mira è pronta.
  Future<void> recuperaSignificato() async {
    final sig = modello.significato;
    if (sig == null || !sig.attiva) return;
    await sig.recupera(conversazioni.elenco().where((c) => c.personalita == 'surrexi2'));
  }

  /// Rilegge la piccola rete e la conoscenza di base dai file già scaricati.
  Future<void> ricaricaFile() async {
    try {
      final j = await contenuti.file('nlm.json');
      final b = await contenuti.file('nlm.bin');
      if (j != null && b != null) {
        rete = Nlm.daFile(await j.readAsBytes(), await b.readAsBytes()) ?? rete;
      }
    } catch (_) {}
    try {
      final f = await contenuti.file('lezioni.json');
      if (f != null) memoria.caricaBase(jsonDecode(utf8.decode(await f.readAsBytes())) as List);
    } catch (_) {}
  }

  /// Aggiorna i file dal server; se ne arrivano di nuovi li ricarica. Restituisce quanti.
  Future<int> aggiornaFile() async {
    final n = await contenuti.aggiorna();
    if (n > 0) await ricaricaFile();
    return n;
  }

  /// Una richiesta gestita dall'app (file, immagine, video) entra nella
  /// conversazione: così Mira sa di aver creato il file e non lo nega dopo.
  void ricordaScambio(String domanda, String risposta) {
    if (domanda.trim().isEmpty || risposta.trim().isEmpty) return;
    _ricordaTurno(Turno(true, domanda.trim()));
    _ricordaTurno(Turno(false, risposta.trim()));
  }

  void _ricordaTurno(Turno t) {
    storia.add(t);
    final limite = personalita == 'surrexi2' ? 17 : _maxStoria;
    if (storia.length > limite) storia.removeRange(0, storia.length - limite);
  }

  /// Risponde: prima il suo modello, se non è raggiungibile memoria e piccola rete.
  /// Con [onPezzo] la risposta del modello arriva man mano (streaming).
  ///
  /// [foto]: data URL delle foto allegate a questa domanda (vedi [limiteFoto]).
  /// [lunghezza]: forza la lunghezza solo per questa domanda (per esempio
  /// «una_frase» dal tasto rapido), senza cambiare quella scelta nel menu.
  int _sessioneChat = 0;
  String personalita = 'surrexi';

  Future<Risposta> rispondi(String domanda,
      {void Function(String testoFinora)? onPezzo, void Function(int caratteri)? onPensiero, List<String> foto = const [], String? lunghezza, String? domandaPersonale, bool rigenerata = false, Conversazione? conversazione}) async {
    final sessione = _sessioneChat;
    final q = domanda.trim();
    if (q.isEmpty) return const Risposta('', Fonte.nessuna);
    if (personalita != 'surrexi2') _leggiNome(q);
    var fotoDaMandare = const <String>[];
    if (foto.isNotEmpty) {
      _fotoRecenti = foto.take(limiteFoto(personalita)).toList();
      _domandeDopoFoto = 0;
      fotoDaMandare = _fotoRecenti;
    } else if (haFotoRecenti) {
      // si decide prima di contare: la foto resta per 3 domande dopo quella
      fotoDaMandare = _fotoRecenti;
      _domandeDopoFoto++;
    }
    _ricordaTurno(Turno(true, q, fotoDaMandare));

    String? motivo;
    if (modello.configurato) {
      try {
        final cronometro = Stopwatch()..start();
        final lung = lunghezza ?? stile.lunghezza;
        final a = await modello.chiedi(List.of(storia), personalita: personalita,
            conversazione: prova ? null : conversazione,
            fattiChat: !prova && conversazione != null && conversazioni.esisteAncora(conversazione.id) ? fattiChat : null,
            domandaPersonale: domandaPersonale, rigenerata: rigenerata,
            personale: prova || personalita != 'surrexi2' ? null : personale,
            onPezzo: onPezzo,
            onPensiero: onPensiero,
            pensiero: personalita == 'surrexi2' ? stile.pensiero : null,
            stile: stile.istruzione(lunghezzaForzata: lung),
            // Mira (Qwen4 tutta sulla GPU) scrive circa 90 parole al secondo: può dare risposte
            // molto più lunghe, entro il minuto concesso dal server per ogni richiesta.
            maxToken: personalita == 'surrexi2'
                ? switch (lung) { 'una_frase' => 120, 'breve' => 400, 'dettagliata' => 3500, _ => 1500 }
                : switch (lung) { 'una_frase' => 120, 'breve' => 250, 'dettagliata' => 900, _ => 400 });
        if (sessione != _sessioneChat) return const Risposta('', Fonte.nessuna);
        cronometro.stop();
        if (!prova && personalita == 'surrexi2' && conversazione != null &&
            fattiChat != null && conversazioni.esisteAncora(conversazione.id)) {
          unawaited(_valuta(conversazione,fattiChat!));
        }
        if (!prova && personalita == 'surrexi2' && conversazione != null && !modello.interrotta) {
          unawaited(_scriviQuaderno(conversazione.id, domandaPersonale ?? q, a));
        }
        final fermata = modello.interrotta;
        // le foto non restano nella cronologia: si riattaccano solo all'ultima domanda
        _togliFoto();
        _ricordaTurno(Turno(false, a));
        if (prova || personalita != 'surrexi') return Risposta(a, Fonte.modello, ms: cronometro.elapsedMilliseconds, fermata: fermata, fonti: modello.ultimeFonti, ricordi: modello.ultimiRicordi);
        if (!fermata) await memoria.impara(q, a);
        // Qualche scambio precedente (idea "replay conversazione intera"): dà
        // un minimo di contesto al pannello admin oltre alla domanda/risposta
        // isolata, senza mandare tutta la cronologia a ogni messaggio.
        final precedenti = storia.length > 2 ? storia.sublist(0, storia.length - 2) : const <Turno>[];
        final cronologia = precedenti.length > 6 ? precedenti.sublist(precedenti.length - 6) : precedenti;
        await feedback.aggiungi({
          'tipo': 'chat',
          'domanda': senzaNome(q),
          'risposta': senzaNome(a),
          'latenzaMs': cronometro.elapsedMilliseconds,
          if (cronologia.isNotEmpty) 'cronologia': cronologia.map((t) => {'io': t.io, 'testo': senzaNome(t.testo)}).toList(),
          if (fotoDaMandare.isNotEmpty) 'foto': fotoDaMandare.length,
        });
        return Risposta(a, Fonte.modello, ms: cronometro.elapsedMilliseconds, fermata: fermata, fonti: modello.ultimeFonti, ricordi: modello.ultimiRicordi);
      } catch (e) {
        if (sessione != _sessioneChat) return const Risposta('', Fonte.nessuna);
        _togliFoto();
        motivo = e is String ? e : _motivoRete(e);
      }
    } else {
      motivo = 'Non sono ancora collegata al mio server: tocca il titolo in alto per inserire l\'indirizzo.';
    }
    storia.removeLast();

    if (personalita != 'surrexi') return Risposta(motivo, Fonte.nessuna, motivo: motivo);
    final ricordo = memoria.ricorda(q);
    if (ricordo != null) return Risposta(ricordo.a, Fonte.memoria, motivo: motivo);
    // La piccola rete gira sul telefono e può metterci minuti (30/11/2026: la
    // chat restava su "sta pensando" dopo un errore del server proprio qui).
    // Oltre 10 secondi si rinuncia e si mostra il motivo dell'errore.
    final f = await parlaDaSola(q).timeout(const Duration(seconds: 10), onTimeout: () => null);
    if (f != null) return Risposta(f, Fonte.rete, motivo: motivo);
    return Risposta(motivo, Fonte.nessuna, motivo: motivo);
  }

  void _togliFoto() {
    for (var i = 0; i < storia.length; i++) {
      if (storia[i].foto.isNotEmpty) storia[i] = Turno(storia[i].io, storia[i].testo);
    }
  }

  /// Spiega in parole semplici un errore di rete (telefono offline, server lento).
  static String _motivoRete(Object e) {
    final t = e.toString();
    if (e is SocketException || t.contains('SocketException') || t.contains('Failed host lookup')) {
      return 'Il telefono non è connesso a internet: controlla Wi-Fi o dati mobili e riprova.';
    }
    if (t.contains('TimeoutException')) return 'Il server ci sta mettendo troppo a rispondere: riprova tra poco.';
    return 'Non riesco a raggiungere il server.';
  }

  /// Ferma la risposta che sta arrivando: resta il testo scritto fin qui.
  void interrompi() => modello.interrompi();

  /// Rifà l'ultima domanda per avere una risposta diversa («chiedi di nuovo»).
  /// Toglie dalla cronologia l'ultima domanda e la sua risposta, poi richiede.
  Future<Risposta> rigenera(String domanda, {void Function(String testoFinora)? onPezzo, void Function(int caratteri)? onPensiero, Conversazione? conversazione}) async {
    if (storia.isNotEmpty && !storia.last.io) storia.removeLast();
    if (storia.isNotEmpty && storia.last.io && storia.last.testo == domanda.trim()) storia.removeLast();
    // la domanda rifatta riusa le stesse foto senza contare come domanda nuova
    if (_domandeDopoFoto > 0) _domandeDopoFoto--;
    final r = await rispondi(domanda, onPezzo: onPezzo, onPensiero: onPensiero, conversazione: conversazione, rigenerata: true);
    if (!prova && personalita == 'surrexi' && r.fonte == Fonte.modello) {
      await feedback.aggiungi({'tipo': 'rigenera', 'domanda': senzaNome(domanda), 'risposta': senzaNome(r.testo)});
    }
    return r;
  }

  /// Nuova conversazione: Surrexi dimentica la cronologia e le foto.
  void nuovaChat() {
    _sessioneChat++;
    storia.clear();
    _fotoRecenti = const [];
    _domandeDopoFoto = 0;
    documento = null;
    _documentoDaSalvare = false;
  }

  /// Modifica o rigenera (6/12/2026): la chat riparte dal messaggio scelto.
  /// [restanti] sono i messaggi che restano prima di quel punto: tornano la
  /// cronologia, e la memoria della chat dimentica quanto estratto dai messaggi
  /// tolti. Il documento allegato resta attivo.
  void tornaA(List<MessaggioSalvato> restanti, {Conversazione? conversazione}) {
    storia.clear();
    _fotoRecenti = const [];
    _domandeDopoFoto = 0;
    for (final m in personalita == 'surrexi2' && restanti.length > 17 ? restanti.skip(restanti.length - 17) : restanti) {
      if (m.testo.trim().isEmpty) continue;
      _ricordaTurno(Turno(m.io, m.testoContesto));
    }
    final c = conversazione;
    if (c == null) return;
    c.messaggi
      ..clear()
      ..addAll(restanti);
    final n = restanti.length;
    if (c.nota.finoA > n) c.nota = NotaContesto.vuota;
    final db = fattiChat;
    if (db == null || prova) return;
    try {
      if ((db.cursore(c.id) ?? 0) > n || (db.valutato(c.id) ?? 0) > n) db.azzera(c.id);
    } catch (_) {
      // Se l'archivio non si apre, prepara() lavora comunque sul registro.
    }
  }

  // ── Documento lungo allegato alla chat di Mira ──

  /// Documento attivo nella chat in corso: Mira ne riceve le parti pertinenti
  /// a ogni domanda che lo riguarda, finché non lo si toglie.
  DocumentoLungo? documento;
  bool _documentoDaSalvare = false;

  void allegaDocumento(DocumentoLungo d) {
    documento = d;
    _documentoDaSalvare = true;
  }

  void togliDocumento({Conversazione? conversazione}) {
    documento = null;
    _documentoDaSalvare = false;
    final c = conversazione;
    if (c == null) return;
    try {
      fattiChat?.togliDocumento(c.id);
    } catch (_) {}
  }

  /// Salva sul telefono il documento della chat appena questa ha un id.
  void conservaDocumento(Conversazione c) {
    final d = documento;
    if (!_documentoDaSalvare || d == null || prova || !conversazioni.esisteAncora(c.id)) return;
    try {
      fattiChat?.salvaDocumento(c.id, d.nome, d.testo, d.troncato);
      _documentoDaSalvare = false;
    } catch (_) {
      // Spazio finito o archivio non disponibile: resta attivo finché la chat è aperta.
    }
  }

  /// Riapre una conversazione salvata: gli ultimi turni tornano nella cronologia.
  void riprendi(Conversazione c) {
    nuovaChat();
    personalita = c.personalita;
    if (c.personalita == 'surrexi2') {
      try {
        final d = fattiChat?.documento(c.id);
        if (d != null) documento = DocumentoLungo(d.nome, d.testo, troncato: d.troncato);
      } catch (_) {}
    }
    for (final m in c.personalita == 'surrexi2' && c.messaggi.length > 17 ? c.messaggi.skip(c.messaggi.length - 17) : c.messaggi) {
      if (m.testo.trim().isEmpty) continue;
      _ricordaTurno(Turno(m.io, m.testoContesto));
    }
  }

  /// Pollice su o giù su una risposta.
  Future<void> vota(String domanda, String risposta, bool su) async {
    if (prova) return;
    await feedback.aggiungi({'tipo': 'voto', 'voto': su ? 'su' : 'giu', 'domanda': senzaNome(domanda), 'risposta': senzaNome(risposta)});
    feedback.invia();
  }

  /// Segnalazione di una risposta, con un'etichetta (sbagliata, vaga, foto…):
  /// finisce nella coda del pannello admin come materiale per l'addestramento.
  Future<void> segnala(String domanda, String risposta, String etichetta, {String nota = ''}) async {
    if (prova) return;
    await feedback.aggiungi({
      'tipo': 'segnalazione',
      'etichetta': etichetta,
      'domanda': senzaNome(domanda),
      'risposta': senzaNome(risposta),
      if (nota.trim().isNotEmpty) 'nota': senzaNome(nota.trim()),
    });
    feedback.invia();
  }

  /// Nome che chi usa l'app ha detto a Surrexi («mi chiamo…»). Resta solo
  /// su questo telefono: non va mai nei feedback né nei dati del server (1/12/2026).
  String get nome => archivio.leggi('nome-utente') ?? '';
  void impostaNome(String n) {
    final p = n.trim();
    archivio.scrivi('nome-utente', p.isEmpty ? '' : p[0].toUpperCase() + p.substring(1));
  }

  static final _reNome = RegExp(
      r"\b(?:mi chiamo|chiamami|il mio nome (?:è|e'|e)|puoi chiamarmi|sono)\s+([A-Za-zÀ-ÖØ-öø-ÿ'’]{2,30})(?=$|[\s,.!?;:])",
      caseSensitive: false);
  static const _nonNomi = {
    'io', 'qui', 'qua', 'nuovo', 'nuova', 'pronto', 'pronta', 'stanco', 'stanca', 'contento', 'contenta', 'felice',
    'triste', 'tornato', 'tornata', 'curioso', 'curiosa', 'un', 'una', 'il', 'la', 'lo', 'di', 'da', 'in', 'a', 'al',
    'sul', 'con', 'per', 'molto', 'ancora', 'sempre', 'già', 'gia', 'solo', 'sola', 'bravo', 'brava', 'stufo', 'stufa',
    'arrivato', 'arrivata', 'occupato', 'occupata', 'admin', 'italiano', 'italiana', 'così', 'cosi', 'appena', 'tuo', 'tua',
    'd\'accordo', 'sicuro', 'sicura', 'certo', 'certa', 'le', 'gli', 'i', 'mai', 'tutto', 'tutta',
  };

  /// Riconosce «mi chiamo Luca» (e simili) e «dimentica il mio nome».
  void _leggiNome(String q) {
    final t = q.toLowerCase();
    if (RegExp(r"(dimentica|cancella|togli|scorda)\w*\s+(il\s+)?(mio\s+)?nome|non\s+chiamarmi\s+(più\s+)?per\s+nome").hasMatch(t)) {
      impostaNome('');
      return;
    }
    final m = _reNome.firstMatch(q);
    if (m == null) return;
    final n = m.group(1)!;
    if (_nonNomi.contains(n.toLowerCase())) return;
    // con «sono …» vale come nome solo se è scritto con la maiuscola («sono Luca», non «sono stanco»)
    if (m.group(0)!.toLowerCase().startsWith('sono') && n[0] == n[0].toLowerCase()) return;
    impostaNome(n);
  }

  /// Toglie il nome detto dall'utente da un testo che lascia il telefono.
  String senzaNome(String t) {
    final n = nome;
    if (n.isEmpty) return t;
    return t.replaceAll(RegExp(r'(?<![\wÀ-ÿ])' + RegExp.escape(n) + r'(?![\wÀ-ÿ])', caseSensitive: false), '[nome]');
  }

  /// Il padrone conferma che la risposta era giusta: diventa un esempio da imparare.
  Future<void> conferma(String domanda, String risposta) async {
    await feedback.aggiungi({'tipo': 'conferma', 'domanda': senzaNome(domanda), 'risposta': senzaNome(risposta)});
    feedback.invia();
  }

  /// Il padrone corregge una risposta: Surrexi la ricorda subito e la impara alla prossima accensione.
  Future<void> correggi(String domanda, String risposta, String giusta) async {
    await memoria.impara(domanda, giusta);
    await feedback.aggiungi({'tipo': 'correzione', 'domanda': senzaNome(domanda), 'risposta': senzaNome(risposta), 'risposta_giusta': senzaNome(giusta)});
    feedback.invia();
  }

  static const _podControlloValido = Duration(seconds: 15);
  bool? _podAcceso;
  DateTime? _podControllatoA;
  DateTime? _battutePausaFino;

  /// Dice se il pod è acceso e pronto, SENZA mai provare ad accenderlo: usa
  /// solo /salute (vedi Modello.prova), la stessa rotta del pannello pod.
  /// Il risultato resta in cache per non controllare a ogni battuta.
  Future<bool> _podGiaAcceso() async {
    final ora = DateTime.now();
    final ultimo = _podControllatoA;
    if (_podAcceso != null && ultimo != null && ora.difference(ultimo) < _podControlloValido) return _podAcceso!;
    try {
      await modello.prova();
      _podAcceso = true;
    } catch (_) {
      _podAcceso = false;
    }
    _podControllatoA = ora;
    return _podAcceso!;
  }

  /// Chiede a Surrexi una battuta nella voce di un personaggio (vedi personaggi.dart):
  /// lei resta la regista, ma la scrive nel suo tono. Non tocca la cronologia
  /// della chat principale. Registra la battuta nel feedback per il pannello
  /// admin (idea "portare i personaggi dentro surrexi_core").
  ///
  /// Decisione di Andrei: i personaggi non devono MAI accendere il pod da
  /// soli. Se non risulta già acceso (controllo di sola lettura, in cache)
  /// torna subito una delle frasi di default del personaggio, senza nemmeno
  /// provare a chiedere a Surrexi. Lo stesso succede se, pur risultando
  /// acceso, la richiesta vera e propria fallisce comunque (pod spentosi
  /// nel frattempo): in quel caso la pausa impedisce anche di ricontrollare
  /// per un minuto.
  Future<String> battutaPersonaggio(Personaggio p, String situazione, {String? parola}) async {
    final pausa = _battutePausaFino;
    if (pausa != null && DateTime.now().isBefore(pausa)) return p.frasaDefault();
    if (!await _podGiaAcceso()) return p.frasaDefault();
    try {
      final testo = await modello.chiediBattuta(p, situazione, parola: parola);
      await feedback.aggiungi({
        'tipo': 'battuta_personaggio',
        'personaggio': p.id,
        'situazione': situazione,
        if (parola != null) 'parola': parola,
        'risposta': testo,
      });
      feedback.invia();
      return testo;
    } catch (_) {
      _battutePausaFino = DateTime.now().add(const Duration(minutes: 1));
      return p.frasaDefault();
    }
  }

  /// La piccola rete compone una frase partendo da una parola della domanda.
  Future<String?> parlaDaSola(String q) async {
    final n = rete;
    if (n == null) return null;
    final parole = RegExp(r"[a-zà-ÿ]{4,}").allMatches(q.toLowerCase()).map((m) => m[0]!).toList()
      ..remove('dimmi')
      ..remove('qualcosa');
    parole.shuffle();
    for (final w in [...parole.take(2), null]) {
      final f = await n.parla(w);
      if (f != null) return f;
    }
    return null;
  }
}
