import 'dart:async';

import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:livre/app/di/app_module.dart';
import 'package:livre/domain/entities/cleanup_period.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';
import 'package:livre/features/receipts/receipt_scan_controller.dart';
import 'package:livre/features/scanner/media_access.dart';
import 'package:livre/features/scanner/scan_status_provider.dart';
import 'package:livre/features/scanner/scanner_service.dart';

class MediaCleanupState {
  final Map<CleanupType, List<CleanupItem>> groups;

  /// Do que ocupa mais para o que ocupa menos, fixado ao abrir.
  final List<CleanupType> typeOrder;
  final CleanupType type;
  final CleanupPeriod period;
  final Set<String> marked;
  final DateTime now;
  final bool isAnalysed;
  final MediaAccess access;

  MediaCleanupState({
    required this.groups,
    required this.typeOrder,
    required this.type,
    required this.period,
    required this.marked,
    required this.now,
    required this.isAnalysed,
    required this.access,
  });

  List<CleanupItem> get items => groups[type]!;
  late final PeriodSelection selection = selectPeriod(items, period, now);

  /// O que está à vista: os meses do período e os ficheiros sem data.
  late final List<CleanupItem> visibleItems = [
    for (final month in selection.months) ...month.items,
    ...selection.undated,
  ];
  late final List<CleanupItem> markedItems = [
    for (final item in visibleItems)
      if (marked.contains(item.file.id)) item,
  ];

  MediaCleanupState copyWith({
    CleanupType? type,
    CleanupPeriod? period,
    Set<String>? marked,
  }) => MediaCleanupState(
    groups: groups,
    typeOrder: typeOrder,
    type: type ?? this.type,
    period: period ?? this.period,
    marked: marked ?? this.marked,
    now: now,
    isAnalysed: isAnalysed,
    access: access,
  );
}

final mediaCleanupProvider = AsyncNotifierProvider.autoDispose
    .family<MediaCleanupController, MediaCleanupState, CleanupScope>(
      MediaCleanupController.new,
    );

/// Escolha do tipo, do período e dos ficheiros a apagar.
///
/// Só ficam marcados ficheiros que estão à vista.
class MediaCleanupController
    extends AutoDisposeFamilyAsyncNotifier<MediaCleanupState, CleanupScope> {
  @override
  Future<MediaCleanupState> build(CleanupScope arg) {
    ref.listen(scanStatusProvider, (_, status) {
      if (status == ScannerStatus.completed) unawaited(refresh());
    });
    ref.listen(
      receiptScanProvider.select((scan) => scan.found),
      (_, _) => unawaited(refresh()),
    );
    return _load();
  }

  /// Lê o inventário outra vez e mantém a escolha e as marcas ainda válidas.
  Future<void> refresh() async {
    final loaded = await AsyncValue.guard(_load);
    state = loaded.hasError ? loaded.copyWithPrevious(state) : loaded;
  }

  Future<MediaCleanupState> _load() async {
    final repository = ref.read(inventoryRepositoryProvider);
    final now = ref.read(clockProvider)();
    final access = await MediaAccess.read();
    final files = await repository.publishedFiles();
    final groups = groupByType(files, repository.receipts, arg);
    // Lido só agora: a pessoa pode ter mudado a escolha entretanto.
    final loaded = state.valueOrNull;
    // Sem análise não havia ficheiros que justificassem a escolha.
    final previous = loaded?.isAnalysed == true ? loaded : null;
    final next = MediaCleanupState(
      groups: groups,
      typeOrder:
          previous?.typeOrder ?? _bySize(groups, (items) => bytesOf(items)),
      type: previous?.type ?? _initialType(groups, now),
      period: previous?.period ?? const OlderThanSixMonths(),
      marked: previous?.marked ?? const {},
      now: now,
      isAnalysed: repository.publishedAt != null,
      access: access,
    );
    return next.copyWith(
      marked: {for (final item in next.markedItems) item.file.id},
    );
  }

  CleanupType _initialType(
    Map<CleanupType, List<CleanupItem>> groups,
    DateTime now,
  ) {
    int oldBytes(List<CleanupItem> items) =>
        selectPeriod(items, const OlderThanSixMonths(), now).bytes;
    final byAge = _bySize(groups, oldBytes).first;
    return oldBytes(groups[byAge]!) > 0
        ? byAge
        : _bySize(groups, (items) => bytesOf(items)).first;
  }

  /// Em caso de empate mantém a ordem de [CleanupType].
  List<CleanupType> _bySize(
    Map<CleanupType, List<CleanupItem>> groups,
    int Function(List<CleanupItem>) sizeOf,
  ) {
    final sizes = {
      for (final entry in groups.entries) entry.key: sizeOf(entry.value),
    };
    return groups.keys.toList()..sort((a, b) {
      final bySize = sizes[b]!.compareTo(sizes[a]!);
      return bySize != 0 ? bySize : a.index - b.index;
    });
  }

  void selectType(CleanupType type) =>
      _update((current) => current.copyWith(type: type, marked: const {}));

  void choosePeriod(CleanupPeriod period) =>
      _update((current) => current.copyWith(period: period, marked: const {}));

  void toggle(String id) => _update((current) {
    final marked = {...current.marked};
    if (!marked.remove(id)) marked.add(id);
    return current.copyWith(marked: marked);
  });

  /// Marca todos; se já estavam todos marcados, desmarca-os.
  void toggleAll(List<CleanupItem> items) => _update((current) {
    final ids = {for (final item in items) item.file.id};
    return current.copyWith(
      marked: current.marked.containsAll(ids)
          ? current.marked.difference(ids)
          : current.marked.union(ids),
    );
  });

  void clearMarks() => _update((current) => current.copyWith(marked: const {}));

  void _update(MediaCleanupState Function(MediaCleanupState) change) {
    final current = state.valueOrNull;
    if (current != null) state = AsyncData(change(current));
  }
}
