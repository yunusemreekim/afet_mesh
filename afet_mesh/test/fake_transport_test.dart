import 'dart:typed_data';

import 'package:afet_mesh/data/konum.dart';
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

  test('Ban: banlı Zeynep\'in mesajı Mehmet\'te durur, SOS\'u bana ulaşır', () async {
    final ag = kur(SahteTopoloji.zincir);
    // Liste başlatmadan önce verilir; ağ kurulurken router'lara aktarılmalı
    ag.banlilar = {'sahte-zeynep-kimlik'};
    await ag.baslat('Ben');
    await bekle();

    ag.sahteMesajGonder('sahte-zeynep', 'Reklam');
    await bekle();
    expect(gelenler, isEmpty);
    expect(loglar, contains(startsWith('[Mehmet] BANLI GÖNDEREN, ATILDI')));

    ag.sahteSosBaslat('sahte-zeynep');
    await bekle();
    expect(gelenler.length, 1);
    expect(Mesaj.fromBytes(gelenler.single.$2).tip, MesajTipi.SOS);

    // Ban kalkınca (çalışırken) normal mesaj yine geçer
    ag.banlilar = {};
    ag.sahteMesajGonder('sahte-zeynep', 'Selam');
    await bekle();
    expect(gelenler.length, 2);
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

  test('Mehmet SOS: tekrarlar yeni id, aynı olayId; güvende aynı olayId ile kapanır', () async {
    final ag = FakeTransport(
      topoloji: SahteTopoloji.zincir,
      otomatikMesaj: false,
      sosAraligi: const Duration(milliseconds: 60),
      merkez: () => const Konum(41.0, 29.0),
      gecikme: () => const Duration(milliseconds: 2),
    );
    final gelenler = <Mesaj>[];
    ag.onVeriGeldi = (id, veri) => gelenler.add(Mesaj.fromBytes(veri));
    await ag.baslat('Ben');
    await bekle(30);

    ag.sahteSosBaslat('sahte-mehmet');
    await bekle(150); // ilk SOS + en az 1-2 tekrar
    ag.sahteGuvende('sahte-mehmet');
    await bekle(50);
    await ag.durdur();

    final sosler = gelenler.where((m) => m.tip == MesajTipi.SOS).toList();
    final guvende = gelenler.where((m) => m.tip == MesajTipi.GUVENDEYIM).single;
    expect(sosler.length, greaterThanOrEqualTo(2));
    expect(sosler.map((m) => m.id).toSet().length, sosler.length); // hepsi farklı id
    expect(sosler.map((m) => m.olayId).toSet(), {guvende.olayId}); // hepsi aynı olay
    expect(sosler.first.adimSayisi, 3); // Mehmet → Ayşe → Ali → Ben

    // Sahte konum benim konumuma 50-800 m uzaklıkta
    final uzaklik = const Konum(41.0, 29.0).mesafe(Konum(sosler.first.enlem!, sosler.first.boylam!));
    expect(uzaklik, inInclusiveRange(50, 800));
  });
}
