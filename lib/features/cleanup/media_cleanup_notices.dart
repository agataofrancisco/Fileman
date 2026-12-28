import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:livre/app/theme/app_theme.dart';
import 'package:livre/features/receipts/receipt_scan_controller.dart';
import 'package:livre/features/scanner/scan_status_provider.dart';
import 'package:livre/features/scanner/scanner_service.dart';

/// Uma linha de contexto por baixo do total.
class NoticeLine extends StatelessWidget {
  final IconData icon;
  final String text;

  const NoticeLine({super.key, required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: AppColors.textSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    ),
  );
}

/// Análise do telefone em curso.
class ScanNotice extends ConsumerWidget {
  const ScanNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(scanStatusProvider) == ScannerStatus.scanning
      ? const NoticeLine(
          icon: Icons.sync,
          text: 'A analisar. Os totais ainda podem subir.',
        )
      : const SizedBox.shrink();
}

/// Reconhecimento de comprovativos; o detalhe só interessa a quem os vê.
class ReceiptScanNotice extends ConsumerWidget {
  final bool isDetailed;

  const ReceiptScanNotice({super.key, required this.isDetailed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scan = ref.watch(receiptScanProvider);
    final notifier = ref.read(receiptScanProvider.notifier);
    final hasFailed = scan.phase == ReceiptScanPhase.error;
    final photosPending = scan.photosLeft > 0;

    if (!isDetailed) {
      return scan.isPending || hasFailed || photosPending
          ? NoticeLine(
              icon: Icons.receipt_long_outlined,
              text: photosPending
                  ? '${scan.photosLeft} fotos por ler. Pode demorar e gastar bateria.'
                  : 'Ainda há comprovativos por reconhecer',
            )
          : const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (scan.isPending)
          NoticeLine(
            icon: Icons.receipt_long_outlined,
            text: 'A reconhecer comprovativos: ${scan.done} de ${scan.total}',
          ),
        if (scan.isPending)
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: Text(
              'Continua enquanto a app estiver aberta',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        if (photosPending && !scan.isReadingPhotos)
          NoticeLine(
            icon: Icons.photo_library,
            text: '${scan.photosLeft} fotos por ler. Pode demorar e gastar bateria.',
          ),
        if (photosPending && !scan.isReadingPhotos)
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              onPressed: notifier.readPhotos,
              child: const Text('Procurar nas fotos'),
            ),
          ),
        if (scan.isReadingPhotos)
          Padding(
            padding: const EdgeInsets.only(left: 28),
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              onPressed: notifier.stopPhotos,
              child: const Text('Parar'),
            ),
          ),
        if (scan.unread > 0)
          NoticeLine(
            icon: Icons.info_outline,
            text: scan.unread == 1
                ? '1 ficheiro não foi lido'
                : '${scan.unread} ficheiros não foram lidos',
          ),
        if (hasFailed)
          Semantics(
            liveRegion: true,
            child: const NoticeLine(
              icon: Icons.error_outline,
              text: 'Não consegui continuar a reconhecer',
            ),
          ),
        if (hasFailed || (scan.unread > 0 && !scan.isPending))
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            onPressed: notifier.retry,
            child: const Text('Tentar novamente'),
          ),
      ],
    );
  }
}
