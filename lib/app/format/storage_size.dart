/// Tamanho em unidades decimais (1 GB = 1 000 000 000 bytes) e vírgula
/// decimal, tal como as Definições do Android.
String formatStorageSize(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (unit < units.length - 1 && _rounded(value) >= 1000) {
    value /= 1000;
    unit++;
  }
  final rounded = _rounded(value);
  final text = rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toStringAsFixed(1).replaceAll('.', ',');
  return '$text ${units[unit]}';
}

/// Uma casa decimal abaixo de dez; a partir daí, só a parte inteira.
double _rounded(double value) {
  final oneDecimal = (value * 10).round() / 10;
  return oneDecimal < 10 ? oneDecimal : value.roundToDouble();
}
