import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/features/ocr/ocr_service.dart';
import 'package:livre/features/review/review_suggestions_service.dart';
import 'package:livre/features/scanner/scanner_service.dart';

/// Dependências partilhadas da aplicação.
///
/// Expõem as mesmas instâncias usadas pelos ecrãs que ainda não passaram para
/// Riverpod; os testes substituem-nas.
final inventoryRepositoryProvider = Provider<StorageInventoryRepositoryImpl>(
  (ref) => StorageInventoryRepositoryImpl.shared,
);

final scannerServiceProvider = Provider<ScannerService>(
  (ref) => ScannerService.shared,
);

/// Hora actual; substituída nos testes.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final ocrServiceProvider = Provider<OcrService>((ref) => OcrService.shared);

final reviewSuggestionsProvider = Provider<ReviewSuggestionsService>(
  (ref) => ReviewSuggestionsService(ref.watch(inventoryRepositoryProvider)),
);
