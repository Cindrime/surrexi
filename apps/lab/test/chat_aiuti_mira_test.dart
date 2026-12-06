import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:surrexi/main.dart';
import 'package:surrexi/servizi/impostazioni.dart';

class _Percorsi extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  final String d;
  _Percorsi(this.d);
  @override
  Future<String?> getApplicationSupportPath() async => d;
  @override
  Future<String?> getApplicationDocumentsPath() async => d;
  @override
  Future<String?> getTemporaryPath() async => d;
}

/// Chat di Mira, dall'app intera: domande di approfondimento, titolo scritto da
/// Mira, coda dei messaggi senza rete e «Riassumi e continua» (6/12/2026).
void main() {
  testWidgets('aiuti di Mira e coda senza rete', (tester) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    PathProviderPlatform.instance = _Percorsi(Directory.systemTemp.createTempSync('aiuti').path);
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers.global/events']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers'), (call) async {
      if (call.method == 'create') {
        messenger.setMockMethodCallHandler(MethodChannel('xyz.luan/audioplayers/events/${call.arguments['playerId']}'), (_) async => null);
      }
      return null;
    });
    SharedPreferences.setMockInitialValues({
      'app-tutorial': '1',
      'app-versione-vista': kVersioneApp,
      'chat-personalita': 'surrexi2',
    });

    var online = true;
    final domande = <String>[]; // messaggi della chat arrivati a Mira, in ordine
    final aiuti = <String>[];
    http.StreamedResponse risposta(String testo) => http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode({'choices': [{'message': {'content': testo}}]}))), 200,
        headers: {'content-type': 'application/json', 'x-surrexi-personalita': 'surrexi2'});
    final client = MockClient.streaming((req, corpo) async {
      if (!online) throw const SocketException('Failed host lookup');
      if (req.url.path.endsWith('/salute')) {
        return http.StreamedResponse(Stream.value(utf8.encode('{"pronto":true,"acceso":true}')), 200,
            headers: {'content-type': 'application/json'});
      }
      if (!req.url.path.endsWith('/chat-qwen4')) return http.StreamedResponse(const Stream.empty(), 404);
      final dati = jsonDecode(await corpo.bytesToString()) as Map<String, dynamic>;
      final c = '${(dati['messages'] as List).last['content']}';
      if (c.startsWith('Proponi 3 domande')) {
        aiuti.add('seguito');
        return risposta('["Come la conservo?", "Posso usare la pancetta?"]');
      }
      if (c.startsWith('Scrivi il titolo')) {
        aiuti.add('titolo');
        return risposta('Titolo: "Carbonara romana".');
      }
      if (c.startsWith('Riassumi questa conversazione')) {
        aiuti.add('riassunto');
        expect(c, contains('carbonara'));
        return risposta('Si parlava della carbonara: guanciale, uova, pecorino.');
      }
      if (c.startsWith('Sei la memoria personale')) return risposta('[]');
      // L'ultima domanda della chat è l'ultimo messaggio dell'utente.
      domande.add(c);
      return risposta('Ecco: $c');
    });

    Future<void> aspetta([int giri = 12]) async {
      for (var i = 0; i < giri; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 120));
      }
    }

    Future<void> scrivi(String testo) async {
      await tester.enterText(find.byType(TextField).last, testo);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Invia'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await aspetta();
    }

    await tester.runAsync(() => http.runWithClient(() async {
          await tester.pumpWidget(const SurrexiApp());
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }, () => client));
    await tester.pump();
    expect(find.byTooltip('Seleziona personalità: Mira'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> conv() {
      final id = prefs.getString('app-conv-aperta')!;
      return jsonDecode(prefs.getString('conv-$id')!) as Map<String, dynamic>;
    }

    // 1. Risposta, domande di approfondimento cliccabili e titolo scritto da Mira.
    await scrivi('Come si fa la carbonara?');
    expect(domande, ['Come si fa la carbonara?']);
    expect(find.textContaining('Ecco: Come si fa la carbonara?'), findsOneWidget);
    expect(find.text('Come la conservo?'), findsOneWidget);
    expect(find.text('Posso usare la pancetta?'), findsOneWidget);
    expect(aiuti, ['seguito', 'titolo']);
    expect(conv()['titolo'], 'Carbonara romana');

    await tester.runAsync(() async {
      await tester.tap(find.text('Come la conservo?'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await aspetta();
    expect(domande.last, 'Come la conservo?');
    // Le proposte restano solo sotto l'ultima risposta (il finto Mira ripropone la stessa),
    // e quella appena fatta non torna tra le proposte.
    expect(find.text('Posso usare la pancetta?'), findsOneWidget);
    expect(find.text('Come la conservo?'), findsOneWidget, reason: 'solo la bolla della domanda');
    expect(aiuti.where((a) => a == 'titolo'), hasLength(1), reason: 'il titolo si chiede una volta sola');

    // 2. Senza rete il messaggio va in coda (anche il primo, quando l'app non sa ancora di essere offline).
    online = false;
    await scrivi('Quanto guanciale per 4?');
    expect(find.text('Quanto guanciale per 4?'), findsOneWidget);
    expect(find.textContaining('In coda'), findsOneWidget);
    expect(find.textContaining('non è connesso'), findsNothing, reason: 'niente errore: il messaggio aspetta');
    await scrivi('E il pecorino?');
    expect(find.textContaining('In coda'), findsNWidgets(2));
    expect(prefs.getString('coda-offline'), contains('E il pecorino?'));
    expect(domande, hasLength(2));

    // Torna la rete: partono da soli, nell'ordine in cui erano stati scritti.
    expect(find.textContaining('2 messaggi in coda partono da soli'), findsOneWidget);
    online = true;
    // Il controllo parte ogni 15 secondi (timer vero: la coda è nata durante un tocco reale).
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 16)));
    await aspetta(30);
    expect(domande.sublist(2), ['Quanto guanciale per 4?', 'E il pecorino?']);
    expect(find.textContaining('In coda'), findsNothing);
    expect(find.textContaining('Ecco: E il pecorino?'), findsOneWidget);
    expect(jsonDecode(prefs.getString('coda-offline')!), isEmpty);
    final testi = [for (final m in conv()['messaggi'] as List) m['t']];
    expect(testi.where((t) => t == 'Quanto guanciale per 4?'), hasLength(1));

    // 3. Riassumi e continua: chat nuova che parte dal riassunto; la vecchia resta.
    final vecchia = prefs.getString('app-conv-aperta');
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Riassumi e continua'));
    await tester.tap(find.text('Riassumi e continua'));
    await aspetta(20);
    expect(aiuti, contains('riassunto'));
    expect(prefs.getString('app-conv-aperta'), isNot(vecchia));
    expect(prefs.getString('conv-$vecchia'), contains('E il pecorino?'));
    final nuova = conv();
    expect(nuova['titolo'], 'Seguito · Carbonara romana');
    expect(domande.last, startsWith('Continuiamo la conversazione «Carbonara romana»'));
    expect(domande.last, contains('guanciale, uova, pecorino'));
    expect(find.textContaining('E il pecorino?'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
