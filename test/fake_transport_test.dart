import 'dart:convert';
import 'dart:typed_data';

import 'package:afet_mesh/mesh/fake_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('FakeTransport 3 cihaza bağlanır ve mesajı Türkçe karakterlerle yansıtır', () async {
    // Testte rastgele kopma olmasın diye kaos aralığını çok uzun tutuyoruz
    final t = FakeTransport(kaosAraligi: const Duration(hours: 1));
    final bagli = <String, String>{};
    final gelenler = <String>[];
    t.onBaglandi = (id, ad) => bagli[id] = ad;
    t.onVeriGeldi = (id, veri) => gelenler.add(utf8.decode(veri));

    expect(await t.baslat('Test'), isTrue);

    // Sahte cihazlar en geç 4 sn içinde bağlanır
    await Future<void>.delayed(const Duration(milliseconds: 4200));
    expect(bagli.length, 3);

    // Gönderilen mesaj 1.5 sn içinde yankı olarak geri gelir
    await t.gonder('sahte-2', Uint8List.fromList(utf8.encode('Çığ düştü')));
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    expect(gelenler, ['Yankı: Çığ düştü']);

    await t.durdur();
  });

  test('Bağlı olmayan sahte cihaza gönderim hata verir', () async {
    final t = FakeTransport();
    expect(
      () => t.gonder('sahte-1', Uint8List.fromList([1])),
      throwsStateError,
    );
  });
}
