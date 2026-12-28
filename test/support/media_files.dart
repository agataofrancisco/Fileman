import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/receipt_record.dart';

/// Ficheiro fictício do WhatsApp; `path` permite outras pastas.
IndexedFile mediaFile(
  String id, {
  MediaKind kind = MediaKind.image,
  DateTime? date,
  int bytes = 1000000,
  String? name,
  String path = 'Android/media/com.whatsapp/WhatsApp/Media',
  String? mime,
}) => IndexedFile(
  id: id,
  sourceId: 'mediastore_external',
  contentUri: 'content://media/external/images/media/$id',
  displayName: name ?? '$id.jpg',
  relativePath: path,
  mime: mime,
  sizeBytes: bytes,
  modifiedAt: date,
  mediaKind: kind,
  scanGeneration: 1,
);

ReceiptRecord receipt(
  String id, {
  DateTime? paid,
  double confidence = 0.9,
  String category = 'receipt',
  bool corrected = false,
}) => ReceiptRecord(
  fileId: id,
  category: category,
  paymentDate: paid,
  confidence: confidence,
  dateCorrectedByUser: corrected,
  updatedAt: DateTime(2026),
);
