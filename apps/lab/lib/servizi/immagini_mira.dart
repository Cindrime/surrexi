/// Immagini di Mira (6/12/2026): «disegna…», «genera un'immagine di…», «crea un logo…».
/// Il testo intero va al pod, dove Mira lo riscrive come prompt per FLUX.1 schnell.
abstract final class ImmaginiMira {
  static final _richiesta = RegExp(
      r"^(?:(?:mi\s+)?(?:puoi|potresti|riesci\s+a)\s+)?(?:disegna(?:mi|re|rmi)?|genera(?:mi|re|rmi)?|crea(?:mi|re|rmi)?|fa(?:mmi|i|re|rmi)|realizza(?:mi|re|rmi)?|prepara(?:mi|re|rmi)?)\s+"
      r"(?:(?:un|una|un'|uno|l'|la|il|lo|delle|degli|dei|due|tre)\s*)?(?:immagin[ei]|foto|illustrazion[ei]|disegn[oi]|ritratt[oi]|logo|copertin[ae]|sfondo|poster|icona)\b",
      caseSensitive: false);
  static final _disegna = RegExp(r'^(?:(?:mi\s+)?(?:puoi|potresti)\s+)?disegna(?:mi)?\s+\S', caseSensitive: false);

  // «Rifalla con la neve», «rifai l'immagine più scura»: vale solo dopo un'immagine
  // creata in questa chat, che il telefono rimanda al pod insieme alla correzione.
  static final _rifai = RegExp(
      r"^(?:(?:ok|no|ma|e|dai|allora|però|invece)[,!]?\s+)*(?:(?:mi\s+)?(?:puoi|potresti|riesci\s+a)\s+)?"
      r"(?:rifa(?:i|mmi|lla|mmela|rla|rmela|re)|rigenera(?:la|mela|re|rla)?|ridisegna(?:la|mela|re|rla)?|correggi(?:la|mela)?|modifica(?:la|mela)?|cambia(?:la|mela)?)"
      r"(?:\s+(?:l'|la\s+|questa\s+)?(?:immagine|foto|disegno))?(?=[\s,.!?]|$)",
      caseSensitive: false);

  /// Correzione dell'ultima immagine («rifalla con la neve»): da mandare con [conCorrezione].
  static bool rifai(String testo) {
    final t = testo.trim().replaceAll('’', "'");
    return t.length <= 1000 && _rifai.hasMatch(t);
  }

  // Subito dopo un'immagine: «mentre nevica ho detto», «manca la neve», «senza il cane»,
  // «più scura». Senza questo Mira rispondeva a parole e non rifaceva l'immagine (6/12/2026).
  static final _ritocco = RegExp(
      r"\bho\s+detto\b|\bavevo\s+(?:detto|chiesto)\b|\bmanca(?:no)?\b|\bnon\s+(?:c'[eè]|ci\s+sono|si\s+vede|si\s+vedono)(?=[\s,.!]|$)"
      r"|^(?:ma\s+|e\s+)?(?:senza|aggiungi|togli|metti|con\s+(?:la|il|lo|le|i|gli|un|una|più)|più|meno|invece\s+di)(?=[\s,.!]|$)",
      caseSensitive: false);

  /// Correzione scritta subito dopo un'immagine (anche senza «rifalla»).
  static bool ritocco(String testo) {
    final t = testo.trim().replaceAll('’', "'");
    return t.length <= 200 && !t.endsWith('?') && (_ritocco.hasMatch(t) || rifai(t));
  }

  /// Richiesta per il pod: l'immagine di prima più la modifica chiesta ora.
  static String conCorrezione(String precedente, String correzione) =>
      '$precedente\nModifica richiesta: $correzione';

  static bool richiesta(String testo) {
    final t = testo.trim().replaceAll('’', "'");
    return t.length <= 1500 && (_richiesta.hasMatch(t) || _disegna.hasMatch(t));
  }
}
