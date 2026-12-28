import 'package:flutter_test/flutter_test.dart';
import 'package:livre/app/format/storage_size.dart';

void main() {
  test('usa unidades decimais e vírgula, como o Android', () {
    expect(formatStorageSize(128000000000), '128 GB');
    expect(formatStorageSize(6400000000), '6,4 GB');
    expect(formatStorageSize(6000000000), '6 GB');
    expect(formatStorageSize(250000000), '250 MB');
    expect(formatStorageSize(1500), '1,5 KB');
    expect(formatStorageSize(999), '999 B');
  });

  test('zero e valores negativos mostram 0 B', () {
    expect(formatStorageSize(0), '0 B');
    expect(formatStorageSize(-5), '0 B');
  });

  test('passa à unidade seguinte quando o arredondamento chega a mil', () {
    expect(formatStorageSize(999950000), '1 GB');
    expect(formatStorageSize(9960000000), '10 GB');
  });

  test('uma capacidade de 1 TB aparece em TB', () {
    expect(formatStorageSize(1000000000000), '1 TB');
  });
}
