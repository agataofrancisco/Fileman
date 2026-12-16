import 'file_date.dart';

/// Metadados locais de classificação de um comprovativo.
///
/// Guardamos apenas categoria, data de pagamento, confiança e motivo. O
/// conteúdo do documento e o texto extraído nunca são persistidos. A
/// classificação sugere; nunca autoriza eliminação.
class ReceiptRecord {
  final String fileId;
  final String category;
  final DateTime? paymentDate;
  final double confidence;
  final List<String> reasonCodes;
  final String taxonomyVersion;
  final bool dateCorrectedByUser;
  final DateTime updatedAt;

  const ReceiptRecord({
    required this.fileId,
    required this.category,
    this.paymentDate,
    required this.confidence,
    this.reasonCodes = const [],
    this.taxonomyVersion = 'local-rules-v1',
    this.dateCorrectedByUser = false,
    required this.updatedAt,
  });

  bool get isReceipt => category == 'receipt';

  /// Seis meses de calendário desde o pagamento, no fuso local.
  DateTime? get eligibleFrom =>
      paymentDate == null ? null : addCalendarMonths(paymentDate!, 6);

  /// Elegível quando o dia atual já alcançou os seis meses de calendário.
  bool isEligible(DateTime now) {
    final from = eligibleFrom;
    if (from == null) return false;
    return compareDateOnly(from, now) <= 0;
  }

  ReceiptRecord copyWith({
    String? category,
    DateTime? paymentDate,
    double? confidence,
    List<String>? reasonCodes,
    String? taxonomyVersion,
    bool? dateCorrectedByUser,
    DateTime? updatedAt,
  }) {
    return ReceiptRecord(
      fileId: fileId,
      category: category ?? this.category,
      paymentDate: paymentDate ?? this.paymentDate,
      confidence: confidence ?? this.confidence,
      reasonCodes: reasonCodes ?? this.reasonCodes,
      taxonomyVersion: taxonomyVersion ?? this.taxonomyVersion,
      dateCorrectedByUser:
          dateCorrectedByUser ?? this.dateCorrectedByUser,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'fileId': fileId,
      'category': category,
      'paymentDate': paymentDate?.millisecondsSinceEpoch,
      'confidence': confidence,
      'reasonCodes': reasonCodes,
      'taxonomyVersion': taxonomyVersion,
      'dateCorrectedByUser': dateCorrectedByUser,
      'updatedAt': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory ReceiptRecord.fromJson(Map<String, dynamic> map) {
    final paymentMs = map['paymentDate'];
    final updatedMs = map['updatedAt'];
    return ReceiptRecord(
      fileId: map['fileId'] as String? ?? '',
      category: map['category'] as String? ?? 'other',
      paymentDate: paymentMs is int
          ? DateTime.fromMillisecondsSinceEpoch(paymentMs)
          : null,
      confidence: (map['confidence'] as num?)?.toDouble() ?? 0.0,
      reasonCodes:
          (map['reasonCodes'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
      taxonomyVersion: map['taxonomyVersion'] as String? ?? 'local-rules-v1',
      dateCorrectedByUser: map['dateCorrectedByUser'] == true,
      updatedAt: updatedMs is int
          ? DateTime.fromMillisecondsSinceEpoch(updatedMs)
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}
