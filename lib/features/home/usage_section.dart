import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/domain/entities/storage_overview.dart';

/// Escala de texto a partir da qual os valores passam para baixo do nome.
bool usesStackedLayout(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 13;

String usageLabel(UsageCategory category) => switch (category) {
  UsageCategory.apps => 'Aplicações',
  UsageCategory.videos => 'Vídeos',
  UsageCategory.photos => 'Fotos',
  UsageCategory.whatsapp => 'WhatsApp',
  UsageCategory.documents => 'Documentos',
  UsageCategory.audio => 'Áudio',
  UsageCategory.other => 'Sistema e outros',
};

(IconData, Color) _appearance(UsageCategory category) => switch (category) {
  UsageCategory.apps => (Icons.apps_outlined, AppColors.categoryApps),
  UsageCategory.videos => (Icons.movie_outlined, AppColors.categoryVideos),
  UsageCategory.photos => (Icons.image_outlined, AppColors.categoryPhotos),
  UsageCategory.whatsapp => (
    Icons.chat_bubble_outline,
    AppColors.categoryWhatsapp,
  ),
  UsageCategory.documents => (
    Icons.description_outlined,
    AppColors.categoryDocuments,
  ),
  UsageCategory.audio => (Icons.music_note_outlined, AppColors.categoryAudio),
  UsageCategory.other => (
    Icons.phone_android_outlined,
    AppColors.categoryOther,
  ),
};

/// "O que ocupa espaço": barra e lista das categorias.
class UsageSection extends StatelessWidget {
  final SpaceStatus space;

  /// Vazio enquanto não houver uma análise concluída.
  final List<CategoryUsage> usage;
  final bool isPartial;
  final bool isMeasuringApps;
  final bool needsUsageAccess;
  final ValueChanged<CategoryUsage> onOpen;
  final VoidCallback onAuthorizeApps;

  const UsageSection({
    super.key,
    required this.space,
    required this.usage,
    required this.isPartial,
    required this.isMeasuringApps,
    required this.needsUsageAccess,
    required this.onOpen,
    required this.onAuthorizeApps,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final note = textTheme.bodySmall?.copyWith(color: AppColors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('O que ocupa espaço', style: textTheme.headlineMedium),
        ),
        const SizedBox(height: 16),
        if (usage.isEmpty)
          Text(
            'Analisa o telefone para veres o que ocupa espaço',
            style: textTheme.bodyMedium,
          )
        else ...[
          ExcludeSemantics(child: _UsageBar(space: space, usage: usage)),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'recomendado: '
              '${formatStorageSize(space.recommendedDisplayBytes)} livres',
              style: note,
            ),
          ),
          if (isPartial) ...[
            const SizedBox(height: 8),
            Text(
              'Valores parciais: só contam os ficheiros a que tenho acesso',
              style: note,
            ),
          ],
          const SizedBox(height: 8),
          for (final entry in usage)
            if (entry.bytes != 0) _buildRow(context, entry),
        ],
      ],
    );
  }

  Widget _buildRow(BuildContext context, CategoryUsage entry) {
    final appsUnmeasured = usage.any(
      (item) => item.category == UsageCategory.apps && item.bytes == null,
    );
    final isUnmeasuredApps =
        entry.category == UsageCategory.apps && entry.bytes == null;
    final opensSection =
        entry.category == UsageCategory.apps ||
        entry.category == UsageCategory.whatsapp;
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _UsageRow(
            category: entry.category,
            label: entry.category == UsageCategory.other && appsUnmeasured
                ? 'Sistema, aplicações e outros'
                : usageLabel(entry.category),
            value: entry.bytes != null
                ? formatStorageSize(entry.bytes!)
                : isMeasuringApps
                ? 'a medir…'
                : 'não medido',
            action: opensSection ? 'abrir' : 'abrir ficheiros',
            onTap: opensSection || entry.fileIds.isNotEmpty
                ? () => onOpen(entry)
                : null,
          ),
          if (isUnmeasuredApps && needsUsageAccess && !isMeasuringApps)
            Padding(
              padding: const EdgeInsets.only(left: 32, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Autoriza o acesso de utilização para medir o tamanho',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: onAuthorizeApps,
                    child: const Text(
                      'Autorizar',
                      semanticsLabel: 'Autorizar o acesso de utilização',
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _UsageRow extends StatelessWidget {
  final UsageCategory category;
  final String label;
  final String value;
  final String action;
  final VoidCallback? onTap;

  const _UsageRow({
    required this.category,
    required this.label,
    required this.value,
    required this.action,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final (icon, color) = _appearance(category);
    final stacked = usesStackedLayout(context);
    final valueText = Text(
      value,
      style: textTheme.bodyLarge?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Semantics(
      container: true,
      button: onTap != null,
      label: onTap == null ? '$label, $value' : '$label, $value, $action',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: textTheme.bodyLarge),
                      if (stacked) valueText,
                    ],
                  ),
                ),
              ),
              if (!stacked) ...[const SizedBox(width: 12), valueText],
              const SizedBox(width: 4),
              SizedBox(
                width: 20,
                child: onTap == null
                    ? null
                    : const Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Um segmento por categoria e um traço onde começa o espaço recomendado.
class _UsageBar extends StatelessWidget {
  static const double _height = 16;
  static const double _markOverhang = 4;

  final SpaceStatus space;
  final List<CategoryUsage> usage;

  const _UsageBar({required this.space, required this.usage});

  @override
  Widget build(BuildContext context) {
    final measured = usage.where((entry) => (entry.bytes ?? 0) > 0).toList();
    // O medido pode exceder o usado se o sistema e o índice divergirem.
    final barBytes = math.max(
      space.totalBytes,
      measured.fold<int>(0, (sum, entry) => sum + entry.bytes!),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final markLeft =
            width * (1 - space.recommendedFreeBytes / space.totalBytes);
        return SizedBox(
          height: _height + _markOverhang * 2,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: _markOverhang,
                height: _height,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: ColoredBox(
                    color: AppColors.surfaceMuted,
                    child: Row(
                      children: [
                        for (final entry in measured)
                          Container(
                            width: width * entry.bytes! / barBytes,
                            decoration: BoxDecoration(
                              color: _appearance(entry.category).$2,
                              border: const Border(
                                right: BorderSide(
                                  color: AppColors.surface,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: markLeft - 3,
                top: 0,
                bottom: 0,
                width: 6,
                // O contorno claro separa o traço de segmentos escuros.
                child: const ColoredBox(
                  color: AppColors.background,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 2),
                    child: ColoredBox(color: AppColors.textPrimary),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
