import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:surrexi/servizi/condividi.dart';
import 'package:surrexi/servizi/strumenti_mira.dart';
import 'package:surrexi_core/surrexi_core.dart';

void main() {
  test('riconosce Mappe, Messaggi, WhatsApp e Mail', () {
    final m = AzioneApp.riconosci('Portami alla stazione centrale di Milano');
    expect(m?.tipo, TipoApp.mappe);
    expect(m?.chi, 'stazione centrale di Milano');
    expect(m!.indirizzo().toString(), contains('maps.apple.com/?daddr=stazione+centrale+di+Milano'));
    expect(AzioneApp.riconosci('come arrivo a Piazza Duomo?')?.chi, 'Piazza Duomo');

    final s = AzioneApp.riconosci('scrivi a Marco che arrivo tra dieci minuti');
    expect(s?.tipo, TipoApp.messaggio);
    expect(s?.chi, 'Marco');
    expect(s?.cosa, 'arrivo tra dieci minuti');
    expect(s!.indirizzo('Arrivo tra 10 minuti!').toString(), 'sms:&body=Arrivo%20tra%2010%20minuti!');

    expect(AzioneApp.riconosci('manda un whatsapp a Giulia per dirle che la cena è alle 8')?.tipo, TipoApp.whatsapp);
    final e = AzioneApp.riconosci('scrivi una mail a anna@esempio.it per chiedere le ferie di agosto');
    expect(e?.tipo, TipoApp.email);
    final u = e!.indirizzo('Oggetto: Ferie di agosto\n\nCiao Anna, ...');
    expect(u.scheme, 'mailto');
    expect(u.path, 'anna@esempio.it');
    expect(u.toString(), contains('subject=Ferie%20di%20agosto'));

    expect(AzioneApp.riconosci('Chi era Garibaldi?'), isNull);
    expect(AzioneApp.riconosci('scrivi una poesia sul mare'), isNull);
  });

  test('capisce di che giorni parla la domanda sul calendario', () {
    final sabato = DateTime(2026, 12, 5, 15); // sabato 5 dicembre 2026
    expect(CalendarioTelefono.riguarda('Cosa ho domani?'), isTrue);
    expect(CalendarioTelefono.riguarda('Che tempo fa domani?'), isFalse);
    expect(CalendarioTelefono.intervallo('cosa ho domani', sabato), (DateTime(2026, 12, 6), DateTime(2026, 12, 7)));
    expect(CalendarioTelefono.intervallo('impegni di oggi', sabato), (DateTime(2026, 12, 5), DateTime(2026, 12, 6)));
    expect(CalendarioTelefono.intervallo('riunioni di martedì', sabato), (DateTime(2026, 12, 8), DateTime(2026, 12, 9)));
    expect(CalendarioTelefono.intervallo('la prossima settimana sono libero?', sabato), (DateTime(2026, 12, 7), DateTime(2026, 12, 14)));
    expect(CalendarioTelefono.intervallo('agenda', sabato), (DateTime(2026, 12, 5), DateTime(2026, 12, 12)));
    expect(CalendarioTelefono.perModello('Cosa ho domani?', 'x'), contains('Considera questo estratto del file calendario'));
  });

  test('richieste salvate con la barra', () async {
    final r = RichiesteSalvate(ArchivioInMemoria());
    expect(r.cerca('/em').map((x) => x.nome), ['email']);
    expect(r.cerca('ciao'), isEmpty);
    expect(r.cerca('/email e poi'), isEmpty);
    await r.aggiungi('/Saluto', 'Scrivi un saluto per ');
    expect(r.cerca('/sal').single.testo, 'Scrivi un saluto per ');
    await r.togli('email');
    expect(r.cerca('/em'), isEmpty);
  });

  test('interruzione a voce: ignora l\'eco della risposta', () {
    const risposta = 'Domani a Milano ci saranno nuvole e qualche pioggia nel pomeriggio.';
    expect(InterruzioneVoce.vera('domani a Milano ci saranno nuvole', risposta), isFalse);
    expect(InterruzioneVoce.vera('ok', risposta), isFalse);
    expect(InterruzioneVoce.vera('e invece per sabato prossimo', risposta), isTrue);
    expect(InterruzioneVoce.vera('aspetta', risposta), isTrue);
  });

  test('backup e statistiche delle chat', () async {
    final a = Conversazioni(ArchivioInMemoria());
    final ora = DateTime(2026, 12, 6, 10).millisecondsSinceEpoch;
    await a.salva(Conversazione('1', 'Prima', ora, ora, const [
      MessaggioSalvato(true, 'ciao', foto: 2),
      MessaggioSalvato(false, 'Ciao!', domanda: 'ciao', ms: 1000),
      MessaggioSalvato(true, 'come va'),
      MessaggioSalvato(false, 'Bene', domanda: 'come va', ms: 3000),
    ], personalita: 'surrexi2'));
    final testo = BackupChat.crea(a);
    final b = Conversazioni(ArchivioInMemoria());
    final (nuove, gia) = await BackupChat.importa(b, Uint8List.fromList(utf8.encode(testo)));
    expect((nuove, gia), (1, 0));
    expect(b.leggi('1')?.messaggi.length, 4);
    expect(await BackupChat.importa(b, Uint8List.fromList(utf8.encode(testo))), (0, 1));
    expect(() => BackupChat.importa(b, Uint8List.fromList(utf8.encode('{"x":1}'))), throwsFormatException);

    final s = Statistiche.calcola(b.elenco(), adesso: DateTime(2026, 12, 6, 18));
    expect(s.domande, 2);
    expect(s.foto, 2);
    expect(s.mediaMs, 2000);
    expect(s.ultimiGiorni.last, 2);
    expect(s.oraPreferita, 10);
    expect(s.perPersonalita['Mira'], 2);
  });

  test('legge il pacco di Condividi con Mira dagli Appunti', () async {
    expect(RicevitoreCondivisioni.daAppunti('ciao'), isNull);
    final foto = base64Encode([1, 2, 3]);
    final pdf = base64Encode(utf8.encode('testo'));
    final c = RicevitoreCondivisioni.daAppunti(jsonEncode({
      'surrexi-condividi': 1,
      'testo': 'https://esempio.it',
      'foto': [foto],
      'file': {'nome': 'nota.txt', 'dati': pdf},
    }))!;
    expect(c.testo, 'https://esempio.it');
    expect(c.foto.single, [1, 2, 3]);
    expect(c.file?.nome, 'nota.txt');
    final solo = await RicevitoreCondivisioni.leggi(Uri.parse('surrexi://condividi?testo=Leggi%20questo'));
    expect(solo?.testo, 'Leggi questo');
    expect(await RicevitoreCondivisioni.leggi(Uri.parse('https://esempio.it')), isNull);
  });
}
