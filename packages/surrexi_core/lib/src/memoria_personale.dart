import 'dart:convert';
import 'archivio.dart';

class VocePersonale {
  final String id, tipo, valore;
  final int revisione;
  const VocePersonale(this.id, this.tipo, this.valore, this.revisione);
  String get testo => switch (tipo) {
        'nome' => 'Mi chiamo $valore',
        'pensione' => valore,
        'zio' => 'Ho uno zio di nome $valore',
        'zia' => 'Ho una zia di nome $valore',
        'animali' => 'Mi piacciono $valore',
        'professione' => 'Lavoro come $valore',
        'incarico' => 'Sono responsabile del $valore',
        'hobby' => 'Il mio hobby è $valore',
        'stile' => 'Preferisco risposte in questo formato: $valore',
        _ => 'Ho un parente di nome $valore',
      };
  Map<String, Object> toJson() =>
      {'id': id, 'tipo': tipo, 'valore': valore, 'revisione': revisione};
}

class ModificaPersonale {
  final VocePersonale? prima;
  final VocePersonale dopo;
  final int versione;
  final List<ModificaPersonale> precedenti;
  const ModificaPersonale(this.prima, this.dopo, this.versione,
      [this.precedenti = const []]);
  Iterable<ModificaPersonale> get tutte => [...precedenti, this];
}

/// Impara solo dall'invio originale, mai dalla cronologia o dalle risposte.
class MemoriaPersonale {
  final Archivio archivio;
  MemoriaPersonale(this.archivio);
  int _attivazione = 0;
  static const _opzione = 'surrexi2-personale-attiva';
  static const _registro = 'surrexi2-voci-personali';
  bool get attiva => archivio.leggi(_opzione) == '1';
  Future<void> attivaMemoria(bool valore) {
    _attivazione++;
    return archivio.scrivi(_opzione, valore ? '1' : '0');
  }

  static bool richiedeElenco(String domanda) {
    final testo = domanda
        .toLowerCase()
        .trim()
        .replaceFirst(RegExp(r'[?!.]+$'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    return const {
      'cosa ricordi di me',
      'cosa ti ricordi',
      'cosa ti ricordi di me',
      'che cosa ti ricordi di me',
      'cosa hai salvato nella memoria personale',
      'cosa hai nella memoria personale',
      'cosa contiene la memoria personale',
      'cosa entra nella memoria personale',
      'nella memoria personale cosa ti entra',
      'ma nella memoria personale cosa ti entra',
    }.contains(testo);
  }

  static const _nome = r"([A-ZÀ-Ü][a-zà-ÿ]{1,30}(?:[-’'][A-Za-zÀ-ÿ]{1,30})?)";
  static final _parente =
      RegExp('^[Hh]o (?:uno (zio)|una (zia)) di nome $_nome[.!]?\$');
  static final _rettifica = RegExp(
      '^(?:[Mm]io (zio)|[Mm]ia (zia)) si chiama $_nome, non $_nome[.!]?\$');
  static final _pensione = RegExp(
      r'^sono in pensione(?: da (?:anni|molti anni))?[.]?$',
      caseSensitive: false);
  static final _hobby = RegExp(
      r'^il mio hobby (?:è|preferito è) (la fotografia|il disegno|il giardinaggio|la lettura|la pittura|la cucina|il nuoto|gli scacchi)[.]?$',
      caseSensitive: false);
  static final _finzione = RegExp(
      r'\b(scherz\w*|battut\w*|esempi\w*|ipotetic\w*|finta|fingi|inventa\w*|personaggio|roleplay|gioco di ruolo|simulazione)\b',
      caseSensitive: false);
  static final _tipi = {
    'nome',
    'zio',
    'zia',
    'pensione',
    'hobby',
    'stile',
    'animali',
    'professione',
    'incarico'
  };
  static final _animali =
      RegExp(r'^mi piacciono (i can[ei]|i gatti)$', caseSensitive: false);
  static final _lavoro = RegExp(
      r'^(?:lavoro come|faccio (?:il|la)) (barman|barista|cameriere|cameriera|cuoco|cuoca|insegnante|impiegato|impiegata)$',
      caseSensitive: false);
  static final _incarico = RegExp(
      r"^sono (?:il |la )?responsabile del ((?:bistr[oò]|ristorante|bar) (?:la |il |le |gli |lo |i )?[a-zà-ÿ]{2,30})$",
      caseSensitive: false);
  static final _presentazione = RegExp(
      r"^(?:(?:ciao|salve)[ ,]+sono|(?:no[, ]+)?mi chiamo|il mio nome è) ([a-zà-ÿ]{2,31}(?:[-’'][a-zà-ÿ]+)?)$",
      caseSensitive: false);
  static final _separa = RegExp(
      r'(?:[.,!]\s*|\s+)(?:e\s+)?(?=(?:mi piacciono|lavoro come|faccio (?:il|la)|sono (?:il |la )?responsabile del|mi chiamo)\b)',
      caseSensitive: false);

  ({List<VocePersonale> voci, int versione})? _leggi() {
    final raw = attiva ? archivio.leggi(_registro) : null;
    if (raw == null) return (voci: <VocePersonale>[], versione: 0);
    final Object? dati;
    try {
      dati = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (dati is! Map || dati['voci'] is! List) return null;
    final versione = dati['versione'] ?? 0;
    if (versione is! int) return null;
    final voci = <VocePersonale>[];
    for (final m in dati['voci']) {
      if (m is! Map ||
          !_tipi.contains(m['tipo']) ||
          m['id'] is! String ||
          m['valore'] is! String) {
        return null;
      }
      final revisione = m['revisione'] ?? 0;
      if (revisione is! int) return null;
      voci.add(VocePersonale(m['id'], m['tipo'], m['valore'], revisione));
    }
    return (versione: versione, voci: voci);
  }

  /// Un registro illeggibile resta intatto anche se si continua a chattare.
  List<VocePersonale>? get vociDisponibili => _leggi()?.voci;
  List<VocePersonale> get voci => vociDisponibili ?? const [];
  Future<void> _scrivi(List<VocePersonale> voci, int versione) =>
      archivio.scrivi(
          _registro,
          jsonEncode({
            'versione': versione,
            'voci': voci.map((v) => v.toJson()).toList()
          }));

  Future<ModificaPersonale?> osserva(String testo,
      {Iterable<String> contesto = const []}) async {
    if (!attiva ||
        testo.length > 420 ||
        testo.contains('\n') ||
        _finzione.hasMatch(testo) ||
        contesto.any(_finzione.hasMatch)) return null;
    final frasi = testo
        .trim()
        .replaceFirst(
            RegExp(r'^(?:no|ciao|salve)[ ,]+(?=mi chiamo )',
                caseSensitive: false),
            '')
        .replaceFirst(RegExp(r'[.!]$'), '')
        .split(_separa);
    final stato = _leggi();
    if (stato == null) return null;
    final modifiche = <ModificaPersonale>[];
    var versione = stato.versione;
    for (final frase in frasi) {
      final fatto = _riconosci(frase.trim());
      // Una clausola incerta può cambiare il senso di tutta la presentazione.
      if (fatto == null) return null;
      final (tipo, valore, vecchio) = fatto;
      final candidati = stato.voci.where((v) => v.tipo == tipo);
      final multiplo = {'zio', 'zia', 'animali'}.contains(tipo);
      final prima = multiplo
          ? candidati
              .where((v) =>
                  v.valore.toLowerCase() == (vecchio ?? valore).toLowerCase())
              .singleOrNull
          : candidati.firstOrNull;
      if (vecchio != null && prima == null ||
          prima?.valore == valore ||
          stato.voci.length >= 100 && prima == null) continue;
      versione++;
      final dopo =
          VocePersonale(prima?.id ?? 'v$versione', tipo, valore, versione);
      stato.voci.removeWhere((v) => v.id == prima?.id);
      stato.voci.add(dopo);
      modifiche.add(ModificaPersonale(prima, dopo, versione));
    }
    if (modifiche.isEmpty) return null;
    await _scrivi(stato.voci, versione);
    final ultima = modifiche.removeLast();
    return ModificaPersonale(ultima.prima, ultima.dopo, versione, modifiche);
  }

  // L'analisi semantica opera soltanto sull'invio originale con il profilo attivo.
  // La verifica locale accetta un valore testuale presente nella dichiarazione.
  Future<ModificaPersonale?> osservaConMira(String testo,
      Future<List<dynamic>> Function(String) scegli, bool Function() valida,
      {required List<String> contesto}) async {
    if (!attiva ||
        !valida() ||
        testo.length > 420 ||
        testo.contains('\n') ||
        testo.contains('?') ||
        _finzione.hasMatch(testo) ||
        contesto.any(_finzione.hasMatch) ||
        RegExp(r'[«»"@]|\b(se|forse|oggi|domani|credenziali|password|token|iban|immagina|codice)\b',
                caseSensitive: false)
            .hasMatch(testo) ||
        !RegExp(r"\b(io|mi|mio|mia|sono|lavoro|adoro|preferisco|faccio|chiamami|passione)\b",
                caseSensitive: false)
            .hasMatch(testo)) return null;
    final prima = _leggi(), attivazione = _attivazione;
    if (prima == null) return null;
    final scelte = await scegli(testo);
    if (!valida() ||
        !attiva ||
        _attivazione != attivazione ||
        _leggi()?.versione != prima.versione) return null;
    final modifiche = <ModificaPersonale>[];
    var versione = prima.versione;
    for (final s in scelte.take(5)) {
      if (s is! Map || s['valore'] is! String || s['tipo'] is! String) continue;
      final v = (s['valore'] as String).trim(), tipo = s['tipo'] as String;
      if (v.isEmpty ||
          v.length > 64 ||
          !RegExp('(?<![A-Za-zÀ-ÿ])${RegExp.escape(v)}(?![A-Za-zÀ-ÿ])',
                  caseSensitive: false)
              .hasMatch(testo)) continue;
      final ammesso = switch (tipo) {
        'nome' => RegExp(r"^[A-Za-zÀ-ÿ]{2,30}(?:[-’'][A-Za-zÀ-ÿ]+)?$")
                .hasMatch(v) &&
            RegExp('(?:mi chiamo|chiamami|il mio nome è|mi chiamano|sono io,?)\\s+${RegExp.escape(v)}(?![A-Za-zÀ-ÿ])',
                    caseSensitive: false)
                .hasMatch(testo),
        'professione' => _lavoro.hasMatch('lavoro come $v'),
        'hobby' => _hobby.hasMatch('il mio hobby è $v'),
        'animali' => _animali.hasMatch('mi piacciono $v'),
        'stile' => RegExp(
                r'^(?:brevi|dettagliate|concise|per punti|in elenco|con esempi)$',
                caseSensitive: false)
            .hasMatch(v),
        _ => false,
      };
      if (!ammesso) continue;
      final valore = tipo == 'nome'
          ? v[0].toUpperCase() + v.substring(1)
          : v.toLowerCase();
      final vecchia = prima.voci
          .where((x) =>
              x.tipo == tipo && (tipo != 'animali' || x.valore == valore))
          .firstOrNull;
      if (vecchia?.valore == valore ||
          vecchia == null && prima.voci.length >= 100) continue;
      versione++;
      final nuova =
          VocePersonale(vecchia?.id ?? 'v$versione', tipo, valore, versione);
      prima.voci.removeWhere((x) => x.id == nuova.id);
      prima.voci.add(nuova);
      modifiche.add(ModificaPersonale(vecchia, nuova, versione));
    }
    if (modifiche.isEmpty) return null;
    await _scrivi(prima.voci, versione);
    final u = modifiche.removeLast();
    return ModificaPersonale(u.prima, u.dopo, versione, modifiche);
  }

  static (String, String, String?)? _riconosci(String q) {
    final parente = _parente.firstMatch(q),
        rettifica = _rettifica.firstMatch(q);
    final nome = _presentazione.firstMatch(q)?[1];
    if (nome != null) {
      // «Sono» può introdurre anche salute, religione o uno stato temporaneo.
      // Per questa forma ambigua accettiamo soltanto nomi non equivoci.
      // «Mi chiamo» e «il mio nome è» restano disponibili per qualsiasi nome.
      if (RegExp(r'^(ciao|salve)[ ,]+sono ', caseSensitive: false)
              .hasMatch(q) &&
          !const {
            'andrei',
            'andrea',
            'alessandro',
            'alessandra',
            'giovanni',
            'giovanna',
            'maria',
            'giulia',
            'marco',
            'flavio',
            'francesca',
            'luca',
            'paolo',
            'paola',
            'elena',
            'davide',
            'sara',
            'matteo',
            'roberto',
            'laura'
          }.contains(nome.toLowerCase())) return null;
      return ('nome', nome[0].toUpperCase() + nome.substring(1), null);
    }
    final famiglia = rettifica ?? parente;
    if (famiglia != null)
      return ((famiglia[1] ?? famiglia[2])!, famiglia[3]!, rettifica?[4]);
    if (_pensione.hasMatch(q)) return ('pensione', q, null);
    final hobby = _hobby.firstMatch(q);
    if (hobby != null) return ('hobby', hobby[1]!.toLowerCase(), null);
    final animali = _animali.firstMatch(q);
    if (animali != null)
      return (
        'animali',
        animali[1]!.toLowerCase() == 'i gatti' ? 'i gatti' : 'i cani',
        null
      );
    final lavoro = _lavoro.firstMatch(q);
    if (lavoro != null) return ('professione', lavoro[1]!.toLowerCase(), null);
    final incarico = _incarico.firstMatch(q);
    if (incarico != null) return ('incarico', incarico[1]!, null);
    return null;
  }

  Future<void> annulla(ModificaPersonale modifica) async {
    if (!attiva) return;
    final s = _leggi();
    if (s == null) return;
    var cambiato = false;
    for (final m in modifica.tutte.toList().reversed) {
      if (!s.voci.any((v) => v.id == m.dopo.id && v.revisione == m.versione))
        continue;
      s.voci.removeWhere((v) => v.id == m.dopo.id);
      if (m.prima != null) s.voci.add(m.prima!);
      cambiato = true;
    }
    if (cambiato) await _scrivi(s.voci, s.versione + 1);
  }

  Future<void> cancella(String id) async {
    if (!attiva) return;
    final s = _leggi();
    if (s == null) return;
    if (s.voci.any((v) => v.id == id)) {
      await _scrivi(s.voci..removeWhere((v) => v.id == id), s.versione + 1);
    }
  }

  Future<ModificaPersonale?> correggi(String id, String valore) async {
    if (!attiva || valore.trim().isEmpty || valore.length > 80) return null;
    final s = _leggi();
    if (s == null) return null;
    final i = s.voci.indexWhere((v) => v.id == id);
    if (i < 0) return null;
    final v = s.voci[i];
    s.voci[i] = VocePersonale(id, v.tipo, valore.trim(), s.versione + 1);
    await _scrivi(s.voci, s.versione + 1);
    return ModificaPersonale(v, s.voci[i], s.versione + 1);
  }

  static List<int> intervalli(String testo, Iterable<VocePersonale> voci) {
    final parole = voci
        .map((v) =>
            v.tipo == 'pensione' ? r'pension\w*' : RegExp.escape(v.valore))
        .toSet()
        .toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (parole.isEmpty) return [];
    final schema = parole.join('|');
    final re =
        RegExp('(?<![a-zÀ-ÿ])(?:$schema)(?![a-zÀ-ÿ])', caseSensitive: false);
    return [
      for (final m in re.allMatches(testo)) ...[m.start, m.end]
    ];
  }

  List<VocePersonale> pertinenti(String domanda) {
    if (!attiva) return [];
    final q = domanda.toLowerCase();
    return voci
        .where((v) {
          final parole = switch (v.tipo) {
            'animali' => r'\b(animali|cani|gatti|mi piace|mi piacciono)\b',
            'professione' ||
            'incarico' =>
              r'\b(lavoro|lavori|professione|mestiere|locale|responsabile|bistr[oò])\b',
            'stile' =>
              r'\b(rispondi|formato|risposta|risposte|spiega|spiegami)\b',
            'hobby' => r'\b(hobby|passatempi|passatempo|tempo libero)\b',
            'nome' =>
              r'\b(mi chiamo|mio nome|chiamarmi|chi sono|come mi chiami)\b',
            'zio' => r'\b(zi[oi]|parenti|famiglia)\b',
            'zia' => r'\b(zi[aei]|parenti|famiglia)\b',
            _ => r'\b(pensione|pensionat[oa]|pensionamento)\b',
          };
          final nome = RegExp.escape(v.valore.toLowerCase());
          return RegExp(parole).hasMatch(q) ||
              RegExp('\\b$nome\\b').hasMatch(q);
        })
        .take(6)
        .toList();
  }
}
