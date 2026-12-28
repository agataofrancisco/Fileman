import 'package:flutter/material.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/features/cleanup/media_cleanup_builder.dart';
import 'package:livre/widgets/media_thumbnail.dart';

String formatDay(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

IconData _iconOf(MediaKind kind) => switch (kind) {
  MediaKind.video => Icons.videocam_outlined,
  MediaKind.image => Icons.image_outlined,
  MediaKind.audio => Icons.audiotrack,
  MediaKind.document || MediaKind.other => Icons.description_outlined,
};

String _nameOf(CleanupItem item) => item.file.displayName ?? 'Sem nome';

/// Um mês, ou o grupo "Sem data", com os seus ficheiros.
class MonthSection extends StatelessWidget {
  final String title;
  final String? note;
  final List<CleanupItem> items;
  final Set<String> marked;

  /// Fotos e vídeos em grelha; o resto em linhas.
  final bool isGrid;
  final bool showFolder;
  final ValueChanged<CleanupItem> onOpen;
  final ValueChanged<String> onToggle;
  final VoidCallback onToggleAll;
  final Widget Function(CleanupItem item)? menuBuilder;

  const MonthSection({
    super.key,
    required this.title,
    this.note,
    required this.items,
    required this.marked,
    required this.isGrid,
    this.showFolder = false,
    required this.onOpen,
    required this.onToggle,
    required this.onToggleAll,
    this.menuBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final isLarge = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _buildHeader(context, isLarge)),
        if (isGrid)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: isLarge ? 2 : 3,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: items.length,
              itemBuilder: (_, index) => _MediaTile(
                key: ValueKey(items[index].file.id),
                item: items[index],
                isMarked: marked.contains(items[index].file.id),
                onOpen: () => onOpen(items[index]),
                onToggle: () => onToggle(items[index].file.id),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (_, index) => _MediaRow(
              key: ValueKey(items[index].file.id),
              item: items[index],
              isMarked: marked.contains(items[index].file.id),
              showFolder: showFolder,
              onOpen: () => onOpen(items[index]),
              onToggle: () => onToggle(items[index].file.id),
              menu: menuBuilder?.call(items[index]),
            ),
          ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, bool isLarge) {
    final text = Theme.of(context).textTheme;
    final markedCount = items
        .where((item) => marked.contains(item.file.id))
        .length;
    final allMarked = markedCount == items.length;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: text.titleLarge)),
        Text(
          markedCount > 0
              ? '$markedCount de ${items.length} '
                    '${markedCount == 1 ? 'marcado' : 'marcados'}'
              : '${items.length} ${items.length == 1 ? 'ficheiro' : 'ficheiros'}'
                    ' · ${formatStorageSize(bytesOf(items))}',
          style: text.bodyMedium,
        ),
      ],
    );
    final button = TextButton(
      onPressed: onToggleAll,
      child: Text(
        allMarked ? 'Desmarcar todos' : 'Marcar todos',
        semanticsLabel:
            '${allMarked ? 'Desmarcar' : 'Marcar'} todos os '
            '${items.length} de $title',
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isLarge) ...[
            heading,
            button,
          ] else
            Row(
              children: [
                Expanded(child: heading),
                button,
              ],
            ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Text(note!, style: text.bodyMedium),
            ),
        ],
      ),
    );
  }
}

class _MarkBox extends StatelessWidget {
  final String name;
  final bool isMarked;
  final bool isOnImage;
  final VoidCallback onToggle;

  const _MarkBox({
    required this.name,
    required this.isMarked,
    this.isOnImage = false,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: isMarked,
      label: 'Marcar $name',
      excludeSemantics: true,
      onTap: onToggle,
      child: InkResponse(
        onTap: onToggle,
        child: SizedBox.square(
          dimension: 48,
          child: Center(
            child: Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isMarked
                    ? AppColors.orange
                    : isOnImage
                    ? Colors.black45
                    : Colors.transparent,
                border: Border.all(
                  color: isMarked
                      ? AppColors.textPrimary
                      : isOnImage
                      ? Colors.white
                      : AppColors.textSecondary,
                  width: 1.5,
                ),
              ),
              child: isMarked
                  ? const Icon(
                      Icons.check,
                      size: 17,
                      color: AppColors.textPrimary,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaTile extends StatelessWidget {
  final CleanupItem item;
  final bool isMarked;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  const _MediaTile({
    super.key,
    required this.item,
    required this.isMarked,
    required this.onOpen,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final size = formatStorageSize(item.bytes);
    final date = item.date;
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              button: true,
              label:
                  'Abrir ${_nameOf(item)}, $size'
                  '${date == null ? '' : ', ${formatDay(date)}'}',
              excludeSemantics: true,
              onTap: onOpen,
              child: GestureDetector(
                onTap: onOpen,
                child: MediaThumbnail(
                  uri: item.file.contentUri,
                  size: constraints.maxWidth,
                  fallbackIcon: _iconOf(item.file.mediaKind),
                  fallbackColor: AppColors.textSecondary,
                ),
              ),
            ),
          ),
          if (item.file.mediaKind == MediaKind.video)
            const IgnorePointer(
              child: Center(
                child: Icon(
                  Icons.play_circle_fill,
                  color: Colors.white,
                  size: 32,
                  shadows: [Shadow(blurRadius: 6)],
                ),
              ),
            ),
          Positioned(
            left: 4,
            bottom: 4,
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    size,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: _MarkBox(
              name: '${_nameOf(item)}, $size',
              isMarked: isMarked,
              isOnImage: true,
              onToggle: onToggle,
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaRow extends StatelessWidget {
  final CleanupItem item;
  final bool isMarked;
  final bool showFolder;
  final VoidCallback onOpen;
  final VoidCallback onToggle;
  final Widget? menu;

  const _MediaRow({
    super.key,
    required this.item,
    required this.isMarked,
    required this.showFolder,
    required this.onOpen,
    required this.onToggle,
    this.menu,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final date = item.date;
    final details = [
      formatStorageSize(item.bytes),
      if (date != null)
        '${formatDay(date)}${item.isApproximate ? ', data aproximada' : ''}',
      if (showFolder) _folderLabel(item.file),
    ].join(' · ');
    // Com texto grande, o menu e a marca empilham-se para dar lugar ao nome.
    final isLarge = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final actions = [
      ?menu,
      _MarkBox(name: _nameOf(item), isMarked: isMarked, onToggle: onToggle),
    ];
    return Padding(
      padding: const EdgeInsets.only(left: 20, right: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                label: 'Abrir ${_nameOf(item)}, $details',
                excludeSemantics: true,
                onTap: onOpen,
                child: InkWell(
                  onTap: onOpen,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        MediaThumbnail(
                          uri: item.file.contentUri,
                          size: 48,
                          fallbackIcon: _iconOf(item.file.mediaKind),
                          fallbackColor: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _nameOf(item),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleMedium,
                              ),
                              Text(details, style: text.bodyMedium),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (isLarge)
              Column(mainAxisSize: MainAxisSize.min, children: actions)
            else
              ...actions,
          ],
        ),
      ),
    );
  }

  String _folderLabel(IndexedFile file) {
    if (isWhatsappFile(
      sourceKind: file.sourceKind,
      relativePath: file.relativePath,
      displayName: file.displayName,
    )) {
      return 'WhatsApp';
    }
    final folders = [
      for (final part in (file.relativePath ?? '').split('/'))
        if (part.isNotEmpty && part != file.displayName) part,
    ];
    return folders.isEmpty ? 'Pasta desconhecida' : folders.last;
  }
}
