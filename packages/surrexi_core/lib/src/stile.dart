import 'archivio.dart';

/// Come deve rispondere Surrexi: lunghezza, tono, tipo di risposta e lingua.
/// Si sceglie dal menu della chat e resta salvato sul telefono (2/12/2026).
class Stile {
  static const formati = {
    'una_frase': 'Rispondi con una sola frase.',
    'breve': "Rispondi in modo breve: poche frasi, solo l'essenziale.",
    'dettagliata': 'Rispondi in modo dettagliato e completo, con esempi quando aiutano.',
  };
  static const lunghezze = {
    'normale': 'Normale',
    'breve': 'Breve',
    'dettagliata': 'Dettagliata',
    'una_frase': 'Una frase',
  };
  static const toni = {'neutro': 'Neutro', 'amichevole': 'Amichevole', 'formale': 'Formale'};
  static const tipi = {
    'auto': 'Come serve',
    'spiegazione': 'Spiegazione',
    'elenco': 'Elenco',
    'confronto': 'Confronto',
  };
  static const lingue = {
    'auto': 'Quella di chi scrive',
    'it': 'Italiano',
    'en': 'English',
    'es': 'Español',
    'fr': 'Français',
    'de': 'Deutsch',
    'ro': 'Română',
  };

  /// Stile di scrittura di Mira (6/12/2026). Il gateway sul pod lo trasforma in
  /// istruzioni; «imitato» copia la forma di un testo scritto dall'utente.
  static const stiliMira = {
    'normale': 'Normale',
    'conciso': 'Conciso',
    'esplicativo': 'Esplicativo',
    'formale': 'Formale',
    'imitato': 'Come un mio testo',
  };
  static const maxEsempio = 2000;

  /// Intensità di pensiero di Mira (6/12/2026): quanto ragiona prima di rispondere.
  /// Il gateway sul pod trasforma il livello in sforzo di ragionamento e tetto di token.
  static const pensieri = {'basso': 'Basso', 'medio': 'Medio', 'alto': 'Alto', 'max': 'Max'};

  final Archivio _a;
  Stile(this._a);

  String _leggi(String k, String predefinito, Map<String, String> validi) {
    final v = _a.leggi('stile-$k') ?? predefinito;
    return validi.containsKey(v) ? v : predefinito;
  }

  String get lunghezza => _leggi('lunghezza', 'normale', lunghezze);
  String get tono => _leggi('tono', 'neutro', toni);
  String get tipo => _leggi('tipo', 'auto', tipi);
  String get lingua => _leggi('lingua', 'auto', lingue);
  String get pensiero => _leggi('pensiero', 'basso', pensieri);

  String get stileMira => _leggi('mira', 'normale', stiliMira);
  String get esempioStile => _a.leggi('stile-esempio') ?? '';
  /// Domande di chiarimento prima dei compiti lunghi (accese di base).
  bool get chiarimenti => _a.leggi('stile-chiarimenti') != '0';
  Future<void> impostaStileMira(String v) => _a.scrivi('stile-mira', v);
  Future<void> impostaEsempioStile(String v) {
    var t = v.trim();
    if (t.length > maxEsempio) t = t.substring(0, maxEsempio).trim();
    return _a.scrivi('stile-esempio', t);
  }
  Future<void> impostaChiarimenti(bool v) => _a.scrivi('stile-chiarimenti', v ? '1' : '0');

  /// Il campo «stileMira» della richiesta, o null se lo stile è quello normale
  /// (o «imitato» senza un testo da imitare).
  Map<String, String>? get datiStileMira => switch (stileMira) {
        'normale' => null,
        'imitato' => esempioStile.isEmpty ? null : {'nome': 'imitato', 'esempio': esempioStile},
        final nome => {'nome': nome},
      };

  Future<void> impostaLunghezza(String v) => _a.scrivi('stile-lunghezza', v);
  Future<void> impostaTono(String v) => _a.scrivi('stile-tono', v);
  Future<void> impostaTipo(String v) => _a.scrivi('stile-tipo', v);
  Future<void> impostaLingua(String v) => _a.scrivi('stile-lingua', v);
  Future<void> impostaPensiero(String v) => _a.scrivi('stile-pensiero', v);

  /// Quanti token può scrivere al massimo: la risposta dettagliata ne ha di più.
  int get maxToken => switch (lunghezza) {
        'una_frase' => 120,
        'breve' => 250,
        'dettagliata' => 900,
        _ => 400,
      };

  /// L'istruzione da aggiungere al prompt; vuota se è tutto come di base.
  String istruzione({String? lunghezzaForzata}) {
    final l = lunghezzaForzata ?? lunghezza;
    final parti = <String>[
      if (formati[l] case final formato?) formato,
      if (tono == 'amichevole') 'Usa un tono caldo e amichevole, dando del tu.',
      if (tono == 'formale') 'Usa un tono formale e professionale, dando del lei.',
      if (tipo == 'spiegazione') 'Organizza la risposta come una spiegazione passo per passo.',
      if (tipo == 'elenco') 'Organizza la risposta come un elenco puntato.',
      if (tipo == 'confronto') 'Se ci sono più opzioni, organizza la risposta come un confronto tra loro (somiglianze, differenze, quando scegliere l\'una o l\'altra).',
      if (lingua != 'auto') 'Rispondi sempre in ${lingue[lingua]}, anche se ti scrivono in un\'altra lingua.',
    ];
    return parti.join(' ');
  }
}
