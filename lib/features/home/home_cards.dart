import 'dart:async';

import 'package:flutter/material.dart';

import 'package:livre/app/format/storage_size.dart';
import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/features/scanner/scanner_service.dart';

/// Aviso com uma acção opcional: permissões e erros.
class HomeNotice extends StatelessWidget {
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;

  const HomeNotice({
    super.key,
    required this.title,
    this.body,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(title, style: textTheme.titleMedium),
          ),
          if (body != null) ...[
            const SizedBox(height: 4),
            Text(body!, style: textTheme.bodyMedium),
          ],
          if (actionLabel != null) ...[
            const SizedBox(height: 16),
            FilledButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// Entrada para uma secção: WhatsApp e biblioteca.
class HomeEntry extends StatelessWidget {
  final IconData icon;
  final bool highlighted;
  final String title;
  final int count;
  final int bytes;
  final String itemNoun;
  final String emptyText;
  final VoidCallback onTap;

  const HomeEntry({
    super.key,
    required this.icon,
    this.highlighted = false,
    required this.title,
    required this.count,
    required this.bytes,
    required this.itemNoun,
    required this.emptyText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      button: true,
      child: MergeSemantics(
        child: _Card(
          onTap: onTap,
          child: Row(
            children: [
              if (highlighted)
                CircleAvatar(
                  radius: 24,
                  backgroundColor: AppColors.orangeSoft,
                  child: Icon(icon, color: AppColors.categoryWhatsapp, size: 24),
                )
              else
                Icon(icon, size: 24),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      count > 0
                          ? '${formatStorageSize(bytes)} · $count $itemNoun'
                          : emptyText,
                      style: textTheme.bodyMedium,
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
}

class ScanProgressCard extends StatelessWidget {
  final ScannerService scanner;
  final bool isPaused;
  final VoidCallback onShowResults;

  const ScanProgressCard({
    super.key,
    required this.scanner,
    required this.isPaused,
    required this.onShowResults,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isPaused ? 'Análise em pausa' : 'A analisar…',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          StreamBuilder<ScannerPhaseResult>(
            stream: scanner.phaseStream,
            builder: (context, _) => Text(
              '${scanner.indexedCount} encontrados',
              style: textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: 12),
          LinearProgressIndicator(
            // Em pausa, a barra não deve parecer que continua a trabalhar.
            value: isPaused ? 0 : null,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            semanticsLabel: 'Progresso da análise',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () =>
                    unawaited(isPaused ? scanner.resume() : scanner.pause()),
                child: Text(isPaused ? 'Retomar' : 'Pausar'),
              ),
              TextButton(
                onPressed: () => unawaited(scanner.cancel()),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: onShowResults,
                child: const Text('Ver resultados'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _Card({required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: double.infinity,
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );
  }
}
