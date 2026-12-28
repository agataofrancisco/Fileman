import 'package:flutter/material.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/storage_overview.dart';

/// Frase que resume se o telefone está apertado.
String spaceMessage(SpaceStatus space) {
  final free = formatStorageSize(space.freeBytes);
  final total = formatStorageSize(space.totalBytes);
  // "6 GB livres de 128": a unidade só se repete quando é diferente.
  final sameUnit = free.split(' ').last == total.split(' ').last;
  final shownTotal = sameUnit ? total.split(' ').first : total;
  final advice = space.isComfortable
      ? 'Há folga, não precisas de apagar nada.'
      : 'Liberta ${formatStorageSize(space.missingBytes)} para ficares à vontade.';
  return 'Tens $free livres de $shownTotal. $advice';
}

class SpaceStatusSection extends StatelessWidget {
  final SpaceStatus? space;
  final DateTime? analysedAt;
  final VoidCallback onRetry;

  const SpaceStatusSection({
    super.key,
    required this.space,
    required this.analysedAt,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final space = this.space;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (space == null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              'Não consegui ler o espaço do telefone',
              style: textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onRetry,
            child: const Text('Tentar de novo'),
          ),
        ] else ...[
          // A frase seguinte diz o mesmo; o leitor de ecrã só precisa dela.
          ExcludeSemantics(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    formatStorageSize(space.freeBytes),
                    style: textTheme.displayLarge,
                  ),
                  const SizedBox(width: 8),
                  Text('livres', style: textTheme.bodyMedium),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(spaceMessage(space), style: textTheme.titleMedium),
        ],
        const SizedBox(height: 4),
        Text(
          analysedAt == null
              ? 'Ainda sem análise'
              : 'Última análise: ${_formatDate(analysedAt!)}',
          style: textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} '
        'às ${two(local.hour)}:${two(local.minute)}';
  }
}
