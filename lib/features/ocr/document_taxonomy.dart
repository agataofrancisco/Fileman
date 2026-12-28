import 'package:livre/domain/entities/classification.dart';
import 'package:livre/features/receipts/receipt_recognizer.dart';

enum DocumentCategory {
  invoice,
  receipt,
  contract,
  idDocument,
  bankStatement,
  other,
}

/// Resultado da classificação de documentos baseada em regras determinísticas.
///
/// Não é um modelo de IA: a categoria é decidida por palavras-chave no texto
/// extraído via OCR local. São usadas apenas para sugestão; o utilizador decide
/// a categoria final. `deleteAuthorized` é sempre false (a classificação nunca
/// autoriza eliminação).
class DocumentClassification {
  final DocumentCategory category;
  final String? subcategory;
  /// Confiança heurística (0.0 a 1.0) da regra determinística.
  final double confidence;
  final List<String> reasonCodes;
  final String taxonomyVersion;

  const DocumentClassification({
    required this.category,
    this.subcategory,
    required this.confidence,
    this.reasonCodes = const [],
    this.taxonomyVersion = localRulesVersion,
  });

  String get categoryLabel {
    switch (category) {
      case DocumentCategory.invoice:
        return 'Fatura';
      case DocumentCategory.receipt:
        return 'Recibo';
      case DocumentCategory.contract:
        return 'Contrato';
      case DocumentCategory.idDocument:
        return 'Documento de identificação';
      case DocumentCategory.bankStatement:
        return 'Extrato bancário';
      case DocumentCategory.other:
        return 'Outro';
    }
  }

  /// Converte para a entidade [Classification] usada pelo relatório/Jev.
  Classification toClassification({
    required String fileId,
    required String modelId,
  }) {
    return Classification(
      id: '${fileId}_${DateTime.now().millisecondsSinceEpoch}',
      fileId: fileId,
      taxonomyVersion: taxonomyVersion,
      modelId: modelId,
      inputFingerprint: '', // preenchido pelo chamador quando houver hash
      category: categoryLabel,
      subcategory: subcategory,
      confidence: confidence,
      sensitiveFlag: isSensitive,      source: ClassificationSource.local,
      status: confidence >= 0.6
          ? ClassificationStatus.classified
          : ClassificationStatus.unknown,
      analyzedAt: DateTime.now(),
      reasonCodes: reasonCodes,
      deleteAuthorized: false, // regra de negócio: classificação nunca autoriza eliminação
    );
  }

  /// Indica se o documento é considerado sensível (identificação ou bancário).
  bool get isSensitive =>
      category == DocumentCategory.idDocument ||
      category == DocumentCategory.bankStatement;
}

/// Taxonomia de documentos baseada em regras determinísticas (palavras-chave).
class DocumentTaxonomy {
  static const String _version = localRulesVersion;

  /// Classifica um texto extraído via OCR local.
  ///
  /// Regras em português de Angola (pt-AO) e inglês. Sem chamada à rede, sem
  /// modelo de linguagem, sem fornecedor comercial de IA.
  static DocumentClassification classify(String text) {
    // Um comprovativo digital fala em "conta" e "banco": sem esta regra seria
    // contado como extracto.
    final receipt = matchReceiptText(text);
    if (receipt != null) {
      return DocumentClassification(
        category: DocumentCategory.receipt,
        confidence: 0.9,
        reasonCodes: [receipt.reasonCode],
      );
    }

    final lowered = text.toLowerCase();
    final reasonCodes = <String>[];

    final invoiceScore = _keywordScore(lowered, _invoiceKeywords);
    final receiptScore = _keywordScore(lowered, _receiptKeywords);
    final contractScore = _keywordScore(lowered, _contractKeywords);
    final idScore = _keywordScore(lowered, _idKeywords);
    final bankScore = _keywordScore(lowered, _bankKeywords);

    final scores = <DocumentCategory, double>{
      DocumentCategory.invoice: invoiceScore,
      DocumentCategory.receipt: receiptScore,
      DocumentCategory.contract: contractScore,
      DocumentCategory.idDocument: idScore,
      DocumentCategory.bankStatement: bankScore,
    };

    final best = scores.entries.reduce((a, b) => a.value > b.value ? a : b);
    final bestScore = best.value;

    if (bestScore <= 0) {
      return DocumentClassification(
        category: DocumentCategory.other,
        confidence: 0.0,
        reasonCodes: ['no-keywords-matched'],
        taxonomyVersion: _version,
      );
    }

    reasonCodes.add('matched-${best.key}');

    DocumentCategory category;
    double confidence;
    String? subcategory;

    if (best.key == DocumentCategory.invoice && invoiceScore >= receiptScore) {
      category = DocumentCategory.invoice;
      confidence = _confidenceFromScore(invoiceScore);
      subcategory = _detectInvoiceSubcategory(lowered);
      reasonCodes.add('fatura-detectada');
    } else if (best.key == DocumentCategory.receipt) {
      category = DocumentCategory.receipt;
      confidence = _confidenceFromScore(receiptScore);
      subcategory = _detectReceiptSubcategory(lowered);
      reasonCodes.add('recibo-detectado');
    } else if (best.key == DocumentCategory.contract) {
      category = DocumentCategory.contract;
      confidence = _confidenceFromScore(contractScore);
      reasonCodes.add('contrato-detectado');
    } else if (best.key == DocumentCategory.idDocument) {
      category = DocumentCategory.idDocument;
      confidence = _confidenceFromScore(idScore);
      reasonCodes.add('identificacao-detectada');
    } else if (best.key == DocumentCategory.bankStatement) {
      category = DocumentCategory.bankStatement;
      confidence = _confidenceFromScore(bankScore);
      reasonCodes.add('extrato-detectado');
    } else {
      category = DocumentCategory.other;
      confidence = 0.0;
    }

    return DocumentClassification(
      category: category,
      subcategory: subcategory,
      confidence: confidence,
      reasonCodes: reasonCodes,
      taxonomyVersion: _version,
    );
  }

  static double _keywordScore(String text, List<String> keywords) {
    var matches = 0;
    for (final kw in keywords) {
      if (text.contains(kw.toLowerCase())) matches++;
    }
    return matches / keywords.length;
  }

  static double _confidenceFromScore(double score) {
    // Mapeia a proporção de palavras-chave encontradas para confiança heurística.
    if (score >= 0.75) return 0.9;
    if (score >= 0.5) return 0.75;
    if (score >= 0.33) return 0.6;
    return 0.5;
  }

  static String? _detectInvoiceSubcategory(String text) {
    if (text.contains('gua') || text.contains('agua') || text.contains('electricidade') || text.contains('luz')) {
      return 'Serviços públicos';
    }
    if (text.contains('tele') || text.contains('internet') || text.contains('tv ')) {
      return 'Telecomunicações';
    }
    return null;
  }

  static String? _detectReceiptSubcategory(String text) {
    if (text.contains('super') || text.contains('mercado') || text.contains('mercearia')) {
      return 'Alimentação';
    }
    if (text.contains('combust') || text.contains('gasolina') || text.contains('gasóleo')) {
      return 'Combustível';
    }
    return null;
  }

  static const _invoiceKeywords = [
    'fatura', 'invoice', 'factura', 'nif', 'contribuinte',
    'valor total', 'total', 'emitida em', 'data',
  ];
  static const _receiptKeywords = [
    'recibo', 'receipt', 'talão', 'talao', 'pagamento', 'troco',
  ];
  static const _contractKeywords = [
    'contrato', 'contract', 'cláusula', 'clausula', 'parte', 'assina',
    'vigência', 'vigencia', 'prazo',
  ];
  static const _idKeywords = [
    'bilhete', 'identidade', 'cartão', 'cartao', 'passaporte', 'numero',
    'emissao', 'validade',
  ];
  static const _bankKeywords = [
    'extrato', 'statement', 'saldo', 'movimento', 'transferência',
    'transferencia', 'conta', 'banco',
  ];
}
