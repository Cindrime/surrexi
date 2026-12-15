import 'package:surrexi_core/surrexi_core.dart';
import 'package:test/test.dart';

void main() {
  final lun = DateTime(2026, 12, 14, 10); // lunedì

  test('giorno e ora', () {
    final e = EventoCalendario.leggi('Mettimi in calendario il dentista giovedì alle 15', lun)!;
    expect(e.titolo, 'Dentista');
    expect(e.inizio, DateTime(2026, 12, 17, 15));
    expect(e.fine, DateTime(2026, 12, 17, 16));
    expect(e.domanda(lun), 'Aggiungo al calendario «Dentista», giovedì dalle 15:00 alle 16:00?');
  });

  test('intervallo e durata', () {
    final e = EventoCalendario.leggi('aggiungi al calendario riunione con Paolo domani dalle 9:30 alle 11', lun)!;
    expect(e.inizio, DateTime(2026, 12, 15, 9, 30));
    expect(e.fine, DateTime(2026, 12, 15, 11));
    expect(e.titolo, 'Riunione con Paolo');
    final d = EventoCalendario.leggi('crea un appuntamento: palestra venerdì alle 18 per 2 ore', lun)!;
    expect(d.fine.difference(d.inizio), const Duration(hours: 2));
    expect(d.titolo, 'Palestra');
  });

  test('tutto il giorno', () {
    final e = EventoCalendario.leggi('segna in agenda compleanno di Sara il 20 dicembre', lun)!;
    expect(e.tuttoIlGiorno, isTrue);
    expect(e.inizio, DateTime(2026, 12, 20));
    expect(e.quando(lun), contains('tutto il giorno'));
  });

  test('non è un evento', () {
    expect(EventoCalendario.leggi('cosa ho in calendario domani?', lun), isNull);
    expect(EventoCalendario.leggi('mettimi in calendario', lun), isNull);
    expect(EventoCalendario.leggi('ricordami alle 15 di chiamare Marco', lun), isNull);
  });
}
