import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:livre/features/jev/jev_client.dart';
import 'package:livre/features/jev/jev_models.dart';
import 'package:livre/features/jev/jev_service.dart';
import 'package:livre/features/ocr/classification_screen.dart';
import 'package:livre/features/ocr/ocr_service.dart';

const _uri = 'content://media/external/images/media/42';
const _hint = 'Escolha «Texto OCR» para permitir o envio do texto.';
const _grantError = 'Não foi possível registar o consentimento.';

class _FakeOcrService implements OcrService {
  @override
  Future<OcrResult> recognizeTextFromUri(
    String contentUri, {
    bool isPdf = false,
  }) async =>
      const OcrResult(success: true, text: 'authorised text');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late List<http.Request> requests;
  late bool consentFails;
  Completer<void>? consentGate;
  late JevService service;

  setUp(() {
    requests = [];
    consentFails = false;
    consentGate = null;
    service = JevService(
      baseUrl: 'http://gateway.test',
      client: JevClient(
        baseUrl: 'http://gateway.test',
        httpClient: MockClient((request) async {
          requests.add(request);
          switch (request.url.path) {
            case '/v1/session':
              return http.Response('{"token":"t"}', 201);
            case '/v1/consent':
              await consentGate?.future;
              if (consentFails) throw http.ClientException('offline');
              return http.Response('{}', 200);
            case '/v1/classify':
              return http.Response('{"category":"receipt"}', 200);
            default:
              return http.Response('{"limitCents":200}', 200);
          }
        }),
      ),
    );
  });

  List<http.Request> sentTo(String path) =>
      requests.where((r) => r.url.path == path).toList();

  Future<void> openScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ClassificationScreen(
          initialUri: _uri,
          jevService: service,
          ocrService: _FakeOcrService(),
        ),
      ),
    );
    await tester.tap(find.text('Extrair texto (OCR local)'));
    await tester.pumpAndSettle();
  }

  Finder classifyButton() => find.ancestor(
        of: find.text('Classificar via Jev/TypeSafe'),
        matching: find.bySubtype<ElevatedButton>(),
      );

  bool classifyEnabled(WidgetTester tester) =>
      tester.widget<ElevatedButton>(classifyButton()).enabled;

  bool chipSelected(WidgetTester tester, String label) =>
      tester.widget<FilterChip>(find.widgetWithText(FilterChip, label)).selected;

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(FilterChip, label));
    await tester.pumpAndSettle();
  }

  testWidgets('cannot classify before consenting to send text', (tester) async {
    await service.setEnabled(true);
    await openScreen(tester);

    expect(classifyEnabled(tester), isFalse);
    expect(find.text(_hint), findsOneWidget);

    await tester.tap(classifyButton(), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
  });

  testWidgets('classifying sends the text without the URI or a new consent',
      (tester) async {
    await service.setEnabled(true);
    await openScreen(tester);
    await choose(tester, 'Texto OCR');
    expect(find.text(_hint), findsNothing);

    await tester.tap(classifyButton());
    await tester.pumpAndSettle();

    expect(sentTo('/v1/consent'), hasLength(1));
    final body =
        jsonDecode(sentTo('/v1/classify').single.body) as Map<String, dynamic>;
    expect(body['ocrText'], 'authorised text');
    expect(body['fileRef'], 'ocr-local');
    expect(requests.where((r) => r.body.contains(_uri)), isEmpty);
    expect(find.text('receipt'), findsOneWidget);
  });

  testWidgets('shows the scope already granted when reopened', (tester) async {
    await service.setEnabled(true);
    await service.grantConsent(JevConsentScope.ocr);
    await openScreen(tester);

    expect(chipSelected(tester, 'Texto OCR'), isTrue);
    expect(chipSelected(tester, 'Nenhum'), isFalse);
  });

  testWidgets('choosing Nenhum revokes even when offline', (tester) async {
    await service.setEnabled(true);
    await service.grantConsent(JevConsentScope.ocr);
    await openScreen(tester);
    consentFails = true;

    await choose(tester, 'Nenhum');

    expect(chipSelected(tester, 'Nenhum'), isTrue);
    expect(classifyEnabled(tester), isFalse);
    expect(jsonDecode(sentTo('/v1/consent').last.body), {'scope': 'none'});
  });

  testWidgets('revoking does not wait for the gateway', (tester) async {
    await service.setEnabled(true);
    await service.grantConsent(JevConsentScope.ocr);
    await openScreen(tester);
    final gate = consentGate = Completer<void>();

    await tester.tap(find.widgetWithText(FilterChip, 'Nenhum'));
    await tester.pump();
    expect(chipSelected(tester, 'Nenhum'), isTrue);
    expect(classifyEnabled(tester), isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('reports a failed grant and keeps Nenhum', (tester) async {
    await service.setEnabled(true);
    await openScreen(tester);
    consentFails = true;

    await choose(tester, 'Texto OCR');

    expect(find.text(_grantError), findsOneWidget);
    expect(chipSelected(tester, 'Nenhum'), isTrue);
    expect(classifyEnabled(tester), isFalse);
  });

  testWidgets('turning Jev off updates the screen and revokes', (tester) async {
    await service.setEnabled(true);
    await service.grantConsent(JevConsentScope.ocr);
    await openScreen(tester);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(find.text('Classificar via Jev/TypeSafe'), findsNothing);
    expect(service.consentScope, JevConsentScope.none);
    expect(jsonDecode(sentTo('/v1/consent').last.body), {'scope': 'none'});
  });
}
