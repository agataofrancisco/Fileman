import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:livre/app/di/app_module.dart';
import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/cleanup_period.dart';
import 'package:livre/features/cleanup/cleanup_executor.dart';
import 'package:livre/features/cleanup/cleanup_sheet.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';
import 'package:livre/features/cleanup/media_cleanup_controller.dart';
import 'package:livre/features/cleanup/media_cleanup_notices.dart';
import 'package:livre/features/cleanup/month_section.dart';
import 'package:livre/features/cleanup/period_selector.dart';
import 'package:livre/features/home/home_cards.dart';
import 'package:livre/features/receipts/receipt_scan_controller.dart';
import 'package:livre/features/scanner/scan_status_provider.dart';
import 'package:livre/features/scanner/scanner_service.dart';

enum _RowAction { paymentDate, identify }

/// Escolher por tipo e período o que apagar, do mais velho para o mais novo.
class MediaCleanupScreen extends ConsumerWidget {
  final CleanupScope scope;

  const MediaCleanupScreen({super.key, required this.scope});

  bool get _isWhatsapp => scope == CleanupScope.whatsapp;
  String get _title => _isWhatsapp ? 'WhatsApp' : 'Comprovativos';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(mediaCleanupProvider(scope));
    final controller = ref.read(mediaCleanupProvider(scope).notifier);
    final state = value.valueOrNull;
    ref.listen(receiptScanProvider.select((scan) => scan.phase), (
      previous,
      phase,
    ) {
      if (previous == ReceiptScanPhase.running &&
          phase == ReceiptScanPhase.done) {
        SemanticsService.sendAnnouncement(
          View.of(context),
          'Terminei de reconhecer os comprovativos',
          TextDirection.ltr,
        );
      }
    });
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        actions: [
          if (_isWhatsapp)
            TextButton(
              onPressed: () async {
                await context.push('/whatsapp/folders');
                await controller.refresh();
              },
              child: const Text('Por pastas'),
            ),
        ],
      ),
      body: state != null
          ? _buildContent(context, ref, state, hasError: value.hasError)
          : value.hasError
          ? ListView(
              padding: const EdgeInsets.all(20),
              children: [
                HomeNotice(
                  title: _isWhatsapp
                      ? 'Não foi possível abrir o WhatsApp'
                      : 'Não foi possível abrir os comprovativos',
                  actionLabel: 'Tentar novamente',
                  onAction: controller.refresh,
                ),
              ],
            )
          : const Center(
              child: CircularProgressIndicator(semanticsLabel: 'A abrir'),
            ),
      bottomNavigationBar: state == null || state.markedItems.isEmpty
          ? null
          : _SelectionBar(
              items: state.markedItems,
              onClear: controller.clearMarks,
              onReview: () => _review(context, ref),
            ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    WidgetRef ref,
    MediaCleanupState state, {
    required bool hasError,
  }) {
    final controller = ref.read(mediaCleanupProvider(scope).notifier);
    if (!state.access.hasAny || !state.isAnalysed) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (!state.access.hasAny)
            HomeNotice(
              title: _isWhatsapp
                  ? 'Não consigo ver os ficheiros do WhatsApp'
                  : 'Não consigo ver os teus ficheiros',
              body: 'Só vejo os ficheiros que autorizares.',
              actionLabel: 'Autorizar',
              onAction: () async {
                await context.push('/permissions');
                await controller.refresh();
              },
            )
          else if (ref.watch(scanStatusProvider) == ScannerStatus.scanning)
            const ScanNotice()
          else
            HomeNotice(
              title: 'Ainda não analisei o telefone',
              body: 'A análise é feita no telefone e não apaga nada.',
              actionLabel: 'Analisar',
              onAction: () => ref.read(scannerServiceProvider).scan(),
            ),
        ],
      );
    }

    final text = Theme.of(context).textTheme;
    final selection = state.selection;
    final firstRecent = selection.months.indexWhere(
      (month) => isRecent(month.items.first.date!, state.now),
    );
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          sliver: SliverList.list(
            children: [
              if (hasError)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: HomeNotice(
                    title: 'Não consegui actualizar a lista',
                    actionLabel: 'Tentar novamente',
                    onAction: controller.refresh,
                  ),
                ),
              if (_isWhatsapp) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final type in state.typeOrder)
                      ChoiceChip(
                        label: Text(
                          state.groups[type]!.isEmpty
                              ? type.label
                              : '${type.label} · '
                                    '${formatStorageSize(bytesOf(state.groups[type]!))}',
                          maxLines: 2,
                          softWrap: true,
                        ),
                        selected: state.type == type,
                        onSelected: (_) => controller.selectType(type),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
              PeriodSelector(
                period: state.period,
                now: state.now,
                oldest: _dates(state).firstOrNull,
                newest: _dates(state).lastOrNull,
                onSelected: controller.choosePeriod,
              ),
              const SizedBox(height: 24),
              if (selection.count > 0) ...[
                Text(
                  formatStorageSize(selection.bytes),
                  style: text.headlineLarge,
                ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '${countLabel(selection.count, state.type)} '
                    '${state.period.label}',
                    style: text.bodyLarge,
                  ),
                ),
              ] else
                _buildEmpty(context, state),
              if (selection.recentCount > 0)
                NoticeLine(
                  icon: Icons.schedule,
                  text: recentLabel(selection.recentCount),
                ),
              if (state.access.isPartial)
                const NoticeLine(
                  icon: Icons.info_outline,
                  text:
                      'Valores parciais: só contam os ficheiros a que tenho '
                      'acesso',
                ),
              const ScanNotice(),
              ReceiptScanNotice(isDetailed: state.type == CleanupType.receipts),
            ],
          ),
        ),
        for (final (index, month) in selection.months.indexed) ...[
          if (index == firstRecent && index > 0)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 32, 20, 0),
                child: Row(
                  children: [
                    Container(
                      width: 2,
                      height: 24,
                      color: AppColors.textPrimary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Daqui para baixo têm menos de 6 meses',
                        style: text.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          _buildSection(
            context,
            ref,
            state,
            title: monthLabel(month.month),
            items: month.items,
          ),
        ],
        if (selection.undated.isNotEmpty)
          _buildSection(
            context,
            ref,
            state,
            title: 'Sem data',
            note: 'Não sei de quando são. Não contam para o total do período.',
            items: selection.undated,
          ),
        const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
      ],
    );
  }

  /// Datas do tipo escolhido, da mais velha para a mais nova.
  Iterable<DateTime> _dates(MediaCleanupState state) =>
      state.items.map((item) => item.date).nonNulls;

  Widget _buildEmpty(BuildContext context, MediaCleanupState state) {
    final text = Theme.of(context).textTheme;
    final isReceipts = state.type == CleanupType.receipts;
    final where = _isWhatsapp ? ' do WhatsApp' : '';
    final others = [
      for (final item in state.items)
        if (item.date != null) item,
    ];
    final String title;
    if (state.items.isEmpty) {
      title = isReceipts
          ? 'Ainda não encontrei comprovativos$where'
          : 'Sem ${state.type == CleanupType.audio ? 'áudio' : state.type.plural}$where';
    } else {
      title = 'Sem ${state.type.plural} ${state.period.label}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(liveRegion: true, child: Text(title, style: text.titleLarge)),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Há ${countLabel(others.length, state.type)} de outras datas, '
            '${formatStorageSize(bytesOf(others))}.',
            style: text.bodyMedium,
          ),
        ],
      ],
    );
  }

  Widget _buildSection(
    BuildContext context,
    WidgetRef ref,
    MediaCleanupState state, {
    required String title,
    String? note,
    required List<CleanupItem> items,
  }) {
    final controller = ref.read(mediaCleanupProvider(scope).notifier);
    return MonthSection(
      title: title,
      note: note,
      items: items,
      marked: state.marked,
      isGrid:
          state.type == CleanupType.photos || state.type == CleanupType.videos,
      showFolder: !_isWhatsapp,
      onOpen: (item) => _open(context, ref, item),
      onToggle: controller.toggle,
      onToggleAll: () => controller.toggleAll(items),
      menuBuilder:
          state.type == CleanupType.documents ||
              state.type == CleanupType.receipts
          ? (item) => _buildMenu(context, ref, item, state.type)
          : null,
    );
  }

  Widget _buildMenu(
    BuildContext context,
    WidgetRef ref,
    CleanupItem item,
    CleanupType type,
  ) {
    return PopupMenuButton<_RowAction>(
      tooltip: 'Acções de ${item.file.displayName ?? 'ficheiro sem nome'}',
      onSelected: (action) => switch (action) {
        _RowAction.paymentDate => _setPaymentDate(context, ref, item),
        _RowAction.identify => _identify(context, ref, item),
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _RowAction.paymentDate,
          child: Text(
            type == CleanupType.receipts && !item.isApproximate
                ? 'Corrigir data do pagamento'
                : 'Indicar data do pagamento',
          ),
        ),
        if (type == CleanupType.documents)
          const PopupMenuItem(
            value: _RowAction.identify,
            child: Text('Identificar comprovativo'),
          ),
      ],
    );
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    CleanupItem item,
  ) async {
    final provider = mediaCleanupProvider(scope);
    final state = ref.read(provider).requireValue;
    final ids = [for (final other in state.visibleItems) other.file.id];
    await context.push(
      '/review/context',
      extra: {
        'title': state.type.label,
        'fileIds': ids,
        'startIndex': ids.indexOf(item.file.id),
      },
    );
    if (context.mounted) await ref.read(provider.notifier).refresh();
  }

  Future<void> _identify(
    BuildContext context,
    WidgetRef ref,
    CleanupItem item,
  ) async {
    await context.push(
      '/classification',
      extra: {'uri': item.file.contentUri, 'fileId': item.file.id},
    );
    if (context.mounted) {
      await ref.read(mediaCleanupProvider(scope).notifier).refresh();
    }
  }

  Future<void> _setPaymentDate(
    BuildContext context,
    WidgetRef ref,
    CleanupItem item,
  ) async {
    final first = DateTime(2000);
    final last = ref.read(clockProvider)();
    final known = item.date ?? last;
    final chosen = await showDatePicker(
      context: context,
      initialDate: known.isBefore(first) || known.isAfter(last) ? last : known,
      firstDate: first,
      lastDate: last,
      helpText: 'Data do pagamento',
      cancelText: 'Cancelar',
      confirmText: 'Guardar',
    );
    if (chosen == null || !context.mounted) return;
    await ref
        .read(inventoryRepositoryProvider)
        .setPaymentDate(item.file.id, chosen);
    if (context.mounted) {
      await ref.read(mediaCleanupProvider(scope).notifier).refresh();
    }
  }

  Future<void> _review(BuildContext context, WidgetRef ref) async {
    final provider = mediaCleanupProvider(scope);
    final state = ref.read(provider).requireValue;
    final outcome = await reviewAndRemove(
      context,
      executor: CleanupExecutor(
        repository: ref.read(inventoryRepositoryProvider),
      ),
      items: state.markedItems,
      type: state.type,
      now: state.now,
      source: _title,
      onRemove: ref.read(provider.notifier).toggle,
    );
    if (outcome != null && context.mounted) {
      await ref.read(provider.notifier).refresh();
    }
  }
}

class _SelectionBar extends StatefulWidget {
  final List<CleanupItem> items;
  final VoidCallback onClear;
  final Future<void> Function() onReview;

  const _SelectionBar({
    required this.items,
    required this.onClear,
    required this.onReview,
  });

  @override
  State<_SelectionBar> createState() => _SelectionBarState();
}

class _SelectionBarState extends State<_SelectionBar> {
  bool _isReviewing = false;

  /// Preparar a revisão de muitos ficheiros demora; um segundo toque não conta.
  Future<void> _review() async {
    setState(() => _isReviewing = true);
    try {
      await widget.onReview();
    } finally {
      if (mounted) setState(() => _isReviewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  '${items.length} ${items.length == 1 ? 'marcado' : 'marcados'}'
                  ' · ${formatStorageSize(bytesOf(items))}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _isReviewing ? null : widget.onClear,
                    child: const Text('Limpar'),
                  ),
                  FilledButton(
                    onPressed: _isReviewing ? null : _review,
                    child: Text(_isReviewing ? 'A preparar…' : 'Rever'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
