import 'dart:convert';

import 'package:http/http.dart' as http;

import 'jev_models.dart';

/// Cliente HTTP do gateway Jev/TypeSafe.
///
/// A chave de API do Jev NUNCA viaja para o cliente: fica apenas no gateway.
/// O cliente autentica-se com um JWT de sessão obtido em /v1/session.
class JevClient {
  final String baseUrl;
  final http.Client _http;

  JevClient({required this.baseUrl, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  /// Cria uma sessão anónima e devolve o JWT de sessão.
  Future<String> createSession({Duration timeout = const Duration(seconds: 15)}) async {
    final uri = Uri.parse('$baseUrl/v1/session');
    final response = await _http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
    ).timeout(timeout);
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw JevClientException(
        'Falha ao criar sessão (${response.statusCode})',
        code: response.statusCode.toString(),
      );
    }
    final data = _decodeMap(response.body);
    final token = data['token'] as String?;
    if (token == null || token.isEmpty) {
      throw const JevClientException('Sessão sem token', code: 'no_token');
    }
    return token;
  }

  /// Concede ou revoga consentimento para a sessão.
  Future<void> grantConsent({
    required String sessionToken,
    required JevConsentScope scope,
  }) async {
    final uri = Uri.parse('$baseUrl/v1/consent');
    final response = await _http.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $sessionToken',
      },
      body: jsonEncode({'scope': scope.value}),
    );
    if (response.statusCode != 200) {
      throw JevClientException(
        'Falha ao registar consentimento (${response.statusCode})',
        code: response.statusCode.toString(),
      );
    }
  }

  /// Devolve o estado do orçamento da sessão.
  Future<JevBudget> budget({required String sessionToken}) async {
    final uri = Uri.parse('$baseUrl/v1/budget');
    final response = await _http.get(
      uri,
      headers: {'Authorization': 'Bearer $sessionToken'},
    );
    if (response.statusCode != 200) {
      throw JevClientException(
        'Falha ao obter orçamento (${response.statusCode})',
        code: response.statusCode.toString(),
      );
    }
    return JevBudget.fromJson(_decodeMap(response.body));
  }

  /// Classifica um documento via Jev/TypeSafe (apenas com consentimento).
  /// Devolve [JevClassifyResponse] ou lança [JevClientException] em caso de
  /// erro de rede/resposta.
  Future<JevClassifyResponse> classify({
    required String sessionToken,
    required JevClassifyRequest request,
  }) async {
    final uri = Uri.parse('$baseUrl/v1/classify');
    final response = await _http.post(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $sessionToken',
      },
      body: jsonEncode(request.toJson()),
    );
    if (response.statusCode == 403) {
      throw const JevClientException(
        'Consentimento necessário',
        code: 'consent_required',
      );
    }
    if (response.statusCode == 429) {
      throw const JevClientException(
        'Limite ou orçamento excedido',
        code: 'rate_or_budget_limited',
      );
    }
    if (response.statusCode != 200) {
      throw JevClientException(
        'Falha na classificação (${response.statusCode})',
        code: response.statusCode.toString(),
      );
    }
    return JevClassifyResponse.fromJson(_decodeMap(response.body));
  }

  Map<String, dynamic> _decodeMap(String body) {
    return jsonDecode(body) as Map<String, dynamic>;
  }

  void dispose() {
    _http.close();
  }
}

class JevClientException implements Exception {
  final String message;
  final String? code;
  const JevClientException(this.message, {this.code});
  @override
  String toString() => 'JevClientException($code: $message)';
}
