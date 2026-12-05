import 'dart:io';
import 'package:surrexi/main.dart';
import 'package:surrexi/servizi/impostazioni.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

void main() {
  testWidgets('La chat precedente resta Surrexi e solo Allusive offre Riepilogo', (tester) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    PathProviderPlatform.instance = _Percorsi(Directory.systemTemp.createTempSync('foto').path);
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers.global/events']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    messenger.setMockMethodCallHandler(const MethodChannel('xyz.luan/audioplayers'), (call) async {
      if (call.method == 'create') {
        final id = call.arguments['playerId'];
        messenger.setMockMethodCallHandler(MethodChannel('xyz.luan/audioplayers/events/$id'), (_) async => null);
      }
      return null;
    });
    SharedPreferences.setMockInitialValues({
      'app-tutorial': '1',
      'app-versione-vista': kVersioneApp,
      'app-tema': 'scuro',
      'pod-chiave-admin': 'fixture',
      'app-conv-aperta': 'vecchia',
      'conv-indice': '["vecchia"]',
      'conv-vecchia': '{"id":"vecchia","messaggi":[{"io":true,"t":"Messaggio storico"}]}',
    });
    await tester.runAsync(() async {
      await tester.pumpWidget(const SurrexiApp());
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    expect(find.text('Messaggio storico'), findsOneWidget);
    expect(find.text('Riepilogo'), findsNothing);
    await tester.tap(find.byTooltip('Seleziona personalità: Surrexi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allusive').last);
    await tester.pumpAndSettle();
    expect(find.text('Riepilogo'), findsOneWidget);
    expect(find.text('Messaggio storico'), findsNothing);
    expect(find.text('Riaddestra'), findsNothing);
    expect(find.text('Sono Allusive.'), findsOneWidget);
    expect(find.text('Sono Surrexi.'), findsNothing);
    await tester.tap(find.byTooltip('Seleziona personalità: Allusive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Surrexi').last);
    await tester.pumpAndSettle();
    expect(find.text('Riepilogo'), findsNothing);
    await tester.tap(find.byTooltip('Seleziona personalità: Surrexi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mira').last);
    await tester.pumpAndSettle();
    expect(find.text('Sono Mira.'), findsOneWidget);
    expect(find.text('Riepilogo'), findsNothing);
    expect(find.text('Riaddestra'), findsNothing);
    expect(find.byTooltip('Allega'), findsOneWidget);
    await tester.tap(find.byTooltip('Allega'));
    await tester.pumpAndSettle();
    expect(find.text('Scatta una foto'), findsOneWidget);
    expect(find.text('Foto dalla galleria'), findsOneWidget);
    expect(find.text('File (PDF, Word, Excel, CSV, testo)'), findsOneWidget);
    await tester.tapAt(const Offset(400, 35));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
