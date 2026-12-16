/// Extração determinística de uma data de pagamento a partir de texto local.
///
/// Aceita formatos comuns em documentos de Angola e Portugal. Não inventa uma
/// data: se não encontrar nada válido, devolve `null` e o documento fica fora
/// das sugestões por antiguidade.
class PaymentDateParser {
  static const Map<String, int> _months = {
    'janeiro': 1,
    'fevereiro': 2,
    'março': 3,
    'marco': 3,
    'abril': 4,
    'maio': 5,
    'junho': 6,
    'julho': 7,
    'agosto': 8,
    'setembro': 9,
    'outubro': 10,
    'novembro': 11,
    'dezembro': 12,
    'january': 1,
    'february': 2,
    'march': 3,
    'april': 4,
    'may': 5,
    'june': 6,
    'july': 7,
    'august': 8,
    'september': 9,
    'october': 10,
    'november': 11,
    'december': 12,
  };

  static final RegExp _numeric = RegExp(
    r'\b(\d{1,2})\s*[/\-.]\s*(\d{1,2})\s*[/\-.]\s*(\d{2,4})\b',
  );
  static final RegExp _iso = RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b');
  static final RegExp _monthName = RegExp(
    r'\b(\d{1,2})\s*(?:de\s+)?([A-Za-zÀ-ÿ]+)\s*(?:de\s+)?(\d{4})\b',
    caseSensitive: false,
  );

  /// Devolve a data de pagamento mais plausível.
  static DateTime? parse(String text) {
    if (text.trim().isEmpty) return null;

    // Preferir linhas que identifiquem explicitamente o pagamento ou a data.
    final lines = text.split(RegExp(r'[\r\n]+'));
    for (final line in lines) {
      final lower = line.toLowerCase();
      if (lower.contains('pagamento') ||
          lower.contains('pago') ||
          lower.contains('payment') ||
          lower.contains('data')) {
        final parsed = _parseFormats(line);
        if (parsed != null) return parsed;
      }
    }

    return _parseFormats(text);
  }

  static DateTime? _parseFormats(String text) {
    for (final match in _iso.allMatches(text)) {
      final parsed = _validDate(
        int.parse(match.group(3)!),
        int.parse(match.group(2)!),
        int.parse(match.group(1)!),
      );
      if (parsed != null) return parsed;
    }
    for (final match in _numeric.allMatches(text)) {
      final parsed = _validDate(
        int.parse(match.group(1)!),
        int.parse(match.group(2)!),
        _normaliseYear(match.group(3)!),
      );
      if (parsed != null) return parsed;
    }
    for (final match in _monthName.allMatches(text)) {
      final month = _months[match.group(2)!.toLowerCase()];
      if (month == null) continue;
      final parsed = _validDate(
        int.parse(match.group(1)!),
        month,
        int.parse(match.group(3)!),
      );
      if (parsed != null) return parsed;
    }
    return null;
  }

  static int _normaliseYear(String raw) {
    final year = int.parse(raw);
    if (raw.length == 2) return 2000 + year;
    return year;
  }

  static DateTime? _validDate(int day, int month, int year) {
    if (year < 1900 || year > 2200) return null;
    if (month < 1 || month > 12) return null;
    if (day < 1 || day > 31) return null;
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }
}

/// Indica se o texto descreve um pagamento efetivo (e não apenas uma fatura a
/// pagar). Usado para corroborar a categoria antes de sugerir um comprovativo.
bool corroboratesPayment(String text, {required bool classifiedAsReceipt}) {
  if (!classifiedAsReceipt) return false;
  final lower = text.toLowerCase();
  const markers = [
    'pagamento',
    'pago',
    'receipt',
    'recibo',
    'talão',
    'talao',
    'payment received',
    'valor pago',
    'total pago',
  ];
  return markers.any(lower.contains);
}
