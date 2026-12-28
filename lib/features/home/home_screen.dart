import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:livre/app/di/app_module.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/domain/entities/storage_overview.dart';
import 'package:livre/features/home/home_cards.dart';
import 'package:livre/features/home/home_controller.dart';
import 'package:livre/features/home/review_section.dart';
import 'package:livre/features/home/space_status_section.dart';
import 'package:livre/features/home/usage_section.dart';
import 'package:livre/features/scanner/scanner_service.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Início do Espaceiro.
///
/// Diz se o telefone está apertado, dá acesso imediato ao WhatsApp e mostra o
/// que ocupa espaço. Os valores da última análise concluída ficam visíveis
/// enquanto decorre outra.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  bool _requestingAccess = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() =>
      ref.read(homeControllerProvider.notifier).refresh();

  void _startAnalysis(HomeState home) {
    if (!home.hasMediaAccess) {
      context.push('/permissions');
      return;
    }
    unawaited(ref.read(scannerServiceProvider).scan());
  }

  Future<void> _requestAccess() async {
    setState(() => _requestingAccess = true);
    try {
      await StorageService.requestMediaPermissionsAndWait();
      await _refresh();
    } on StorageException {
      _showMessage('Não consegui pedir a permissão. Tenta nas Definições.');
    } finally {
      if (mounted) setState(() => _requestingAccess = false);
    }
  }

  Future<void> _authorizeApps() async {
    try {
      await StorageService.openUsageAccessSettings();
    } on StorageException {
      _showMessage('Não consegui abrir as Definições do Android.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _openUsage(CategoryUsage usage) {
    switch (usage.category) {
      case UsageCategory.apps:
        context.push('/apps');
      case UsageCategory.whatsapp:
        context.push('/whatsapp');
      case UsageCategory.videos ||
          UsageCategory.photos ||
          UsageCategory.documents ||
          UsageCategory.audio ||
          UsageCategory.other:
        context.push(
          '/library',
          extra: {
            'title': usageLabel(usage.category),
            'fileIds': usage.fileIds,
            'sort': 'largest',
            'showFolders': true,
          },
        );
    }
  }

  void _openSuggestion(ReviewSuggestion suggestion) {
    switch (suggestion.kind) {
      case SuggestionKind.whatsapp:
        context.push('/whatsapp');
      case SuggestionKind.receipts:
        final year = int.tryParse(suggestion.id.split('_').last);
        context.push(
          '/library',
          extra: {
            'title': suggestion.title,
            'category': 'documents',
            'receiptsOnly': true,
            'year': year,
          },
        );
      case SuggestionKind.largeVideos:
        context.push(
          '/library',
          extra: {
            'title': 'Vídeos grandes',
            'category': 'videos',
            'fileIds': suggestion.fileIds,
          },
        );
      case SuggestionKind.screenshots:
        context.push(
          '/library',
          extra: {
            'title': 'Capturas de ecrã',
            'category': 'images',
            'fileIds': suggestion.fileIds,
          },
        );
      case SuggestionKind.duplicates:
        context.push(
          '/library',
          extra: {
            'title': 'Duplicados',
            'fileIds': suggestion.fileIds,
          },
        );
      case SuggestionKind.largeFiles:
        context.push('/large-files');
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(homeControllerProvider);
    final value = home.valueOrNull;
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refresh,
          color: AppColors.orange,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              _buildTopBar(),
              const SizedBox(height: 24),
              if (home.hasError && !home.isLoading) ...[
                HomeNotice(
                  title: 'Não consegui actualizar o Início',
                  actionLabel: 'Tentar de novo',
                  onAction: _refresh,
                ),
                const SizedBox(height: 24),
                if (value == null) ...[
                  _buildWhatsappEntry(),
                  const SizedBox(height: 16),
                  _buildLibraryEntry(),
                ],
              ],
              if (value != null)
                ..._buildContent(value)
              else if (home.isLoading)
                _buildLoading(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      children: [
        Expanded(
          child: Text(
            'Espaceiro',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton(
          tooltip: 'Actualizar',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh, size: 22),
        ),
        IconButton(
          tooltip: 'Definições',
          onPressed: () => context.push('/settings'),
          icon: const Icon(Icons.settings_outlined, size: 22),
        ),
      ],
    );
  }

  Widget _buildWhatsappEntry([ReviewOverview? overview]) {
    final count = overview?.whatsappCount ?? 0;
    return HomeEntry(
      icon: Icons.chat_bubble_outline,
      highlighted: true,
      title: 'WhatsApp',
      count: count,
      bytes: overview?.whatsappBytes ?? 0,
      itemNoun: count == 1 ? 'item' : 'itens',
      emptyText: 'Fotos, vídeos, áudios e documentos',
      onTap: () => context.push('/whatsapp'),
    );
  }

  Widget _buildLibraryEntry([ReviewOverview? overview]) {
    final count = overview?.totalFiles ?? 0;
    return HomeEntry(
      icon: Icons.folder_outlined,
      title: 'Todos os ficheiros',
      count: count,
      bytes: overview?.totalBytes ?? 0,
      itemNoun: count == 1 ? 'ficheiro' : 'ficheiros',
      emptyText: 'Biblioteca do telefone',
      onTap: () => context.push('/library'),
    );
  }

  Widget _buildAnalysisButton(HomeState home) {
    final label = Text(
      home.overview.hasPublishedSnapshot
          ? 'Analisar de novo'
          : 'Analisar armazenamento',
    );
    void onPressed() => _startAnalysis(home);
    // Sem permissão, a acção principal é pedir o acesso.
    return home.hasMediaAccess
        ? FilledButton(onPressed: onPressed, child: label)
        : OutlinedButton(onPressed: onPressed, child: label);
  }

  Widget _buildLoading() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            'A ler o espaço do telefone…',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 16),
        const LinearProgressIndicator(),
      ],
    );
  }

  List<Widget> _buildContent(HomeState home) {
    final scan = ref.watch(scanStatusProvider);
    final scanning =
        scan == ScannerStatus.scanning || scan == ScannerStatus.paused;
    final overview = home.overview;
    final space = home.space;
    return [
      SpaceStatusSection(
        space: space,
        analysedAt: overview.publishedAt,
        onRetry: _refresh,
      ),
      const SizedBox(height: 24),
      if (!home.hasMediaAccess) ...[
        HomeNotice(
          title: home.limitedAccess
              ? 'O Android só me deixa ver parte dos ficheiros'
              : 'Permite o acesso aos teus ficheiros',
          body:
              'Só vejo os ficheiros que autorizares. A análise é feita no '
              'telefone.',
          actionLabel: _requestingAccess ? 'A pedir…' : 'Permitir acesso',
          onAction: _requestingAccess ? null : _requestAccess,
        ),
        const SizedBox(height: 16),
      ],
      if (scan == ScannerStatus.error) ...[
        HomeNotice(
          title: overview.hasPublishedSnapshot
              ? 'A análise não terminou. Vês os valores da última análise '
                    'concluída.'
              : 'A análise não terminou. Tenta outra vez.',
        ),
        const SizedBox(height: 16),
      ],
      _buildWhatsappEntry(overview),
      if (scanning) ...[
        const SizedBox(height: 16),
        ScanProgressCard(
          scanner: ref.watch(scannerServiceProvider),
          isPaused: scan == ScannerStatus.paused,
          onShowResults: () =>
              context.push('/library', extra: {'partial': true}),
        ),
      ],
      if (space != null) ...[
        const SizedBox(height: 32),
        UsageSection(
          space: space,
          usage: home.usage,
          isPartial: home.isPartial,
          isMeasuringApps: home.isMeasuringApps,
          needsUsageAccess: home.needsUsageAccess,
          onOpen: _openUsage,
          onAuthorizeApps: _authorizeApps,
        ),
      ],
      if (home.usage.isEmpty) ...[
        const SizedBox(height: 8),
        // Com análise, a linha Aplicações da lista faz o mesmo.
        TextButton(
          onPressed: () => context.push('/apps'),
          child: const Text('Aplicações e cache'),
        ),
      ],
      const SizedBox(height: 32),
      ReviewSection(
        suggestions: overview.suggestions,
        onOpen: _openSuggestion,
      ),
      const SizedBox(height: 24),
      _buildLibraryEntry(overview),
      if (!scanning) ...[
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: _buildAnalysisButton(home),
        ),
        const SizedBox(height: 8),
        Text(
          'A análise é local. A classificação online só acontece com '
          'consentimento explícito.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    ];
  }
}
