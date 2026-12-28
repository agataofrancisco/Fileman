import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:livre/features/jev/jev_client.dart';
import 'package:livre/features/jev/jev_models.dart';
import 'package:livre/features/jev/jev_service.dart';

void main() {
  late List<String> scopes;
  late Future<http.Response> Function(String scope) onConsent;
  late int sessions;
  late JevService service;

  setUp(() {
    scopes = [];
    sessions = 0;
    onConsent = (_) async => http.Response('{}', 200);
    service = JevService(
      baseUrl: 'http://gateway.test',
      client: JevClient(
        baseUrl: 'http://gateway.test',
        httpClient: MockClient((request) async {
          if (request.url.path == '/v1/session') {
            sessions++;
            return http.Response('{"token":"t"}', 201);
          }
          final scope = (jsonDecode(request.body) as Map)['scope'] as String;
          scopes.add(scope);
          return onConsent(scope);
        }),
      ),
    );
  });

  test('applies the scope once the gateway accepts it', () async {
    await service.grantConsent(JevConsentScope.ocr);

    expect(service.consentScope, JevConsentScope.ocr);
    expect(scopes, ['ocr']);
  });

  test('keeps the current scope when the gateway refuses', () async {
    onConsent = (_) async => http.Response('', 500);

    await expectLater(
      service.grantConsent(JevConsentScope.ocr),
      throwsA(isA<JevClientException>()),
    );
    expect(service.consentScope, JevConsentScope.none);
  });

  test('a refused change keeps the scope already granted', () async {
    await service.grantConsent(JevConsentScope.ocr);
    onConsent = (_) async => http.Response('', 500);

    await expectLater(
      service.grantConsent(JevConsentScope.image),
      throwsA(isA<JevClientException>()),
    );
    expect(service.consentScope, JevConsentScope.ocr);
  });

  test('a late failure of a replaced grant is not reported', () async {
    final grantResponse = Completer<http.Response>();
    onConsent = (scope) => scope == 'ocr'
        ? grantResponse.future
        : Future.value(http.Response('{}', 200));

    final grant = service.grantConsent(JevConsentScope.ocr);
    await pumpEventQueue();
    await service.revokeConsent();
    grantResponse.complete(http.Response('', 500));

    await expectLater(grant, completes);
    expect(service.consentScope, JevConsentScope.none);
  });

  test('revokes locally when the gateway is unreachable', () async {
    await service.grantConsent(JevConsentScope.ocr);
    onConsent = (_) async => throw http.ClientException('offline');

    await service.revokeConsent();

    expect(service.consentScope, JevConsentScope.none);
  });

  test('does not open a session just to revoke', () async {
    await service.revokeConsent();

    expect(sessions, 0);
    expect(scopes, isEmpty);
  });

  test('turning Jev off revokes at once and tells the gateway', () async {
    await service.setEnabled(true);
    await service.grantConsent(JevConsentScope.ocr);

    final pending = service.setEnabled(false);
    expect(service.jevEnabled, isFalse);
    expect(service.consentScope, JevConsentScope.none);

    await pending;
    expect(scopes, ['ocr', 'none']);
  });

  test('a late grant does not undo a revocation', () async {
    final grantResponse = Completer<http.Response>();
    onConsent = (scope) => scope == 'ocr'
        ? grantResponse.future
        : Future.value(http.Response('{}', 200));

    final grant = service.grantConsent(JevConsentScope.ocr);
    await pumpEventQueue();
    expect(scopes, ['ocr']);
    await service.revokeConsent();
    grantResponse.complete(http.Response('{}', 200));
    await grant;

    expect(service.consentScope, JevConsentScope.none);
  });

  test('a revocation stops a grant still waiting for the session', () async {
    final grant = service.grantConsent(JevConsentScope.ocr);
    await service.revokeConsent();
    await grant;

    expect(service.consentScope, JevConsentScope.none);
    expect(scopes, isEmpty);
  });
}
