import 'package:flutter/material.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/features/home/usage_section.dart';

/// "Para rever": sugestões além do WhatsApp, que tem entrada própria.
class ReviewSection extends StatelessWidget {
  final List<ReviewSuggestion> suggestions;
  final ValueChanged<ReviewSuggestion> onOpen;

  const ReviewSection({
    super.key,
    required this.suggestions,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final visible = suggestions
        .where((s) => s.kind != SuggestionKind.whatsapp && !s.isEmpty)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Para rever', style: textTheme.headlineMedium),
        ),
        const SizedBox(height: 8),
        if (visible.isEmpty)
          Text(
            'Sem sugestões por agora. Aqui aparecem comprovativos com mais de '
            'seis meses, vídeos grandes, capturas de ecrã e duplicados.',
            style: textTheme.bodyMedium,
          )
        else
          for (final suggestion in visible) _buildRow(context, suggestion),
      ],
    );
  }

  Widget _buildRow(BuildContext context, ReviewSuggestion suggestion) {
    final textTheme = Theme.of(context).textTheme;
    final stacked = usesStackedLayout(context);
    final button = OutlinedButton(
      onPressed: () => onOpen(suggestion),
      child: Text('Rever', semanticsLabel: 'Rever ${suggestion.title}'),
    );
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(suggestion.title, style: textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(suggestion.reason, style: textTheme.bodyMedium),
                const SizedBox(height: 4),
                Text(
                  '${suggestion.count} '
                  '${suggestion.count == 1 ? 'item' : 'itens'} · '
                  '${formatStorageSize(suggestion.bytes)}',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                if (stacked) ...[const SizedBox(height: 12), button],
              ],
            ),
          ),
          if (!stacked) ...[const SizedBox(width: 12), button],
        ],
      ),
    );
  }
}
