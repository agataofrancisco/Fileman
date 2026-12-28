import 'package:flutter_test/flutter_test.dart';
import 'package:livre/domain/entities/cleanup_period.dart';

void main() {
  final now = DateTime(2026, 12, 28, 15);

  test('mais de 6 meses conta meses de calendário completos hoje', () {
    const period = OlderThanSixMonths();
    expect(period.contains(DateTime(2026, 6, 28, 23), now), isTrue);
    expect(period.contains(DateTime(2026, 6, 29), now), isFalse);
    expect(period.label, 'com mais de 6 meses');
  });

  test('um ano vai de 1 de Janeiro a 31 de Dezembro', () {
    const period = CalendarYear(2025);
    expect(period.contains(DateTime(2025), now), isTrue);
    expect(period.contains(DateTime(2025, 12, 31, 23, 59), now), isTrue);
    expect(period.contains(DateTime(2026), now), isFalse);
    expect(period.label, 'em 2025');
    expect(period, const CalendarYear(2025));
  });

  test('o intervalo inclui os dois meses por inteiro', () {
    final period = MonthRange(DateTime(2025), DateTime(2025, 3));
    expect(period.contains(DateTime(2025), now), isTrue);
    expect(period.contains(DateTime(2025, 3, 31, 23, 59, 59), now), isTrue);
    expect(period.contains(DateTime(2024, 12, 31, 23, 59), now), isFalse);
    expect(period.contains(DateTime(2025, 4), now), isFalse);
    expect(period.label, 'de Janeiro a Março de 2025');
  });

  test('o intervalo entre anos e o de um só mês têm nome próprio', () {
    expect(
      MonthRange(DateTime(2024, 11), DateTime(2025, 3)).label,
      'de Novembro de 2024 a Março de 2025',
    );
    expect(
      MonthRange(DateTime(2025, 3), DateTime(2025, 3)).label,
      'em Março de 2025',
    );
  });
}
