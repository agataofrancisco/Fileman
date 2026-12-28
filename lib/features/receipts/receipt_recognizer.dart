import 'package:livre/domain/entities/file_date.dart';
import 'package:livre/domain/entities/indexed_file.dart';
import 'package:livre/domain/entities/review_suggestion.dart';
import 'package:livre/features/ocr/payment_date_parser.dart';

/// Versão das regras; um registo desta versão não volta a ser lido.
const String localRulesVersion = 'local-rules-v2';

/// Comprovativo reconhecido, com a data do pagamento quando é legível.
class ReceiptMatch {
  final DateTime? date;
  final String reasonCode;
  const ReceiptMatch({required this.date, required this.reasonCode});
}

final _receiptName = RegExp(
  r'^comprovativo_(\d{8})_\d{6}_.*_signed\s*(\(\d+\))?\.pdf$',
  caseSensitive: false,
);

/// Reconhece `comprovativo_AAAAMMDD_HHMMSS_…_signed.pdf` sem abrir o ficheiro.
ReceiptMatch? matchReceiptName(String name) {
  final digits = _receiptName.firstMatch(name.trim())?.group(1);
  final date = digits == null ? null : parseCompactDate(digits);
  if (date == null) return null;
  return ReceiptMatch(date: date, reasonCode: 'nome-de-comprovativo');
}

/// Reconhece um comprovativo digital pelo texto: um termo forte e dois de apoio.
ReceiptMatch? matchReceiptText(String text) {
  final plain = _fold(text);
  final hasTitle =
      plain.contains('comprovativo digital') ||
      plain.contains('multicaixa express');
  if (!hasTitle) return null;
  // Uma factura paga por MULTICAIXA Express continua a ser uma factura.
  if (RegExp(r'\bfact?ura').hasMatch(plain) &&
      RegExp(r'\bnif\b').hasMatch(plain)) {
    return null;
  }
  final support = [
    RegExp(r'data\s*-?\s*hora'),
    RegExp(r'montante'),
    RegExp(r'transacc?ao'),
  ].where((term) => term.hasMatch(plain)).length;
  if (support < 2) return null;
  return ReceiptMatch(
    date: PaymentDateParser.parse(text),
    reasonCode: 'texto-de-comprovativo',
  );
}

/// PDF e imagens de pastas onde costuma haver comprovativos; nunca a câmara.
bool isReceiptCandidate(IndexedFile file) {
  if (!isPdf(file) && !_isReadableImage(file)) return false;
  if (isWhatsappFile(
    sourceKind: file.sourceKind,
    relativePath: file.relativePath,
    displayName: file.displayName,
  )) {
    return true;
  }
  final folders = (file.relativePath ?? '').toLowerCase().split('/');
  if (folders.any(const {'download', 'downloads', 'documents'}.contains)) {
    return true;
  }
  return file.mediaKind == MediaKind.image && looksLikeScreenshot(file);
}

bool isPdf(IndexedFile file) =>
    file.mime == 'application/pdf' ||
    (file.displayName ?? '').toLowerCase().endsWith('.pdf');

/// Os autocolantes do WhatsApp são WebP e não trazem comprovativos.
bool _isReadableImage(IndexedFile file) =>
    file.mediaKind == MediaKind.image &&
    file.mime != 'image/webp' &&
    !(file.displayName ?? '').toLowerCase().endsWith('.webp');

String _fold(String text) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüç';
  const to = 'aaaaaeeeeiiiiooooouuuuc';
  final buffer = StringBuffer();
  for (final char in text.toLowerCase().split('')) {
    final index = from.indexOf(char);
    buffer.write(index < 0 ? char : to[index]);
  }
  return buffer.toString();
}
