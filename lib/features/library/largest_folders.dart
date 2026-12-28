import 'package:flutter/material.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/storage_overview.dart';

/// Pastas que ocupam mais espaço; tocar numa filtra a lista de ficheiros.
class LargestFolders extends StatelessWidget {
  final List<FolderUsage> folders;
  final String? selectedPath;
  final ValueChanged<String?> onSelected;

  const LargestFolders({
    super.key,
    required this.folders,
    required this.selectedPath,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Pastas maiores', style: textTheme.titleMedium),
          ),
          const SizedBox(height: 4),
          for (final folder in folders) _buildFolder(context, folder),
        ],
      ),
    );
  }

  Widget _buildFolder(BuildContext context, FolderUsage folder) {
    final textTheme = Theme.of(context).textTheme;
    final selected = folder.path == selectedPath;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: () => onSelected(selected ? null : folder.path),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.check_circle : Icons.folder_outlined,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Caminho completo: há pastas com o mesmo nome.
                        Text(folder.path, style: textTheme.bodyLarge),
                        Text(
                          '${formatStorageSize(folder.bytes)} · '
                          '${folder.count} '
                          '${folder.count == 1 ? 'ficheiro' : 'ficheiros'}',
                          style: textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
