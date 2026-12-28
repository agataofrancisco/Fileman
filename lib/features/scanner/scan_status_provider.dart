import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:livre/app/di/app_module.dart';
import 'package:livre/features/scanner/scanner_service.dart';

/// Estado da análise em curso, partilhado entre ecrãs.
final scanStatusProvider = NotifierProvider<ScanStatusNotifier, ScannerStatus>(
  ScanStatusNotifier.new,
);

class ScanStatusNotifier extends Notifier<ScannerStatus> {
  @override
  ScannerStatus build() {
    final scanner = ref.watch(scannerServiceProvider);
    final subscription = scanner.statusStream.listen((status) => state = status);
    ref.onDispose(subscription.cancel);
    return scanner.status;
  }
}
