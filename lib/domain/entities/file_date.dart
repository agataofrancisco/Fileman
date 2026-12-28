import 'indexed_file.dart';

/// Origem da data usada para ordenar e agrupar um ficheiro.
///
/// A interface mostra sempre a origem para que a antiguidade não seja
/// apresentada como um facto absoluto quando o sistema só fornece uma data
/// aproximada.
enum FileDateOrigin { fileName, captured, modified, added, payment, unknown }

extension FileDateOriginLabel on FileDateOrigin {
  String get label {
    switch (this) {
      case FileDateOrigin.fileName:
        return 'data no nome do ficheiro';
      case FileDateOrigin.captured:
        return 'data da captura';
      case FileDateOrigin.modified:
        return 'data de modificação';
      case FileDateOrigin.added:
        return 'data de adição';
      case FileDateOrigin.payment:
        return 'data do pagamento';
      case FileDateOrigin.unknown:
        return 'sem data';
    }
  }

  String get shortLabel {
    switch (this) {
      case FileDateOrigin.fileName:
        return 'Nome do ficheiro';
      case FileDateOrigin.captured:
        return 'Captura';
      case FileDateOrigin.modified:
        return 'Modificação';
      case FileDateOrigin.added:
        return 'Adição';
      case FileDateOrigin.payment:
        return 'Pagamento';
      case FileDateOrigin.unknown:
        return 'Sem data';
    }
  }
}

/// Data efetiva de um ficheiro e a sua origem.
class FileDateInfo {
  final DateTime? date;
  final FileDateOrigin origin;

  const FileDateInfo({required this.date, required this.origin});

  bool get isKnown => date != null;

  static const unknown = FileDateInfo(
    date: null,
    origin: FileDateOrigin.unknown,
  );
}

final _whatsappName = RegExp(
  r'^(?:IMG|VID|AUD|PTT|DOC)-(\d{8})-WA\d+',
  caseSensitive: false,
);

/// Lê `AAAAMMDD`; devolve `null` se a data não existir.
DateTime? parseCompactDate(String digits) {
  final year = int.parse(digits.substring(0, 4));
  final month = int.parse(digits.substring(4, 6));
  final day = int.parse(digits.substring(6, 8));
  final date = DateTime(year, month, day);
  return year >= 2000 && date.month == month && date.day == day ? date : null;
}

/// Escolhe a data a usar para antiguidade.
///
/// O nome dado pelo WhatsApp vale mais do que as datas do sistema, que mudam ao
/// restaurar as mensagens noutro telefone.
///
/// Para média, a captura é a melhor aproximação do momento em que o conteúdo
/// foi criado; depois a modificação e, por último, a adição ao dispositivo.
/// [paymentDate] tem prioridade quando existe (comprovativos corrigidos ou
/// reconhecidos localmente).
FileDateInfo effectiveFileDate(
  IndexedFile file, {
  DateTime? paymentDate,
  FileDateOrigin preferredOrigin = FileDateOrigin.captured,
}) {
  if (paymentDate != null) {
    return FileDateInfo(date: paymentDate, origin: FileDateOrigin.payment);
  }

  final digits = _whatsappName.firstMatch(file.displayName ?? '')?.group(1);
  final named = digits == null ? null : parseCompactDate(digits);
  if (named != null) {
    return FileDateInfo(date: named, origin: FileDateOrigin.fileName);
  }

  final ordered = <(DateTime?, FileDateOrigin)>[
    if (preferredOrigin == FileDateOrigin.captured) ...[
      (file.capturedAt, FileDateOrigin.captured),
      (file.modifiedAt, FileDateOrigin.modified),
      (file.addedAt, FileDateOrigin.added),
    ] else if (preferredOrigin == FileDateOrigin.modified) ...[
      (file.modifiedAt, FileDateOrigin.modified),
      (file.capturedAt, FileDateOrigin.captured),
      (file.addedAt, FileDateOrigin.added),
    ] else ...[
      (file.addedAt, FileDateOrigin.added),
      (file.capturedAt, FileDateOrigin.captured),
      (file.modifiedAt, FileDateOrigin.modified),
    ],
  ];

  for (final entry in ordered) {
    if (entry.$1 != null) {
      return FileDateInfo(date: entry.$1, origin: entry.$2);
    }
  }
  return FileDateInfo.unknown;
}

/// Adiciona meses de calendário, ajustando ao último dia do mês quando o dia
/// original não existe no mês de destino (ex.: 31 de agosto + 6 meses).
DateTime addCalendarMonths(DateTime date, int months) {
  final targetMonthIndex = date.month - 1 + months;
  final targetYear = date.year + targetMonthIndex ~/ 12;
  final targetMonth = targetMonthIndex % 12 + 1;
  final lastDay = DateTime(targetYear, targetMonth + 1, 0).day;
  final day = date.day > lastDay ? lastDay : date.day;
  return DateTime(
    targetYear,
    targetMonth,
    day,
    date.hour,
    date.minute,
    date.second,
    date.millisecond,
    date.microsecond,
  );
}

/// Compara apenas a data (ano, mês, dia) no fuso local.
int compareDateOnly(DateTime a, DateTime b) {
  final localA = a.toLocal();
  final localB = b.toLocal();
  final dayA = DateTime(localA.year, localA.month, localA.day);
  final dayB = DateTime(localB.year, localB.month, localB.day);
  return dayA.compareTo(dayB);
}

/// Ordenação disponível na biblioteca e nas secções.
enum FileSort { oldest, newest, largest }

extension FileSortLabel on FileSort {
  String get label {
    switch (this) {
      case FileSort.oldest:
        return 'Mais antigos';
      case FileSort.newest:
        return 'Mais recentes';
      case FileSort.largest:
        return 'Maiores';
    }
  }
}

/// Ordena ficheiros com uma data conhecida primeiro e os sem data no fim.
///
/// A comparação por antiguidade usa a data efetiva (captura → modificação →
/// adição). Para [FileSort.newest] os mais recentes ficam primeiro; para
/// [FileSort.largest] o tamanho decide e a data serve de desempate.
List<IndexedFile> sortIndexedFiles(
  List<IndexedFile> files, {
  FileSort sort = FileSort.oldest,
  Map<String, DateTime>? paymentDates,
}) {
  final dated = <(IndexedFile, FileDateInfo)>[];
  for (final file in files) {
    dated.add((
      file,
      effectiveFileDate(file, paymentDate: paymentDates?[file.id]),
    ));
  }

  int compareDates(FileDateInfo a, FileDateInfo b, {bool descending = false}) {
    if (a.date == null && b.date == null) return 0;
    if (a.date == null) return 1; // sem data no fim
    if (b.date == null) return -1;
    final byDate = a.date!.compareTo(b.date!);
    return descending ? -byDate : byDate;
  }

  dated.sort((a, b) {
    switch (sort) {
      case FileSort.oldest:
        final byDate = compareDates(a.$2, b.$2);
        if (byDate != 0) return byDate;
        return (a.$1.displayName ?? '').compareTo(b.$1.displayName ?? '');
      case FileSort.newest:
        final byDate = compareDates(a.$2, b.$2, descending: true);
        if (byDate != 0) return byDate;
        return (a.$1.displayName ?? '').compareTo(b.$1.displayName ?? '');
      case FileSort.largest:
        final bySize = (b.$1.sizeBytes ?? 0).compareTo(a.$1.sizeBytes ?? 0);
        if (bySize != 0) return bySize;
        return compareDates(a.$2, b.$2, descending: true);
    }
  });

  return dated.map((entry) => entry.$1).toList();
}
