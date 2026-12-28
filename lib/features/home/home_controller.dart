import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:livre/app/di/app_module.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/domain/entities/storage_overview.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/features/home/storage_overview_builder.dart';
import 'package:livre/features/scanner/scanner_service.dart';
import 'package:livre/features/scanner/storage_service.dart';

class HomeState {
  /// `null` quando o sistema não devolveu o espaço do armazenamento interno.
  final SpaceStatus? space;

  /// Vazio sem análise concluída, sem permissão ou com o espaço ilegível.
  final List<CategoryUsage> usage;
  final ReviewOverview overview;
  final bool hasMediaAccess;
  final bool limitedAccess;

  /// Há ficheiros a que a aplicação não chega; os valores ficam por baixo.
  final bool isPartial;

  /// `null` quando não foi possível medir.
  final int? appsBytes;
  final bool isMeasuringApps;

  /// Falta a autorização do Android para medir as aplicações.
  final bool needsUsageAccess;

  const HomeState({
    required this.space,
    required this.usage,
    required this.overview,
    required this.hasMediaAccess,
    required this.limitedAccess,
    this.isPartial = false,
    required this.appsBytes,
    this.isMeasuringApps = false,
    this.needsUsageAccess = false,
  });
}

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

final homeControllerProvider = AsyncNotifierProvider<HomeController, HomeState>(
  HomeController.new,
);

/// Junta o espaço do telefone, as permissões e o inventário publicado.
class HomeController extends AsyncNotifier<HomeState> {
  int _request = 0;
  late Future<HomeState> _latest;

  @override
  Future<HomeState> build() {
    ref.listen(scanStatusProvider, (_, status) {
      if (status == ScannerStatus.completed ||
          status == ScannerStatus.error ||
          status == ScannerStatus.cancelled) {
        unawaited(refresh());
      }
    });
    return _loadLatest();
  }

  /// Lê tudo outra vez, mantendo visíveis os valores anteriores.
  Future<void> refresh() async {
    state = const AsyncLoading<HomeState>().copyWithPrevious(state);
    state = await AsyncValue.guard(_loadLatest);
  }

  /// Com pedidos sobrepostos, todos devolvem o resultado do mais recente.
  Future<HomeState> _loadLatest() {
    final request = ++_request;
    return _latest = _load(request).then(
      (loaded) => request == _request ? loaded : _latest,
      onError: (Object error, StackTrace stack) => request == _request
          ? Future<HomeState>.error(error, stack)
          : _latest,
    );
  }

  Future<HomeState> _load(int request) async {
    final repository = ref.read(inventoryRepositoryProvider);
    var appsMeasured = false;
    final appsFuture = StorageService.getAppsTotalBytes().whenComplete(
      () => appsMeasured = true,
    );
    final (permissions, allFiles, usageAccess, space) = await (
      StorageService.checkMediaPermissions(),
      StorageService.isManageExternalStorageGranted(),
      StorageService.hasUsageAccess(),
      _readSpace(),
    ).wait;
    if (permissions.containsKey('error')) {
      throw StorageException(
        'Não foi possível confirmar as permissões',
        'PERMISSIONS_UNAVAILABLE',
      );
    }

    final granted = permissions['granted'] == true;
    final denied = permissions['denied'] == true;
    final limited = !granted && !denied && !allFiles;
    final hasAnyAccess = granted || allFiles || limited;
    final apiLevel = permissions['apiLevel'] as int?;
    // O Android só mede aplicações a partir da versão 8 (API 26).
    final canMeasureApps = apiLevel == null || apiLevel >= 26;
    // A partir do Android 11 (API 30), os documentos de outras aplicações só
    // se vêem com acesso a todos os ficheiros.
    final hidesDocuments = apiLevel != null && apiLevel >= 30 && !allFiles;
    await repository.updateSourcePermission(
      allFiles ? 'shared_storage_all_files' : 'mediastore_external',
      allFiles || granted
          ? PermissionState.granted
          : denied
          ? PermissionState.denied
          : PermissionState.limited,
    );

    final overview = await ref.read(reviewSuggestionsProvider).build();
    final files = await repository.queryFiles();
    HomeState stateWith(int? appsBytes, {bool isMeasuringApps = false}) {
      return HomeState(
        space: space,
        usage:
            space == null || !overview.hasPublishedSnapshot || !hasAnyAccess
            ? const []
            : buildCategoryUsage(
                files: files,
                space: space,
                appsBytes: appsBytes,
              ),
        overview: overview,
        hasMediaAccess: granted || allFiles,
        limitedAccess: limited,
        isPartial: limited || hidesDocuments,
        appsBytes: appsBytes,
        isMeasuringApps: isMeasuringApps,
        needsUsageAccess: canMeasureApps && !usageAccess,
      );
    }

    // Medir as aplicações pode demorar; o resto aparece já.
    if (!appsMeasured && request == _request) {
      final known = state.valueOrNull?.appsBytes;
      state = AsyncData(
        stateWith(
          known,
          isMeasuringApps: known == null && usageAccess && canMeasureApps,
        ),
      );
    }
    return stateWith(await appsFuture);
  }

  Future<SpaceStatus?> _readSpace() async {
    try {
      for (final volume in await StorageService.getVolumes()) {
        final total = (volume['totalBytes'] as num?)?.toInt() ?? 0;
        final free = (volume['freeBytes'] as num?)?.toInt();
        if (volume['kind'] == 'internal' && total > 0 && free != null) {
          return SpaceStatus(totalBytes: total, freeBytes: free);
        }
      }
      return null;
    } on StorageException {
      return null;
    }
  }
}
