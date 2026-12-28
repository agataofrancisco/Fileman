import 'package:livre/app/format/storage_size.dart';
import 'package:livre/domain/entities/cleanup_period.dart';
import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/receipt_record.dart';
import 'package:livre/domain/entities/review_suggestion.dart';

enum CleanupType {
  videos('Vídeos', 'vídeo', 'vídeos'),
  photos('Fotos', 'foto', 'fotos'),
  audio('Áudio', 'áudio', 'áudios'),
  documents('Documentos', 'documento', 'documentos'),
  receipts('Comprovativos', 'comprovativo', 'comprovativos');

  const CleanupType(this.label, this.singular, this.plural);
  final String label;
  final String singular;
  final String plural;
}

/// Conjunto de ficheiros mostrado: só WhatsApp, ou comprovativos de todo o lado.
enum CleanupScope { whatsapp, allReceipts }

class CleanupItem {
  final IndexedFile file;
  final DateTime? date;

  /// Comprovativo sem data de pagamento lida; usa a data do ficheiro.
  final bool isApproximate;

  const CleanupItem({
    required this.file,
    required this.date,
    this.isApproximate = false,
  });

  int get bytes => file.sizeBytes ?? 0;
}

int bytesOf(Iterable<CleanupItem> items) =>
    items.fold(0, (sum, item) => sum + item.bytes);

/// "1 vídeo", "84 comprovativos"; sem tipo, "3 itens".
String countLabel(int count, CleanupType? type) =>
    '$count ${count == 1 ? type?.singular ?? 'item' : type?.plural ?? 'itens'}';

bool isRecent(DateTime date, DateTime now) =>
    !const OlderThanSixMonths().contains(date, now);

/// Só conta como comprovativo o que foi reconhecido com confiança.
bool isTrustedReceipt(ReceiptRecord? record) =>
    record != null && record.isReceipt && record.confidence >= 0.6;

/// Junta os ficheiros por tipo, do mais velho para o mais novo. Cada ficheiro
/// fica num só tipo e os comprovativos têm precedência.
Map<CleanupType, List<CleanupItem>> groupByType(
  Iterable<IndexedFile> files,
  Map<String, ReceiptRecord> receipts,
  CleanupScope scope,
) {
  final groups = {
    for (final type
        in scope == CleanupScope.whatsapp
            ? CleanupType.values
            : const [CleanupType.receipts])
      type: <CleanupItem>[],
  };
  for (final file in files) {
    if (file.protected) continue;
    if (scope == CleanupScope.whatsapp && !_isWhatsappMedia(file)) continue;
    final record = receipts[file.id];
    final trusted = isTrustedReceipt(record);
    final type = trusted ? CleanupType.receipts : _typeOf(file.mediaKind);
    final paidAt = trusted ? record!.paymentDate : null;
    groups[type]?.add(
      CleanupItem(
        file: file,
        date: effectiveFileDate(file, paymentDate: paidAt).date?.toLocal(),
        isApproximate: trusted && paidAt == null,
      ),
    );
  }
  for (final items in groups.values) {
    items.sort(_oldestFirst);
  }
  return groups;
}

final _whatsappMediaFolder = RegExp(
  r'whatsapp[^/]*/media/',
  caseSensitive: false,
);

/// Só média trocada nas conversas. As cópias das conversas, as chaves e os
/// ficheiros internos do WhatsApp estão fora de `Media` e nunca entram.
bool _isWhatsappMedia(IndexedFile file) {
  final isWhatsapp = isWhatsappFile(
    sourceKind: file.sourceKind,
    relativePath: file.relativePath,
    displayName: file.displayName,
  );
  if (!isWhatsapp || (file.displayName ?? '').startsWith('.')) return false;
  return file.mediaKind != MediaKind.document ||
      _whatsappMediaFolder.hasMatch('${file.relativePath ?? ''}/');
}

CleanupType? _typeOf(MediaKind kind) => switch (kind) {
  MediaKind.video => CleanupType.videos,
  MediaKind.image => CleanupType.photos,
  MediaKind.audio => CleanupType.audio,
  MediaKind.document => CleanupType.documents,
  MediaKind.other => null,
};

int _oldestFirst(CleanupItem a, CleanupItem b) {
  if (a.date == null || b.date == null) {
    return (a.date == null ? 1 : 0) - (b.date == null ? 1 : 0);
  }
  final byDate = a.date!.compareTo(b.date!);
  return byDate != 0
      ? byDate
      : (a.file.displayName ?? '').compareTo(b.file.displayName ?? '');
}

class CleanupMonth {
  final DateTime month;
  final List<CleanupItem> items;
  const CleanupMonth({required this.month, required this.items});
}

/// O que cabe no período; os ficheiros sem data ficam fora do total.
class PeriodSelection {
  final List<CleanupMonth> months;
  final List<CleanupItem> undated;
  final int count;
  final int bytes;
  final int recentCount;

  const PeriodSelection({
    required this.months,
    required this.undated,
    required this.count,
    required this.bytes,
    required this.recentCount,
  });
}

/// Filtra [items], já do mais velho para o mais novo, e agrupa-os por mês.
PeriodSelection selectPeriod(
  List<CleanupItem> items,
  CleanupPeriod period,
  DateTime now,
) {
  final byMonth = <DateTime, List<CleanupItem>>{};
  final undated = <CleanupItem>[];
  var count = 0, bytes = 0, recentCount = 0;
  for (final item in items) {
    final date = item.date;
    if (date == null) {
      undated.add(item);
    } else if (period.contains(date, now)) {
      byMonth.putIfAbsent(DateTime(date.year, date.month), () => []).add(item);
      count++;
      bytes += item.bytes;
      if (isRecent(date, now)) recentCount++;
    }
  }
  return PeriodSelection(
    months: [
      for (final entry in byMonth.entries)
        CleanupMonth(month: entry.key, items: entry.value),
    ],
    undated: undated,
    count: count,
    bytes: bytes,
    recentCount: recentCount,
  );
}

/// "Janeiro a Março de 2025: 84 comprovativos, 12 MB", a partir dos marcados.
String selectionSummary(Iterable<CleanupItem> marked, CleanupType? type) {
  final amount =
      '${countLabel(marked.length, type)}, ${formatStorageSize(bytesOf(marked))}';
  final months = {
    for (final item in marked)
      if (item.date case final date?) DateTime(date.year, date.month),
  }.toList()..sort();
  if (months.isEmpty) return 'Sem data: $amount';
  final first = months.first;
  final last = months.last;
  final span = (last.year - first.year) * 12 + last.month - first.month + 1;
  final when = switch (months.length) {
    1 => monthLabel(first),
    final count when count == span => monthPairLabel(first, last, 'a'),
    2 => monthPairLabel(first, last, 'e'),
    final count => '$count meses entre ${monthPairLabel(first, last, 'e')}',
  };
  return '$when: $amount';
}
