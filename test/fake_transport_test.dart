import 'dart:typed_data';

import 'package:afet_mesh/data/mesaj.dart';
import 'package:afet_mesh/mesh/fake_transport.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testte her adım 2 ms sürsün, otomatik mesaj olmasın
FakeTransport hizliAg(SahteTopoloji t) => FakeTransport(
      topoloji: t,
      otomatikMesaj: false,
      gecikme: () => const Duration(milliseconds: 2),
    );

Future<void> bekle([int ms = 100]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  late List<String> loglar;
  late List<(String, Uint8List)> gelenler;
  late Map<String, String> bagli;

  FakeTransport kur(SahteTopoloji t) {
    final ag = hizliAg(t);
    loglar = [];
    gelenler = [];
    bagli = {};
    ag.onLog = loglar.add;
    ag.onVeriGeldi = (id, veri) => gelenler.add((id, veri));
    ag.onBaglandi = (id, ad) => bagli[id] = ad;
    return ag;
  }

  test('Zincir: sadece Ali doğrudan bağlı', () async {
    final ag = kur(SahteTopoloji.zincir);
    await ag.baslat('Ben');
    await bekle();
    expect(bagli, {'sahte-ali': 'Ali'});
    await ag.durdur();
  });

  test('Zincir: Zeynep\'in mesajı bana 4 adımda, tek kez, Ali üzerinden gelir', () async {
    final ag = kur(SahteTopoloji.zincir);
    await ag.baslat('Ben');
    await bekle();

    ag.sahteMesajGonder('sahte-zeynep', 'Selam');
    await bekle();

    expect(gelenler.length, 1);
    final (kimden, veri) = gelenler.single;
    final m = Mesaj.fromBytes(veri);
    expect(kimden, 'sahte-ali');
    expect(m.gonderenAd, 'Zeynep');
    expect(m.adimSayisi, 4);
    await ag.durdur();
  });

  test('Zincir: benim mesajım Zeynep\'e 4 adımda ulaşır', () async {
    final ag = kur(SahteTopoloji.zincir);
    await ag.baslat('Ben');
    await bekle();

    final m = Mesaj.yeni(
      tip: MesajTipi.MESAJ,
      gonderenId: 'ben-kimlik',
      gonderenAd: 'Ben',
      icerik: 'Herkese selam',
    );
    await ag.gonder('sahte-ali', m.toBytes());
    await bekle();

    expect(loglar, contains(startsWith('[Zeynep] ALINDI (4 adım')));
    expect(loglar.where((l) => l.contains('TEKRAR')), isEmpty);
    await ag.durdur();
  });

  test('Döngülü: tekrar gelen mesaj atılır, bana yine tek kez gelir', () async {
    final ag = kur(SahteTopoloji.dongulu);
    await ag.baslat('Ben');
    await bekle();

    ag.sahteMesajGonder('sahte-zeynep', 'Döngü testi');
    await bekle();

    expect(gelenler.length, 1);
    // Zeynep → Mehmet → Ali → Ben: kısayol sayesinde 3 adım
    expect(Mesaj.fromBytes(gelenler.single.$2).adimSayisi, 3);
    expect(loglar, contains(contains('TEKRAR, ATILDI')));
    await ag.durdur();
  });

  test('Bağlı olmayan sahte cihaza gönderim hata verir', () async {
    final ag = kur(SahteTopoloji.zincir);
    await ag.baslat('Ben');
    await bekle();
    expect(() => ag.gonder('sahte-zeynep', Uint8List(1)), throwsStateError);
    await ag.durdur();
  });
}
