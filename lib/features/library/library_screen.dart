import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/data/repositories/storage_inventory_repository_impl.dart';
import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/storage_overview.dart';
import 'package:livre/features/home/storage_overview_builder.dart';
import 'package:livre/features/library/largest_folders.dart';
import 'package:livre/widgets/media_thumbnail.dart';

/// Biblioteca de todos os ficheiros acessíveis.
///
/// Organiza por tipo, ordena por antiguidade ou tamanho, mostra a origem da
/// data e permite marcar uma seleção restrita ao filtro ativo. Tocar numa
/// miniatura abre a revisão no item e na lista apresentados.
class LibraryScreen extends StatefulWidget {
  final Map<String, dynamic>? arguments;
  final StorageInventoryRepositoryImpl? repository;

  const LibraryScreen({super.key, this.arguments, this.repository});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final StorageInventoryRepositoryImpl _repository =
      widget.repository ?? StorageInventoryRepositoryImpl.shared;
  final ScrollController _scrollController = ScrollController();

  List<IndexedFile> _allFiles = [];
  final Set<String> _selected = {};
  bool _loading = true;
  String? _error;
  String _type = 'all';
  int? _year;
  bool _receiptsOnly = false;
  Set<String>? _fileIds;
  bool _showFolders = false;
  String? _folder;
  List<FolderUsage> _folders = const [];
  Object? _foldersKey;
  late String _title;
  late FileSort _sort;
  int _visibleCount = 60;

  @override
  void initState() {
    super.initState();
    final arguments = widget.arguments ?? const <String, dynamic>{};
    _title = (arguments['title'] as String?) ?? 'Todos os ficheiros';
    _type = (arguments['category'] as String?) ?? 'all';
    _year = (arguments['year'] as num?)?.toInt();
    _receiptsOnly = arguments['receiptsOnly'] == true;
    final ids = arguments['fileIds'];
    if (ids is List) {
      _fileIds = ids.map((id) => id.toString()).toSet();
    }
    _showFolders = arguments['showFolders'] == true;
    _sort = arguments['sort'] == 'largest'
        ? FileSort.largest
        : _receiptsOnly
        ? FileSort.oldest
        : arguments['partial'] == true
        ? FileSort.newest
        : FileSort.oldest;
    _scrollController.addListener(_onScroll);
    _load(includeStaged: arguments['partial'] == true);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 320) {
      final total = _filteredFiles.length;
      if (_visibleCount < total) {
        setState(() {
          _visibleCount = (_visibleCount + 60).clamp(0, total);
        });
      }
    }
  }

  Future<void> _load({bool includeStaged = false}) async {
    try {
      final files = await _repository.queryFiles(includeStaged: includeStaged);
      if (!mounted) return;
      setState(() {
        _allFiles = files;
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

  Map<String, DateTime> get _paymentDates => {
    for (final entry in _repository.receipts.entries)
      if (entry.value.paymentDate != null) entry.key: entry.value.paymentDate!,
  };

  List<IndexedFile> get _filteredFiles {
    final folder = _folder;
    final files = folder == null
        ? _filesInAllFolders
        : _filesInAllFolders.where((f) => folderOf(f) == folder).toList();
    return sortIndexedFiles(files, sort: _sort, paymentDates: _paymentDates);
  }

  List<IndexedFile> get _filesInAllFolders {
    var files = _allFiles;
    if (_fileIds != null) {
      files = files.where((file) => _fileIds!.contains(file.id)).toList();
    }
    if (_type != 'all') {
      files = files.where((file) => _categoryKey(file) == _type).toList();
    }
    if (_receiptsOnly) {
      files = files.where((file) {
        final record = _repository.receiptFor(file.id);
        return record?.isReceipt ?? false;
      }).toList();
    }
    if (_year != null) {
      files = files.where((file) {
        final record = _repository.receiptFor(file.id);
        final date = record?.paymentDate ??
            effectiveFileDate(file).date;
        return date?.year == _year;
      }).toList();
    }
    return files;
  }

  String _categoryKey(IndexedFile file) {
    switch (file.mediaKind) {
      case MediaKind.image:
        return 'images';
      case MediaKind.video:
        return 'videos';
      case MediaKind.audio:
        return 'audio';
      case MediaKind.document:
        return 'documents';
      case MediaKind.other:
        return 'other';
    }
  }

  String _typeLabel(String type) {
    switch (type) {
      case 'images':
        return 'Fotos';
      case 'videos':
        return 'Vídeos';
      case 'audio':
        return 'Áudio';
      case 'documents':
        return 'Documentos';
      case 'other':
        return 'Outros';
      default:
        return 'Tudo';
    }
  }

  List<int> get _availableYears {
    final years = <int>{};
    for (final file in _allFiles) {
      final record = _repository.receiptFor(file.id);
      final date = record?.paymentDate ?? effectiveFileDate(file).date;
      if (date != null) years.add(date.year);
    }
    final result = years.toList()..sort((a, b) => b.compareTo(a));
    return result;
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/'
        '${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  int get _selectedBytes {
    var total = 0;
    for (final file in _allFiles) {
      if (_selected.contains(file.id)) total += file.sizeBytes ?? 0;
    }
    return total;
  }

  String get _activeFilterSummary {
    final parts = <String>[];
    if (_type != 'all') parts.add(_typeLabel(_type));
    if (_receiptsOnly) parts.add('Comprovativos');
    if (_year != null) parts.add('$_year');
    if (_folder != null) parts.add(_folder!);
    return parts.isEmpty ? 'Sem filtros' : parts.join(' · ');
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

  /// Só volta a somar as pastas quando mudam os ficheiros ou os filtros.
  List<FolderUsage> _largestFolders() {
    if (!_showFolders || _loading) return const [];
    final key = (_allFiles, _type, _year, _receiptsOnly);
    if (key != _foldersKey) {
      _foldersKey = key;
      _folders = topFolders(_filesInAllFolders);
    }
    return _folders;
  }

  void _selectFolder(String? folder) {
    setState(() {
      _folder = folder;
      _visibleCount = 60;
      // A selecção não pode incluir itens de pastas escondidas.
      _selected.clear();
    });
  }

  void _selectAllFiltered() {
    setState(() {
      _selected
        ..clear()
        ..addAll(_filteredFiles.map((file) => file.id));
    });
  }

  Future<void> _openFilters() async {
    var type = _type;
    var year = _year;
    var receiptsOnly = _receiptsOnly;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final years = _availableYears;
            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  20 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Filtros',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              type = 'all';
                              year = null;
                              receiptsOnly = false;
                            });
                          },
                          child: const Text('Limpar'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Tipo',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in const [
                          'all',
                          'images',
                          'videos',
                          'audio',
                          'documents',
                        ])
                          ChoiceChip(
                            label: Text(_typeLabel(item)),
                            selected: type == item,
                            onSelected: (_) {
                              setSheetState(() {
                                type = item;
                                if (item != 'documents') {
                                  year = null;
                                  receiptsOnly = false;
                                }
                              });
                            },
                          ),
                      ],
                    ),
                    if (type == 'documents' && years.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Ano da operação',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final item in years)
                            ChoiceChip(
                              label: Text('$item'),
                              selected: year == item,
                              onSelected: (_) {
                                setSheetState(() {
                                  year = year == item ? null : item;
                                });
                              },
                            ),
                        ],
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: receiptsOnly,
                        onChanged: (value) {
                          setSheetState(() {
                            receiptsOnly = value == true;
                          });
                        },
                        title: const Text('Apenas comprovativos'),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('Cancelar'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Aplicar'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (applied != true || !mounted) return;
    setState(() {
      _type = type;
      _year = year;
      _receiptsOnly = receiptsOnly;
      _folder = null;
      _visibleCount = 60;
      // A seleção não pode incluir itens ocultos pelo novo filtro.
      _selected.clear();
    });
  }

  void _openReview(List<IndexedFile> files, int startIndex) {
    if (files.isEmpty) return;
    context.push(
      '/review/context',
      extra: {
        'title': _title,
        'fileIds': files.map((file) => file.id).toList(),
        'startIndex': startIndex,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _loading ? <IndexedFile>[] : _filteredFiles;
    final visible = filtered.take(_visibleCount).toList();
    final folders = _largestFolders();
    final headerCount = folders.isEmpty ? 0 : 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        actions: [
          IconButton(
            tooltip: 'Rever esta lista',
            onPressed: filtered.isEmpty
                ? null
                : () => _openReview(filtered, 0),
            icon: const Icon(Icons.play_circle_outline),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildError()
          : Column(
              children: [
                _buildToolbar(filtered.length),
                if (_type != 'all' ||
                    _year != null ||
                    _receiptsOnly ||
                    _fileIds != null)
                  _buildActiveFilters(),
                const Divider(),
                Expanded(
                  child: filtered.isEmpty
                      ? _buildEmpty()
                      : ListView.separated(
                          controller: _scrollController,
                          itemCount: headerCount + visible.length + 1,
                          separatorBuilder: (context, index) =>
                              const Divider(indent: 84),
                          itemBuilder: (context, position) {
                            final index = position - headerCount;
                            if (index < 0) {
                              return LargestFolders(
                                folders: folders,
                                selectedPath: _folder,
                                onSelected: _selectFolder,
                              );
                            }
                            if (index == visible.length) {
                              return _buildListFooter(
                                shown: visible.length,
                                total: filtered.length,
                              );
                            }
                            return _buildTile(
                              visible[index],
                              index,
                              filtered,
                            );
                          },
                        ),
                ),
              ],
            ),
      bottomNavigationBar: _selected.isEmpty ? null : _buildSelectionBar(),
    );
  }

  Widget _buildToolbar(int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '$count ${count == 1 ? 'ficheiro' : 'ficheiros'}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const Spacer(),
              PopupMenuButton<FileSort>(
                tooltip: 'Ordenar',
                initialValue: _sort,
                onSelected: (sort) {
                  setState(() {
                    _sort = sort;
                    _visibleCount = 60;
                  });
                },
                itemBuilder: (context) => [
                  for (final sort in FileSort.values)
                    PopupMenuItem(
                      value: sort,
                      child: Row(
                        children: [
                          Icon(
                            sort == _sort
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Text(sort.label),
                        ],
                      ),
                    ),
                ],
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _sort.label,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const Icon(Icons.expand_more, size: 18),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Filtros',
                onPressed: _openFilters,
                icon: Badge(
                  isLabelVisible:
                      _type != 'all' || _year != null || _receiptsOnly,
                  backgroundColor: AppColors.orange,
                  child: const Icon(Icons.tune),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Ordenação ativa: ${_sort.label}. Datas sem origem conhecida ficam no fim.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildActiveFilters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _activeFilterSummary,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          TextButton(
            onPressed: _selectAllFiltered,
            child: const Text('Selecionar todos'),
          ),
        ],
      ),
    );
  }

  Widget _buildListFooter({required int shown, required int total}) {
    if (shown >= total) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Fim da lista',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: OutlinedButton(
          onPressed: () => setState(() => _visibleCount += 60),
          child: Text('Mostrar mais (${total - shown})'),
        ),
      ),
    );
  }

  Widget _buildTile(IndexedFile file, int index, List<IndexedFile> filtered) {
    final info = effectiveFileDate(
      file,
      paymentDate: _repository.paymentDateFor(file.id),
    );
    final selected = _selected.contains(file.id);
    final category = _categoryKey(file);
    return Semantics(
      selected: selected,
      label: '${file.displayName ?? 'Sem nome'}, '
          '${formatStorageSize(file.sizeBytes ?? 0)}, '
          '${info.date == null ? 'sem data' : _formatDate(info.date!)}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => _openReview(filtered, index),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: MediaThumbnail(
                  uri: file.contentUri,
                  size: 58,
                  fallbackIcon: _iconFor(category),
                  fallbackColor: AppColors.textMuted,
                  borderRadius: 10,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: InkWell(
                onTap: () => _toggle(file),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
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
                        '${formatStorageSize(file.sizeBytes ?? 0)} · '
                        '${_typeLabel(category)}'
                        '${file.sourceKind != null ? ' · ${file.sourceKind}' : ''}',
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        info.date == null
                            ? 'Sem data'
                            : '${_formatDate(info.date!)} · ${info.origin.shortLabel}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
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
      ),
    );
  }

  IconData _iconFor(String category) {
    switch (category) {
      case 'images':
        return Icons.image_outlined;
      case 'videos':
        return Icons.videocam_outlined;
      case 'audio':
        return Icons.audiotrack;
      case 'documents':
        return Icons.description_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  Widget _buildSelectionBar() {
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
                    '${_selected.length} selecionados',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    formatStorageSize(_selectedBytes),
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
              onPressed: () {
                final selectedFiles = _filteredFiles
                    .where((file) => _selected.contains(file.id))
                    .toList();
                _openReview(selectedFiles, 0);
              },
              child: const Text('Rever seleção'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.folder_open,
              size: 52,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: 14),
            Text(
              _repository.fileCount == 0
                  ? 'Ainda não há análise concluída'
                  : 'Nenhum ficheiro neste filtro',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              _repository.fileCount == 0
                  ? 'Volta ao Início e analisa o armazenamento.'
                  : 'Limpa os filtros para ver todos os ficheiros.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: _repository.fileCount == 0
                  ? () => context.go('/dashboard')
                  : () {
                      setState(() {
                        _type = 'all';
                        _year = null;
                        _receiptsOnly = false;
                        _fileIds = null;
                      });
                    },
              child: Text(
                _repository.fileCount == 0 ? 'Voltar ao Início' : 'Limpar filtros',
              ),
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
              'Não foi possível abrir a biblioteca.',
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
              onPressed: () => _load(),
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }
}
