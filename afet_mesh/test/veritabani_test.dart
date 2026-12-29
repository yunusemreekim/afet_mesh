import 'dart:io';

import 'package:afet_mesh/data/mesaj.dart';
import 'package:afet_mesh/data/mesaj_kaydi.dart';
import 'package:afet_mesh/data/veritabani.dart';
import 'package:afet_mesh/mesh/flooding_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Testler bilgisayarda çalıştığı için sqflite yerine sqflite_common_ffi
/// (masaüstü SQLite) kullanıyoruz; DatabaseHelper kodu aynı.
void main() {
  late Directory klasor;
  late String yol;
  final db = DatabaseHelper.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    klasor = await Directory.systemTemp.createTemp('afet_mesh_test_');
    yol = '${klasor.path}${Platform.pathSeparator}test.db';
    await db.ac(yol: yol, fabrika: databaseFactoryFfi);
  });

  tearDown(() async {
    await db.kapat();
    await klasor.delete(recursive: true);
  });

  MesajKaydi kayit({
    String icerik = 'Merhaba',
    bool benden = false,
    MesajTipi tip = MesajTipi.MESAJ,
    String? olayId,
    int ttl = 8,
  }) {
    return MesajKaydi(
      mesaj: Mesaj.yeni(
        tip: tip,
        gonderenId: 'baskasi',
        gonderenAd: 'Ayşe',
        icerik: icerik,
        enlem: 41.01,
        boylam: 28.97,
        pil: 55,
        olayId: olayId,
      ).copyWith(ttl: ttl),
      benden: benden,
      uzerinden: 'Ali',
      alinma: DateTime.now(),
    );
  }

  test('mesaj kaydedilir ve bütün alanlarıyla geri okunur', () async {
    final k = kayit(icerik: 'Çığ düştü, şu an güvendeyim', tip: MesajTipi.SOS, olayId: 'olay-1');
    expect(await db.mesajKaydet(k), isTrue);

    final okunan = (await db.sonMesajlar()).single;
    expect(okunan.mesaj.toJson(), k.mesaj.toJson());
    expect(okunan.adim, 3); // ttl 8 → 10 - 8 + 1
    expect(okunan.uzerinden, 'Ali');
    expect(okunan.benden, isFalse);
    expect(okunan.senkronize, isFalse);
  });

  test('aynı id ikinci kez eklenmez', () async {
    final k = kayit();
    expect(await db.mesajKaydet(k), isTrue);
    expect(await db.mesajKaydet(k), isFalse); // tekrar
    expect(await db.mesajSayisi(), 1);
  });

  test('yeniden açılışta mesajlar ve görülen id\'ler geri yüklenir', () async {
    final kayitlar = [for (var i = 0; i < 5; i++) kayit(icerik: 'mesaj $i')];
    for (final k in kayitlar) {
      await db.mesajKaydet(k);
      // alinma sırası belli olsun
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }

    // Uygulama kapandı ve açıldı
    await db.kapat();
    await db.ac(yol: yol, fabrika: databaseFactoryFfi);

    final mesajlar = await db.sonMesajlar();
    expect(mesajlar.map((m) => m.mesaj.icerik), ['mesaj 0', 'mesaj 1', 'mesaj 2', 'mesaj 3', 'mesaj 4']);

    // Id'ler eskiden yeniye gelir; router'a yüklenince eski mesaj "tekrar" sayılır
    final idler = await db.sonMesajIdleri();
    expect(idler, kayitlar.map((k) => k.mesaj.id).toList());

    final router = FloodingRouter(benimId: 'ben')..gorulenleriYukle(idler);
    final sonuc = router.gelenMesaj(kayitlar[2].mesaj, 'ali', ['ali']);
    expect(sonuc.karar, Karar.tekrar);
  });

  test('son 1000 id sınırı: en eski mesajlar hafızaya yüklenmez', () async {
    for (var i = 0; i < 5; i++) {
      await db.mesajKaydet(kayit(icerik: '$i'));
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    final son3 = await db.sonMesajIdleri(limit: 3);
    final hepsi = await db.sonMesajIdleri();
    expect(son3, hepsi.sublist(2)); // en yeni 3 tanesi, sırası korunarak
  });

  test('SOS ve GUVENDEYIM mesajları ayrıca sorgulanabilir', () async {
    await db.mesajKaydet(kayit(tip: MesajTipi.MESAJ));
    await db.mesajKaydet(kayit(tip: MesajTipi.SOS, olayId: 'o1'));
    await db.mesajKaydet(kayit(tip: MesajTipi.GUVENDEYIM, olayId: 'o1'));
    final sosler = await db.sosMesajlari();
    expect(sosler.map((k) => k.mesaj.tip), [MesajTipi.SOS, MesajTipi.GUVENDEYIM]);
    expect(sosler.every((k) => k.mesaj.olayId == 'o1'), isTrue);
  });

  test('cihaz bağlandı/koptu: tek satır, son görülme ve durum güncellenir', () async {
    await db.cihazGoruldu('Ali', bagli: true, endpointId: 'e1');
    final ilk = (await db.cihazlar()).single;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await db.cihazGoruldu('Ali', bagli: false);

    final son = (await db.cihazlar()).single;
    expect(son.bagli, isFalse);
    expect(son.sonEndpointId, 'e1'); // null gelince eskisi korunur
    expect(son.ilkGorulme, ilk.ilkGorulme);
    expect(son.sonGorulme.isAfter(ilk.sonGorulme), isTrue);

    await db.cihazGoruldu('Ayşe', bagli: true);
    await db.tumCihazlarKopuk();
    expect((await db.cihazlar()).every((c) => !c.bagli), isTrue);
  });
}
