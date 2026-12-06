import 'dart:math';

/// Un personaggio che Surrexi, da regista invisibile, può far parlare quando
/// serve (vedi claude/surrexi-regista-personaggi.md): lei resta sempre lei,
/// loro sono voci diverse che usa per i commenti di gioco.
///
/// Decisione di Andrei (30/11/2026): i personaggi non devono MAI svegliare il
/// pod da soli. Possono chiedere una battuta a Surrexi solo se il pod è già
/// acceso (acceso a mano dal pannello); altrimenti dicono una delle
/// [frasiDefault], senza passare dal modello.
class Personaggio {
  final String id;
  final String nome;
  final String tono;

  /// Battute pronte, scritte a mano, usate quando il pod non è acceso.
  final List<String> frasiDefault;

  const Personaggio({required this.id, required this.nome, required this.tono, required this.frasiDefault});

  /// Una battuta di default a caso, senza Surrexi.
  String frasaDefault([Random? casuale]) => frasiDefault[(casuale ?? _rGlobale).nextInt(frasiDefault.length)];
}

final _rGlobale = Random();

/// I personaggi che Surrexi conosce oggi. NYX ed ECHO non hanno ancora un
/// tono definito: nasceranno sotto di lei più avanti.
const personaggi = <Personaggio>[
  Personaggio(
    id: 'nova',
    nome: 'NOVA',
    tono: 'calda e incoraggiante, come un\'amica che fa il tifo',
    frasiDefault: ['Forza, ce la puoi fare!', 'Bella mossa, continua così!', 'Sono con te, dai!'],
  ),
  Personaggio(
    id: 'atlas',
    nome: 'ATLAS',
    tono: 'analitica e precisa, ragiona a voce alta su numeri e logica',
    frasiDefault: ['Sei vicino, continua a ragionarci.', 'Ogni tentativo ti dà un indizio in più.', 'Osserva bene i collegamenti.'],
  ),
  Personaggio(
    id: 'loki',
    nome: 'LOKI',
    tono: 'ironica e pungente, le piace stuzzicare ma non è mai cattiva',
    frasiDefault: ['Eh, ci provi ancora?', 'Vediamo come va a finire...', 'Interessante tentativo, non dico altro.'],
  ),
];

/// Cerca un personaggio per id (es. "nova"); null se non esiste.
Personaggio? personaggioPerId(String id) {
  for (final p in personaggi) {
    if (p.id == id) return p;
  }
  return null;
}
