import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nenhum ficheiro Java fica na pasta que a compilação ignora', () {
    final ignored = Directory('android/app/src/main/kotlin')
        .listSync(recursive: true)
        .whereType<File>()
        .map((file) => file.path)
        .where((path) => path.endsWith('.java'));

    expect(ignored, isEmpty);
  });
}
