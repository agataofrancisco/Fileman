import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/domain/entities/storage_source.dart';
import 'package:livre/features/review/review_suggestions_service.dart';
import 'package:livre/features/scanner/scanner_service.dart';
import 'package:livre/features/scanner/storage_service.dart';

/// Início do Espaceiro.
///
/// Abre com o espaço livre, a entrada do WhatsApp, **Para rever** e a
/// biblioteca. A última análise concluída aparece mesmo offline; a análise em
/// curso mostra progresso sem bloquear a navegação.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final StorageInventoryRepositoryImpl _repository =
      StorageInventoryRepositoryImpl.shared;
  final ScannerService _scanner = ScannerService.shared;
  final ReviewSuggestionsService _suggestions = ReviewSuggestionsService(
    StorageInventoryRepositoryImpl.shared,
  );

  ReviewOverview? _overview;
  bool _loading = true;
  bool _requestingAccess = false;
  bool _hasMediaAccess = false;
  bool _hasAllFilesAccess = false;
  bool _limitedAccess = false;
  String? _error;
  ScannerStatus _scanStatus = ScannerStatus.idle;
  StreamSubscription<ScannerStatus>? _statusSub;
  StreamSubscription<ScannerPhaseResult>? _phaseSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _statusSub = _scanner.statusStream.listen((status) {
      if (!mounted) return;
      setState(() => _scanStatus = status);
      if (status == ScannerStatus.completed ||
          status == ScannerStatus.error ||
          status == ScannerStatus.cancelled) {
        _loadData();
      }
    });
    _phaseSub = _scanner.phaseStream.listen((_) {
      if (mounted) setState(() {});
    });
    _scanStatus = _scanner.status;
    _loadData();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusSub?.cancel();
    _phaseSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final permissions = await StorageService.checkMediaPermissions();
      final allFiles = await StorageService.isManageExternalStorageGranted();
      final granted = permissions['granted'] == true;
      final denied = permissions['denied'] == true;

      await _repository.updateSourcePermission(
        allFiles ? 'shared_storage_all_files' : 'mediastore_external',
        allFiles || granted
            ? PermissionState.granted
            : denied
            ? PermissionState.denied
            : PermissionState.limited,
      );

      final overview = await _suggestions.build();

      if (!mounted) return;
      setState(() {
        _hasMediaAccess = granted || allFiles;
        _hasAllFilesAccess = allFiles;
        _limitedAccess = !granted && !denied && !allFiles;
        _overview = overview;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _startAnalysis() async {
    if (!_hasMediaAccess && !_hasAllFilesAccess) {
      context.push('/permissions');
      return;
    }
    setState(() => _error = null);
    unawaited(_scanner.scan());
  }

  Future<void> _requestAccess() async {
    setState(() => _requestingAccess = true);
    try {
      await StorageService.requestMediaPermissionsAndWait();
      await _loadData();
    } finally {
      if (mounted) setState(() => _requestingAccess = false);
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

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      final value = bytes / (1024 * 1024);
      return '${value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1)} MB';
    }
    final value = bytes / (1024 * 1024 * 1024);
    return '${value.toStringAsFixed(value >= 10 ? 0 : 1)} GB';
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'sem data de análise';
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day/$month/${local.year} às $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
          color: AppColors.orange,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
            children: [
              _buildTopBar(),
              const SizedBox(height: 28),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _buildFreeSpace(),
                const SizedBox(height: 28),
                if (!_hasMediaAccess || _limitedAccess) _buildPermissionCard(),
                if (_error != null) _buildErrorCard(),
                if (_scanStatus == ScannerStatus.scanning ||
                    _scanStatus == ScannerStatus.paused)
                  _buildProgressCard(),
                _buildWhatsappEntry(),
                const SizedBox(height: 32),
                _buildReviewSection(),
                const SizedBox(height: 32),
                _buildLibraryEntry(),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => context.push('/apps'),
                    icon: const Icon(Icons.sd_storage_outlined, size: 20),
                    label: const Text('Aplicações e cache'),
                  ),
                ),
                const SizedBox(height: 24),
                _buildAnalysisFooter(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          'Espaceiro',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Atualizar',
          onPressed: _loadData,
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

  Widget _buildFreeSpace() {
    final overview = _overview;
    final free = overview?.freeBytes ?? 0;
    final total = overview?.totalVolumeBytes ?? 0;
    return Semantics(
      label: total > 0
          ? '${_formatBytes(free)} livres de ${_formatBytes(total)}'
          : 'Espaço livre indisponível',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ESPAÇO LIVRE',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: AppColors.textSecondary,
              letterSpacing: 1.6,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            total > 0 ? _formatBytes(free) : '—',
            style: Theme.of(context).textTheme.displayLarge,
          ),
          const SizedBox(height: 6),
          Text(
            total > 0
                ? 'de ${_formatBytes(total)} no armazenamento'
                : 'Capacidade ainda não disponível',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 10),
          Text(
            'Última análise: ${_formatDate(_overview?.publishedAt)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionCard() {
    final title = _limitedAccess
        ? 'O Android mostrou apenas parte da média'
        : 'Ativa o acesso aos teus ficheiros';
    final body = _limitedAccess
        ? 'A análise atual é parcial. Podes ampliar o acesso nas permissões do sistema.'
        : 'A Espaceiro só vê os ficheiros que autorizares. Nada é enviado para a nuvem.';
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(body, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _requestingAccess ? null : _requestAccess,
            child: Text(
              _requestingAccess ? 'A solicitar…' : 'Permitir acesso',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.orangeSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.orange),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              _scanStatus == ScannerStatus.error
                  ? 'A análise não terminou. A última versão concluída continua disponível.'
                  : _error!,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressCard() {
    final paused = _scanStatus == ScannerStatus.paused;
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                paused ? 'Análise em pausa' : 'A analisar…',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              Text(
                '${_scanner.indexedCount} encontrados',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: const LinearProgressIndicator(
              minHeight: 6,
              backgroundColor: AppColors.surfaceMuted,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              TextButton(
                onPressed: () {
                  if (paused) {
                    unawaited(_scanner.resume());
                  } else {
                    unawaited(_scanner.pause());
                  }
                },
                child: Text(paused ? 'Retomar' : 'Pausar'),
              ),
              TextButton(
                onPressed: () => unawaited(_scanner.cancel()),
                child: const Text('Cancelar'),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => context.push('/library', extra: {'partial': true}),
                child: const Text('Ver resultados'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWhatsappEntry() {
    final overview = _overview;
    final count = overview?.whatsappCount ?? 0;
    final bytes = overview?.whatsappBytes ?? 0;
    return Semantics(
      button: true,
      label: 'WhatsApp, $count itens, ${_formatBytes(bytes)}',
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => context.push('/whatsapp'),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    color: AppColors.orangeSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.chat_bubble_outline,
                    color: AppColors.orange,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'WhatsApp',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        count > 0
                            ? '$count itens · ${_formatBytes(bytes)}'
                            : 'Sem média acessível nesta análise',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReviewSection() {
    final suggestions = _overview?.suggestions ?? const <ReviewSuggestion>[];
    final visible = suggestions.where((s) => !s.isEmpty).toList();
    final whatsapp = suggestions
        .where((s) => s.kind == SuggestionKind.whatsapp)
        .firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Para rever',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const Spacer(),
            if (whatsapp != null && whatsapp.count > 0)
              Text(
                '${whatsapp.count + visible.where((s) => s.kind != SuggestionKind.whatsapp).fold<int>(0, (sum, s) => sum + s.count)} itens',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          _buildNoSuggestions()
        else
          ...visible.map(_buildSuggestionRow),
        if (whatsapp != null && whatsapp.isEmpty && visible.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'A biblioteca continua disponível para explorar tudo o que é acessível.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  Widget _buildNoSuggestions() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sem sugestões por agora',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Ainda não há comprovativos com seis meses, vídeos grandes ou capturas de ecrã identificados.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => context.push('/library'),
            child: const Text('Ver todos os ficheiros'),
          ),
        ],
      ),
    );
  }

  Widget _buildSuggestionRow(ReviewSuggestion suggestion) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  suggestion.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 3),
                Text(
                  suggestion.reason,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Text(
                  '${suggestion.count} ${suggestion.count == 1 ? 'item' : 'itens'} · ${_formatBytes(suggestion.bytes)}',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            onPressed: () => _openSuggestion(suggestion),
            child: const Text('Rever'),
          ),
        ],
      ),
    );
  }

  Widget _buildLibraryEntry() {
    final overview = _overview;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.push('/library'),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              const Icon(Icons.folder_outlined, size: 26),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Todos os ficheiros',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      overview == null
                          ? 'Biblioteca local'
                          : '${overview.totalFiles} ficheiros · ${_formatBytes(overview.totalBytes)}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnalysisFooter() {
    final scanning =
        _scanStatus == ScannerStatus.scanning ||
        _scanStatus == ScannerStatus.paused;
    if (scanning) return const SizedBox.shrink();

    final hasSnapshot = _overview?.hasPublishedSnapshot ?? false;
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _startAnalysis,
            icon: const Icon(Icons.play_arrow, size: 20),
            label: Text(
              hasSnapshot ? 'Analisar de novo' : 'Analisar armazenamento',
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'A análise é local. A classificação online só acontece com consentimento explícito.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
