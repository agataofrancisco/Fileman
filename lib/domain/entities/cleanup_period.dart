import 'package:livre/domain/entities/file_date.dart';

const _monthNames = [
  'Janeiro',
  'Fevereiro',
  'Março',
  'Abril',
  'Maio',
  'Junho',
  'Julho',
  'Agosto',
  'Setembro',
  'Outubro',
  'Novembro',
  'Dezembro',
];

String monthName(int month) => _monthNames[month - 1];

/// "Março de 2025".
String monthLabel(DateTime month) => '${monthName(month.month)} de ${month.year}';

/// Dois meses unidos por [joiner], com o ano dito uma só vez quando é o mesmo.
String monthPairLabel(DateTime first, DateTime last, String joiner) =>
    first.year == last.year
    ? '${monthName(first.month)} $joiner ${monthLabel(last)}'
    : '${monthLabel(first)} $joiner ${monthLabel(last)}';

/// Período escolhido para a limpeza, no fuso local.
sealed class CleanupPeriod {
  const CleanupPeriod();

  bool contains(DateTime date, DateTime now);

  /// Completa uma frase como "Sem vídeos …".
  String get label;
}

/// Ficheiros que já completaram seis meses de calendário.
class OlderThanSixMonths extends CleanupPeriod {
  const OlderThanSixMonths();

  @override
  bool contains(DateTime date, DateTime now) =>
      compareDateOnly(addCalendarMonths(date.toLocal(), 6), now) <= 0;

  @override
  String get label => 'com mais de 6 meses';
}

class CalendarYear extends CleanupPeriod {
  final int year;
  const CalendarYear(this.year);

  @override
  bool contains(DateTime date, DateTime now) => date.toLocal().year == year;

  @override
  String get label => 'em $year';

  @override
  bool operator ==(Object other) => other is CalendarYear && other.year == year;

  @override
  int get hashCode => year.hashCode;
}

/// De um mês até outro, ambos por inteiro.
class MonthRange extends CleanupPeriod {
  final DateTime from;
  final DateTime to;
  const MonthRange(this.from, this.to);

  @override
  bool contains(DateTime date, DateTime now) {
    final local = date.toLocal();
    return !local.isBefore(DateTime(from.year, from.month)) &&
        local.isBefore(DateTime(to.year, to.month + 1));
  }

  @override
  String get label => from.year == to.year && from.month == to.month
      ? 'em ${monthLabel(from)}'
      : 'de ${monthPairLabel(from, to, 'a')}';
}
