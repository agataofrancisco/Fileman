import 'jev_client.dart';
import 'jev_models.dart';

/// Serviço de classificação comercial Jev/TypeSafe (beta, opt-in).
///
/// Regras de governança:
/// - Desligado por defeito (feature flag). Só fica disponível com opt-in
///   explícito do utilizador.
/// - Nunca envia imagem nem texto OCR sem consentimento concedido.
/// - A chave de API do Jev fica apenas no gateway; o cliente envia um JWT de
///   sessão.
/// - Orçamento por sessão: quando esgotado, a classificação comercial é
///   bloqueada e o cliente cai para a classificação local (regras).
/// - `deleteAuthorized` é sempre false: o Jev nunca autoriza eliminação.
class JevService {
  JevService({required this.baseUrl, JevClient? client})
      : _client = client ?? JevClient(baseUrl: baseUrl);

  /// URL do gateway Jev (configurável; sem chave de API no cliente).
  final String baseUrl;

  final JevClient _client;

  String? _sessionToken;
  bool _sessionReady = false;

  /// Feature flag: classificação comercial ligada/desligada.
  bool jevEnabled = false;

  /// Escopo de consentimento concedido.
  JevConsentScope consentScope = JevConsentScope.none;

  /// Conta as escolhas de consentimento, para ignorar respostas atrasadas.
  int _consentVersion = 0;

  /// Orçamento da sessão (obtido do gateway).
  JevBudget? _budget;

  /// Cria uma sessão anónima no gateway e guarda o JWT.
  /// Devolve true se a sessão estiver pronta para classificar.
  Future<bool> ensureSession() async {
    if (_sessionReady && _sessionToken != null) return true;
    try {
      _sessionToken = await _client.createSession();
      _sessionReady = true;
      return true;
    } catch (e) {
      _sessionReady = false;
      return false;
    }
  }

  /// Ativa/desativa a feature flag da classificação comercial.
  Future<void> setEnabled(bool enabled) async {
    jevEnabled = enabled;
    if (!enabled) await revokeConsent();
  }

  /// Concede consentimento para a sessão. Lança se o gateway não o registar,
  /// salvo se entretanto houve outra escolha.
  ///
  /// Uma escolha posterior (revogar, desligar ou outro escopo) prevalece sobre
  /// esta, mesmo que a resposta do gateway chegue depois.
  Future<void> grantConsent(JevConsentScope scope) async {
    final version = ++_consentVersion;
    try {
      await _ensureSessionReady();
      if (version != _consentVersion) return;
      await _client.grantConsent(sessionToken: _sessionToken!, scope: scope);
      if (version == _consentVersion) consentScope = scope;
    } catch (_) {
      if (version == _consentVersion) rethrow;
    }
  }

  /// Revoga o consentimento, com efeito local antes de qualquer pedido.
  Future<void> revokeConsent() async {
    _consentVersion++;
    consentScope = JevConsentScope.none;
    final token = _sessionToken;
    if (token == null) return;
    try {
      await _client.grantConsent(sessionToken: token, scope: JevConsentScope.none);
    } catch (_) {
      // Consentimento revogado localmente mesmo se o gateway falhar.
    }
  }

  /// Atualiza o orçamento a partir do gateway.
  Future<void> refreshBudget() async {
    await _ensureSessionReady();
    _budget = await _client.budget(sessionToken: _sessionToken!);
  }

  /// Classifica um documento via Jev/TypeSafe.
  ///
  /// Devolve null se a feature flag estiver desligada, se não houver sessão ou
  /// se a chamada ao gateway falhar (o chamador deve cair para o local).
  Future<JevClassifyResponse?> classifyDocument({
    required String fileRef,
    required String mime,
    required int sizeBytes,
    required String? modifiedAt,
    required String? sourceKind,
    String? ocrText,
    bool sendImage = false,
  }) async {
    if (!jevEnabled) return null;
    await _ensureSessionReady();
    final token = _sessionToken;
    if (token == null) return null;

    // Verifica consentimento localmente antes de enviar.
    if (sendImage && !consentScope.covers(JevConsentScope.image)) {
      return null;
    }
    if (ocrText != null && ocrText.isNotEmpty && !consentScope.covers(JevConsentScope.ocr)) {
      return null;
    }

    // Verifica orçamento antes de enviar.
    if (_budget != null && _budget!.exceeded) {
      return null;
    }

    final request = JevClassifyRequest(
      fileRef: fileRef,
      mime: mime,
      sizeBytes: sizeBytes,
      modifiedAt: modifiedAt,
      sourceKind: sourceKind,
      ocrText: ocrText,
      sendImage: sendImage,
    );

    try {
      final response = await _client.classify(sessionToken: token, request: request);
      await refreshBudget();
      return response;
    } catch (_) {
      // Falha de rede/fornecedor: não bloqueia o fluxo; o chamador usa o local.
      return null;
    }
  }

  bool get hasSession => _sessionReady && _sessionToken != null;

  JevConsentScope get consent => consentScope;

  int get spentCents => _budget?.spentCents ?? 0;
  int get limitCents => _budget?.limitCents ?? 0;
  int get remainingCents => _budget?.remainingCents ?? 0;
  bool get budgetExceeded => _budget?.exceeded ?? false;

  Future<void> _ensureSessionReady() async {
    if (!_sessionReady) {
      await ensureSession();
    }
  }

  void dispose() {
    _client.dispose();
  }
}

/// Instância partilhada (útil enquanto não há injeção de dependência completa).
final JevService jevService = JevService(
  baseUrl: const String.fromEnvironment(
    'JEV_GATEWAY_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080',
  ),
);
