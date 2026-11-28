/// Modelos de requisição/resposta para o gateway Jev/TypeSafe.
///
/// Todos os campos são intencionalmente mínimos: não são enviados caminhos
/// reais do dispositivo, nem dados pessoais além do que o utilizador
/// consentiu explicitamente.

class JevClassifyRequest {
  final String fileRef;
  final String? mime;
  final int? sizeBytes;
  final String? modifiedAt;
  final String? sourceKind;
  final String? ocrText; // apenas com consentimento
  final bool sendImage; // opt-in explícito de envio de imagem

  const JevClassifyRequest({
    required this.fileRef,
    this.mime,
    this.sizeBytes,
    this.modifiedAt,
    this.sourceKind,
    this.ocrText,
    this.sendImage = false,
  });

  Map<String, dynamic> toJson() {
    return {
      'fileRef': fileRef,
      if (mime != null) 'mime': mime,
      if (sizeBytes != null) 'sizeBytes': sizeBytes,
      if (modifiedAt != null) 'modifiedAt': modifiedAt,
      if (sourceKind != null) 'sourceKind': sourceKind,
      if (ocrText != null) 'ocrText': ocrText,
      'sendImage': sendImage,
    };
  }
}

class JevClassifyResponse {
  final String fileRef;
  final String status; // classified | unknown | failed | pending
  final String category;
  final String? subcategory;
  final double? confidence;
  final bool sensitive;
  final String suggestedView;
  final String modelId;
  final String taxonomyVersion;
  final List<String> reasonCodes;
  final bool deleteAuthorized; // sempre false

  const JevClassifyResponse({
    required this.fileRef,
    required this.status,
    required this.category,
    this.subcategory,
    this.confidence,
    required this.sensitive,
    required this.suggestedView,
    required this.modelId,
    required this.taxonomyVersion,
    this.reasonCodes = const [],
    this.deleteAuthorized = false,
  });

  factory JevClassifyResponse.fromJson(Map<String, dynamic> json) {
    return JevClassifyResponse(
      fileRef: (json['fileRef'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'unknown',
      category: (json['category'] as String?) ?? 'unknown',
      subcategory: json['subcategory'] as String?,
      confidence: (json['confidence'] as num?)?.toDouble(),
      sensitive: json['sensitive'] == true,
      suggestedView: (json['suggestedView'] as String?) ?? 'review',
      modelId: (json['modelId'] as String?) ?? 'local-fallback-rules',
      taxonomyVersion: (json['taxonomyVersion'] as String?) ?? '1.0.0',
      reasonCodes: (json['reasonCodes'] as List<dynamic>?)
          ?.whereType<String>()
          .toList()
          ?? const [],
      deleteAuthorized: json['deleteAuthorized'] == true,
    );
  }
}

class JevBudget {
  final String sessionId;
  final int spentCents;
  final int limitCents;
  final int remainingCents;
  final bool exceeded;

  const JevBudget({
    required this.sessionId,
    required this.spentCents,
    required this.limitCents,
    required this.remainingCents,
    required this.exceeded,
  });

  factory JevBudget.fromJson(Map<String, dynamic> json) {
    return JevBudget(
      sessionId: (json['sessionId'] as String?) ?? '',
      spentCents: (json['spentCents'] as num?)?.toInt() ?? 0,
      limitCents: (json['limitCents'] as num?)?.toInt() ?? 0,
      remainingCents: (json['remainingCents'] as num?)?.toInt() ?? 0,
      exceeded: json['exceeded'] == true,
    );
  }
}

/// Escopo de consentimento para envio ao fornecedor comercial (Jev/TypeSafe).
enum JevConsentScope {
  none,
  ocr,
  image,
}

extension JevConsentScopeExtension on JevConsentScope {
  String get value {
    switch (this) {
      case JevConsentScope.none:
        return 'none';
      case JevConsentScope.ocr:
        return 'ocr';
      case JevConsentScope.image:
        return 'image';
    }
  }

  /// Indica se este escopo cobre o [required].
  bool covers(JevConsentScope required) {
    return index >= required.index;
  }
}
