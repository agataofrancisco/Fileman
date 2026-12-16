import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/widgets/media_thumbnail.dart';

/// Secção dedicada ao WhatsApp.
///
/// Abre em **Vídeos**, com **Fotos** e **Documentos** ao mesmo nível e **Áudio**
/// numa opção secundária. A média é agrupada por mês quando há data disponível.
/// A entrada por pastas continua disponível para quem quer a árvore completa.
class WhatsappHubScreen extends StatefulWidget {
  const WhatsappHubScreen({super.key});

  @override
  State<WhatsappHubScreen> createState() => _WhatsappHubScreenState();
}

class _WhatsappHubScreenState extends State<WhatsappHubScreen> {
  static const _months = [
    '',
    'Janeiro',
    'Fevereiro',
    'Março',
    'Abril',
    'Maio',
    'Junho',
    'Julho',
    'Agosto',
    'Setembro',
    'Outubro',
    'Novembro',
    'Dezembro',
  ];

  final StorageInventoryRepositoryImpl _repository =
      StorageInventoryRepositoryImpl.shared;

  List<IndexedFile> _whatsappFiles = [];
  final Set<String> _selected = {};
  String _type = 'videos';
  int? _year;
  bool _receiptsOnly = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final files = await _repository.queryFiles();
      if (!mounted) return;
      setState(() {
        _whatsappFiles = files
            .where(
              (file) => isWhatsappFile(
                sourceKind: file.sourceKind,
                relativePath: file.relativePath,
                displayName: file.displayName,
              ),
            )
            .toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  List<IndexedFile> get _typeFiles {
    var files = _whatsappFiles.where((file) {
      switch (_type) {
        case 'videos':
          return file.mediaKind == MediaKind.video;
        case 'images':
          return file.mediaKind == MediaKind.image;
        case 'documents':
          return file.mediaKind == MediaKind.document;
        case 'audio':
          return file.mediaKind == MediaKind.audio;
        default:
          return true;
      }
    }).toList();

    if (_type == 'documents') {
      if (_receiptsOnly) {
        files = files.where((file) {
          return _repository.receiptFor(file.id)?.isReceipt ?? false;
        }).toList();
      }
      if (_year != null) {
        files = files.where((file) {
          final date = _repository.receiptFor(file.id)?.paymentDate ??
              effectiveFileDate(file).date;
          return date?.year == _year;
        }).toList();
      }
    }
    return sortIndexedFiles(
      files,
      sort: FileSort.newest,
      paymentDates: _paymentDates,
    );
  }

  Map<String, DateTime> get _paymentDates => {
    for (final entry in _repository.receipts.entries)
      if (entry.value.paymentDate != null) entry.key: entry.value.paymentDate!,
  };

  List<int> get _documentYears {
    final years = <int>{};
    for (final file in _whatsappFiles) {
      if (file.mediaKind != MediaKind.document) continue;
      final date = _repository.receiptFor(file.id)?.paymentDate ??
          effectiveFileDate(file).date;
      if (date != null) years.add(date.year);
    }
    return years.toList()..sort((a, b) => b.compareTo(a));
  }

  List<_MonthGroup> get _groups {
    final groups = <String, _MonthGroup>{};
    for (final file in _typeFiles) {
      final info = effectiveFileDate(
        file,
        paymentDate: _repository.paymentDateFor(file.id),
      );
      final date = info.date;
      final key = date == null
          ? 'sem_data'
          : '${date.year}-${date.month.toString().padLeft(2, '0')}';
      groups.putIfAbsent(
        key,
        () => _MonthGroup(
          key: key,
          label: date == null
              ? 'Sem data'
              : '${_months[date.month]} ${date.year}',
          files: [],
        ),
      ).files.add(file);
    }
    final ordered = groups.values.toList()
      ..sort((a, b) {
        if (a.key == 'sem_data') return 1;
        if (b.key == 'sem_data') return -1;
        return b.key.compareTo(a.key);
      });
    for (final group in ordered) {
      group.bytes = group.files.fold(
        0,
        (sum, file) => sum + (file.sizeBytes ?? 0),
      );
    }
    return ordered;
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Sem data';
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  int get _selectedBytes {
    var total = 0;
    for (final file in _whatsappFiles) {
      if (_selected.contains(file.id)) total += file.sizeBytes ?? 0;
    }
    return total;
  }

  void _toggle(IndexedFile file) {
    setState(() {
      if (_selected.contains(file.id)) {
        _selected.remove(file.id);
      } else {
        _selected.add(file.id);
      }
    });
  }

  void _openReview(List<IndexedFile> files, int startIndex) {
    if (files.isEmpty) return;
    context.push(
      '/review/context',
      extra: {
        'title': 'WhatsApp · ${_typeLabel(_type)}',
        'fileIds': files.map((file) => file.id).toList(),
        'startIndex': startIndex,
      },
    );
  }

  String _typeLabel(String type) {
    switch (type) {
      case 'videos':
        return 'Vídeos';
      case 'images':
        return 'Fotos';
      case 'documents':
        return 'Documentos';
      case 'audio':
        return 'Áudio';
      default:
        return 'Tudo';
    }
  }

  Future<void> _correctDate(IndexedFile file) async {
    final record = _repository.receiptFor(file.id);
    final initial = record?.paymentDate ??
        effectiveFileDate(file).date ??
        DateTime.now();
    final chosen = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      helpText: 'Data do pagamento',
      cancelText: 'Cancelar',
      confirmText: 'Guardar',
    );
    if (chosen == null) return;
    await _repository.setPaymentDate(file.id, chosen);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Data guardada no índice local. A regra de seis meses foi recalculada.',
        ),
      ),
    );
  }

  void _openClassification(IndexedFile file) {
    context.push(
      '/classification',
      extra: {'uri': file.contentUri, 'fileId': file.id},
    );
  }

  @override
  Widget build(BuildContext context) {
    final files = _loading ? <IndexedFile>[] : _typeFiles;
    final groups = _loading ? <_MonthGroup>[] : _groups;
    final totalBytes = _whatsappFiles.fold(
      0,
      (sum, file) => sum + (file.sizeBytes ?? 0),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('WhatsApp'),
        actions: [
          TextButton(
            onPressed: () => context.push('/whatsapp/folders'),
            child: const Text('Por pastas'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildError()
          : RefreshIndicator(
              onRefresh: _load,
              color: AppColors.orange,
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        Text(
                          '${_whatsappFiles.length} itens · ${_formatBytes(totalBytes)}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Apenas a média que o Android e as permissões permitem. Conversas e bases de dados do WhatsApp não são acedidas.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        _buildTypeSelector(),
                        if (_type == 'documents') ...[
                          const SizedBox(height: 12),
                          _buildDocumentFilters(),
                        ],
                        const SizedBox(height: 8),
                      ]),
                    ),
                  ),
                  if (files.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _buildEmpty(),
                    )
                  else
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final group = groups[index];
                          return _buildMonthGroup(group);
                        },
                        childCount: groups.length,
                      ),
                    ),
                  const SliverPadding(
                    padding: EdgeInsets.only(bottom: 32),
                  ),
                ],
              ),
            ),
      bottomNavigationBar: _selected.isEmpty ? null : _buildSelectionBar(files),
    );
  }

  Widget _buildTypeSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (final type in const ['videos', 'images', 'documents'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(_typeLabel(type)),
                  selected: _type == type,
                  onSelected: (_) => setState(() {
                    _type = type;
                    _year = null;
                    _receiptsOnly = false;
                    _selected.clear();
                  }),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        TextButton.icon(
          onPressed: () => setState(() {
            _type = 'audio';
            _year = null;
            _receiptsOnly = false;
            _selected.clear();
          }),
          icon: Icon(
            _type == 'audio'
                ? Icons.radio_button_checked
                : Icons.audiotrack_outlined,
            size: 18,
          ),
          label: const Text('Áudio'),
          style: TextButton.styleFrom(
            foregroundColor: _type == 'audio'
                ? AppColors.orange
                : AppColors.textSecondary,
            padding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  Widget _buildDocumentFilters() {
    final years = _documentYears;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Comprovativos'),
              selected: _receiptsOnly,
              onSelected: (value) => setState(() {
                _receiptsOnly = value;
                _selected.clear();
              }),
            ),
            for (final year in years)
              ChoiceChip(
                label: Text('$year'),
                selected: _year == year,
                onSelected: (_) => setState(() {
                  _year = _year == year ? null : year;
                  _selected.clear();
                }),
              ),
          ],
        ),
        if (_receiptsOnly || _year != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              [
                if (_receiptsOnly) 'Comprovativos',
                if (_year != null) 'Ano $_year',
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  Widget _buildMonthGroup(_MonthGroup group) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          child: Row(
            children: [
              Text(
                group.label,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Spacer(),
              Text(
                '${group.files.length} · ${_formatBytes(group.bytes)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        ...group.files.map(_buildFileRow),
        const Divider(),
      ],
    );
  }

  Widget _buildFileRow(IndexedFile file) {
    final record = _repository.receiptFor(file.id);
    final info = effectiveFileDate(
      file,
      paymentDate: record?.paymentDate,
    );
    final selected = _selected.contains(file.id);
    final isDocument = file.mediaKind == MediaKind.document;
    final index = _typeFiles.indexWhere((item) => item.id == file.id);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _openReview(_typeFiles, index < 0 ? 0 : index),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: MediaThumbnail(
                uri: file.contentUri,
                size: 62,
                fallbackIcon: isDocument
                    ? Icons.description_outlined
                    : file.mediaKind == MediaKind.video
                    ? Icons.videocam_outlined
                    : file.mediaKind == MediaKind.audio
                    ? Icons.audiotrack
                    : Icons.image_outlined,
                fallbackColor: AppColors.textMuted,
                borderRadius: 10,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: InkWell(
              onTap: () => _toggle(file),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.displayName ?? 'Sem nome',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_formatBytes(file.sizeBytes ?? 0)} · ${_formatDate(info.date)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  if (isDocument && record != null)
                    Text(
                      record.isReceipt
                          ? 'Comprovativo · pagamento ${_formatDate(record.paymentDate)}'
                          : 'Documento classificado',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.orange,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (isDocument)
            PopupMenuButton<String>(
              tooltip: 'Ações do documento',
              onSelected: (value) {
                if (value == 'date') _correctDate(file);
                if (value == 'classify') _openClassification(file);
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'date',
                  child: Text('Corrigir data do pagamento'),
                ),
                PopupMenuItem(
                  value: 'classify',
                  child: Text('Identificar comprovativo'),
                ),
              ],
            ),
          const SizedBox(width: 2),
          Semantics(
            button: true,
            selected: selected,
            label: selected ? 'Desmarcar' : 'Marcar',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => _toggle(file),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? AppColors.orange : Colors.transparent,
                  border: Border.all(
                    color: selected ? AppColors.orange : AppColors.border,
                    width: 1.5,
                  ),
                ),
                child: selected
                    ? const Icon(Icons.check, size: 17, color: Colors.white)
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionBar(List<IndexedFile> files) {
    final selectedFiles =
        files.where((file) => _selected.contains(file.id)).toList();
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${selectedFiles.length} selecionados',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    _formatBytes(_selectedBytes),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => setState(_selected.clear),
              child: const Text('Limpar'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => _openReview(selectedFiles, 0),
              child: const Text('Rever seleção'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    final hasAnyWhatsapp = _whatsappFiles.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.chat_bubble_outline,
              size: 52,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: 14),
            Text(
              hasAnyWhatsapp
                  ? 'Sem ${_typeLabel(_type).toLowerCase()} neste filtro'
                  : 'Sem média do WhatsApp acessível',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              hasAnyWhatsapp
                  ? 'Limpa os filtros ou abre a vista por pastas.'
                  : 'Analisa o armazenamento ou escolhe a pasta do WhatsApp para ampliar a cobertura.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => context.push('/whatsapp/folders'),
              child: const Text('Abrir vista por pastas'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, color: AppColors.error, size: 48),
            const SizedBox(height: 12),
            Text(
              'Não foi possível abrir o WhatsApp.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _load,
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthGroup {
  final String key;
  final String label;
  final List<IndexedFile> files;
  int bytes = 0;

  _MonthGroup({
    required this.key,
    required this.label,
    required this.files,
  });
}
