import 'dart:convert';
import 'server.dart';

/// Esito di una registrazione o di un accesso (vedi [registratiOAccedi]).
class EsitoAccount {
  final bool ok;
  final String? nome;
  final String? errore;
  /// Presente solo per chi accede con l'account Google di Andrei (vedi
  /// accediConGoogle nell'app Lab): sblocca il pannello admin.
  final String? chiaveAdmin;
  /// La sessione che fa da "lasciapassare" per far accendere il pod da una
  /// chat (vedi Modello.sessione): da salvare con Modello.impostaSessione.
  final String? sessione;
  /// Codice di recupero per resettare la password in futuro: presente solo
  /// subito dopo una registrazione o un recupero riuscito. Va mostrato
  /// all'utente UNA volta sola (il server non lo rimanda più indietro) e
  /// salvato da chi lo riceve: non viene conservato da questa libreria.
  final String? recupero;
  const EsitoAccount({required this.ok, this.nome, this.errore, this.chiaveAdmin, this.sessione, this.recupero});
}

/// Registra un nome nuovo, o verifica la password di uno già registrato.
///
/// Facoltativo: chi non chiama mai questa funzione resta semplicemente
/// anonimo per Surrexi (vedi [Modello.chiedi]). Non è un vero sistema di
/// permessi, solo un modo perché Surrexi impari un nome senza che un altro
/// telefono possa rubarlo scrivendo lo stesso nome.
///
/// Con azione 'recupera', [password] è la NUOVA password e [recupero] è il
/// codice mostrato alla registrazione: il server verifica il codice e, se
/// giusto, cambia la password e ne genera uno nuovo (quello vecchio smette
/// di funzionare).
Future<EsitoAccount> registratiOAccedi(
  Server server, {
  required String azione,
  required String nome,
  required String password,
  String? recupero,
}) async {
  try {
    final r = await server.post('/api/surrexi/account', {
      'azione': azione,
      'nome': nome,
      'password': password,
      if (recupero != null) 'recupero': recupero,
    });
    Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      return EsitoAccount(ok: false, errore: 'Il server risponde con errore ${r.statusCode}.');
    }
    if (r.statusCode == 200 && j['ok'] == true) {
      return EsitoAccount(
        ok: true,
        nome: j['nome'] as String?,
        sessione: j['sessione'] as String?,
        recupero: j['recupero'] as String?,
      );
    }
    return EsitoAccount(ok: false, errore: (j['errore'] as String?) ?? 'Errore ${r.statusCode}.');
  } catch (_) {
    return const EsitoAccount(ok: false, errore: 'Connessione non riuscita.');
  }
}

/// Revoca lato server la sessione passata (logout "vero": da quel momento
/// quel token non fa più accendere il pod). Va chiamata prima di
/// dimenticare la sessione in locale. Non lancia mai: un fallimento di rete
/// qui non deve impedire il logout locale.
Future<void> esciAccount(Server server, String sessione) async {
  if (sessione.isEmpty) return;
  try {
    await server.post('/api/surrexi/account-esci', {'sessione': sessione});
  } catch (_) {
    // Il logout locale prosegue comunque: la sessione scade da sola (vedi
    // SESSIONE_AEHTRA_TTL_MS sul server) anche se questa chiamata fallisce.
  }
}
