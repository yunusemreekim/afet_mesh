import 'dart:convert';

import 'package:afet_mesh/mesh/nearby_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Türkçe karakterler UTF-8 ile bozulmadan gidip gelir', () {
    const metin = 'Çığ düştü, şöyle böyle: ĞÜŞİÖÇ ığüşöç';
    final bytes = utf8.encode(metin);
    expect(utf8.decode(bytes), metin);
  });

  test('saatMetni iki haneli biçim üretir', () {
    final t = DateTime(2026, 1, 1, 9, 5, 7);
    expect(saatMetni(t), '09:05');
    expect(saatMetni(t, saniye: true), '09:05:07');
  });
}
