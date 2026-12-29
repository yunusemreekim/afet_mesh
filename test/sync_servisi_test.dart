import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:afet_mesh/data/konum.dart';
import 'package:afet_mesh/data/mesaj.dart';
import 'package:afet_mesh/data/mesaj_kaydi.dart';
import 'package:afet_mesh/data/sync_servisi.dart';
import 'package:afet_mesh/data/toplanma_alani.dart';
import 'package:afet_mesh/data/veritabani.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// SyncServisi'ni gerçek sunucu yerine sahte bir HTTP istemcisiyle (MockClient)
/// ve bilgisayardaki SQLite ile (sqflite_common_ffi) dener.
void main() {
  late Directory klasor;
  final db = DatabaseHelper.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    klasor = await Directory.systemTemp.createTemp('afet_mesh_sync_');
    await db.ac(yol: '${klasor.path}${Platform.pathSeparator}test.db', fabrika: databaseFactoryFfi);
  });

  tearDown(() async {
    await db.kapat();
    await klasor.delete(recursive: true);
  });

  /// Veritabanına bir mesaj yazar: benden=true kendi mesajım, değilse mesh'ten gelen
  Future<MesajKaydi> mesajEkle({required bool benden, MesajTipi tip = MesajTipi.MESAJ}) async {
    final k = MesajKaydi(
      mesaj: Mesaj.yeni(
        tip: tip,
        gonderenId: benden ? 'benim-id' : 'mehmet-id',
        gonderenAd: benden ? 'Ben' : 'Mehmet',
        icerik: benden ? 'Ben iyiyim' : 'Enkaz altındayım',
      ).copyWith(ttl: benden ? 10 : 7),
      benden: benden,
      uzerinden: benden ? null : 'Ali',
      alinma: DateTime.now(),
    );
    await db.mesajKaydet(k);
    return k;
  }

  /// Sahte sunucu: gelen istekleri kaydeder, [mesajCevabi] ile cevap verir
  final istekler = <http.Request>[];
  late FutureOr<http.Response> Function(http.Request) mesajCevabi;

  /// /api/banlilar cevabı; null ise uç yok (eski sunucu gibi 404 döner)
  http.Response Function()? banliCevabi;

  MockClient sahteSunucu() {
    istekler.clear();
    mesajCevabi = (_) => http.Response('{"yeni":1,"tekrar":0,"gecersiz":0}', 200);
    banliCevabi = null;
    return MockClient((istek) async {
      istekler.add(istek);
      switch (istek.url.path) {
        case '/api/kullanicilar':
          return http.Response('{}', 200);
        case '/api/mesajlar/toplu':
          return mesajCevabi(istek);
        case '/api/toplanma-alanlari':
          // Sunucu UTF-8 gönderir; Türkçe harfler bozulmadan gelmeli
          return http.Response.bytes(
            utf8.encode(jsonEncode([
              {'id': 1, 'ad': 'Yoğurtçu Parkı (örnek)', 'enlem': 40.9845, 'boylam': 29.033, 'aciklama': 'Kadıköy'},
              {'id': 2, 'ad': 'Maçka Parkı (örnek)', 'enlem': 41.044, 'boylam': 28.993, 'aciklama': null},
            ])),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        case '/api/banlilar':
          final cevap = banliCevabi;
          if (cevap != null) return cevap();
      }
      return http.Response('yok', 404);
    });
  }

  List<http.Request> topluIstekleri() => istekler.where((i) => i.url.path == '/api/mesajlar/toplu').toList();

  SyncServisi yeniServis({
    required http.Client istemci,
    List<ConnectivityResult> Function()? baglanti,
    Stream<List<ConnectivityResult>>? degisim,
  }) =>
      SyncServisi(
        db: db,
        istemci: istemci,
        aralik: const Duration(hours: 1), // testte zamanlayıcı araya girmesin
        baglantiKontrol: () async => (baglanti ?? () => [ConnectivityResult.wifi])(),
        baglantiDegisimi: degisim ?? const Stream.empty(),
      );

  /// baslat() ilk senkronizasyonu arka planda başlatır; bitmesini bekle
  Future<void> bitmesiniBekle(SyncServisi s) async {
    await Future<void>.delayed(Duration.zero);
    while (s.calisiyor) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<SyncServisi> baslat(SyncServisi s) async {
    await s.baslat(kimlik: () => (id: 'benim-id', ad: 'Ben'));
    await bitmesiniBekle(s);
    return s;
  }

  test('internet varken benim VE mesh\'ten aldığım tüm mesajlar gönderilir, sonra senkronize=1', () async {
    await mesajEkle(benden: true);
    await mesajEkle(benden: true, tip: MesajTipi.SOS);
    final gelen = await mesajEkle(benden: false, tip: MesajTipi.SOS);
    await mesajEkle(benden: false);
    await mesajEkle(benden: false);

    final s = await baslat(yeniServis(istemci: sahteSunucu()));

    expect(topluIstekleri(), hasLength(1));
    final govde = jsonDecode(topluIstekleri().single.body) as Map<String, dynamic>;
    expect(govde['iletenCihazId'], 'benim-id');
    final mesajlar = (govde['mesajlar'] as List).cast<Map<String, dynamic>>();
    expect(mesajlar, hasLength(5));
    // Mehmet'in SOS'u da gitti (ana fikir); 7 TTL ile geldi → 4. adım
    final mehmetinSosu = mesajlar.singleWhere((m) => m['id'] == gelen.mesaj.id);
    expect(mehmetinSosu['gonderenAd'], 'Mehmet');
    expect(mehmetinSosu['adim'], 4);
    expect(mesajlar.where((m) => m['gonderenId'] == 'benim-id').map((m) => m['adim']), everyElement(0));

    expect(await db.senkronizeEdilmemisSayisi(), 0);
    expect(s.gonderilenMesaj, 5);
    expect(s.bekleyenMesaj, 0);
    expect(s.sonSenkron, isNotNull);
    expect(s.sonHata, isNull);

    // İkinci tur: gönderilecek yeni mesaj yok → toplu istek atılmaz
    expect(await s.senkronizeEt(), SyncSonucu.basarili);
    expect(topluIstekleri(), hasLength(1));
    s.dispose();
  });

  test('toplanma alanları indirilir, SQLite\'a yazılır (Türkçe harfler bozulmadan)', () async {
    final s = await baslat(yeniServis(istemci: sahteSunucu()));

    expect(s.toplanmaAlanlari.map((a) => a.ad), ['Yoğurtçu Parkı (örnek)', 'Maçka Parkı (örnek)']);
    final kayitli = await db.toplanmaAlanlari();
    expect(kayitli.first.ad, 'Yoğurtçu Parkı (örnek)');
    expect(kayitli.first.aciklama, 'Kadıköy');
    s.dispose();
  });

  test('sunucu hata verirse mesajlar bekler, hata fırlatılmaz', () async {
    await mesajEkle(benden: false, tip: MesajTipi.SOS);
    final istemci = sahteSunucu();
    mesajCevabi = (_) => http.Response('sunucu hatasi', 500);

    final s = await baslat(yeniServis(istemci: istemci));

    expect(s.sonHata, 'HTTP 500');
    expect(s.sonSenkron, isNull);
    expect(await db.senkronizeEdilmemisSayisi(), 1);
    expect(s.bekleyenMesaj, 1);
    s.dispose();
  });

  test('sunucuya hiç ulaşılamazsa sessizce bekler; ulaşılınca gönderir', () async {
    await mesajEkle(benden: true);
    final istemci = sahteSunucu();
    mesajCevabi = (_) => throw http.ClientException('Connection refused');

    final s = await baslat(yeniServis(istemci: istemci));
    expect(s.sonHata, isNotNull);
    expect(await db.senkronizeEdilmemisSayisi(), 1);

    // Sunucu açıldı
    mesajCevabi = (_) => http.Response('{"yeni":1,"tekrar":0,"gecersiz":0}', 200);
    expect(await s.senkronizeEt(), SyncSonucu.basarili);
    expect(await db.senkronizeEdilmemisSayisi(), 0);
    expect(s.sonHata, isNull);
    s.dispose();
  });

  test('internet yokken hiç istek atılmaz; bağlantı gelince kendiliğinden gönderir', () async {
    await mesajEkle(benden: false, tip: MesajTipi.SOS);
    var baglanti = [ConnectivityResult.none];
    final degisim = StreamController<List<ConnectivityResult>>();

    final s = await baslat(yeniServis(istemci: sahteSunucu(), baglanti: () => baglanti, degisim: degisim.stream));
    expect(istekler, isEmpty);

    // Telefon Wi-Fi'a bağlandı
    baglanti = [ConnectivityResult.wifi];
    degisim.add(baglanti);
    await bitmesiniBekle(s);

    expect(topluIstekleri(), hasLength(1));
    expect(await db.senkronizeEdilmemisSayisi(), 0);
    await degisim.close();
    s.dispose();
  });

  test('adres http:// ve port olmadan yazılsa da düzgün kaydedilir', () async {
    final s = yeniServis(istemci: sahteSunucu());
    await s.adresDegistir(' 192.168.1.20:5080/ ');
    expect(s.adres, 'http://192.168.1.20:5080');
    await s.adresDegistir('192.168.1.21');
    expect(s.adres, 'http://192.168.1.21:5080');
    await s.adresDegistir('https://afetmesh.example.org');
    expect(s.adres, 'https://afetmesh.example.org');
    await bitmesiniBekle(s);
    s.dispose();
  });

  group('ban listesi', () {
    File banDosyasi() => File('${klasor.path}/banlilar.json');

    test('her senkronda indirilir, banlilar.json\'a yazılır, dinleyiciye bildirilir', () async {
      await mesajEkle(benden: false);
      final istemci = sahteSunucu();
      // Yeni sunucu toplu yüklemede "engellendi" sayısını da döner
      mesajCevabi = (_) => http.Response('{"yeni":0,"tekrar":0,"gecersiz":0,"engellendi":1}', 200);
      banliCevabi = () => http.Response('["mehmet-id","kotu-id"]', 200);

      final s = yeniServis(istemci: istemci);
      final bildirilen = <Set<String>>[];
      s.addListener(() => bildirilen.add(s.banlilar));
      await s.baslat(klasor: klasor.path, kimlik: () => (id: 'benim-id', ad: 'Ben'));
      await bitmesiniBekle(s);

      expect(s.banlilar, {'mehmet-id', 'kotu-id'});
      expect(bildirilen.last, {'mehmet-id', 'kotu-id'});
      expect(jsonDecode(await banDosyasi().readAsString()), unorderedEquals(['mehmet-id', 'kotu-id']));
      // Engellenen mesaj da gönderildi sayılır (yoksa sonsuza dek tekrar denenirdi)
      expect(await db.senkronizeEdilmemisSayisi(), 0);
      expect(s.sonHata, isNull);

      // Ban kaldırıldı: bir sonraki senkronda liste ve dosya güncellenir
      banliCevabi = () => http.Response('["kotu-id"]', 200);
      expect(await s.senkronizeEt(), SyncSonucu.basarili);
      expect(s.banlilar, {'kotu-id'});
      expect(jsonDecode(await banDosyasi().readAsString()), ['kotu-id']);
      s.dispose();
    });

    test('eski sunucu 404 dönerse senkron yine başarılı, liste boş kalır', () async {
      await mesajEkle(benden: true);
      final s = yeniServis(istemci: sahteSunucu()); // banliCevabi null → 404

      await s.baslat(klasor: klasor.path, kimlik: () => (id: 'benim-id', ad: 'Ben'));
      await bitmesiniBekle(s);

      expect(istekler.where((i) => i.url.path == '/api/banlilar'), hasLength(1));
      expect(s.sonHata, isNull);
      expect(s.sonSenkron, isNotNull);
      expect(s.banlilar, isEmpty);
      expect(await db.senkronizeEdilmemisSayisi(), 0);
      expect(await s.senkronizeEt(), SyncSonucu.basarili);
      s.dispose();
    });

    test('ban ucu 500 verirse senkron başarısız sayılır, eski liste korunur', () async {
      await banDosyasi().writeAsString('["eski-id"]');
      final istemci = sahteSunucu();
      banliCevabi = () => http.Response('hata', 500);

      final s = yeniServis(istemci: istemci);
      await s.baslat(klasor: klasor.path, kimlik: () => (id: 'benim-id', ad: 'Ben'));
      await bitmesiniBekle(s);

      expect(s.sonHata, 'HTTP 500');
      expect(s.banlilar, {'eski-id'});
      s.dispose();
    });

    test('internet yokken açılışta dosyadaki liste yüklenir', () async {
      await banDosyasi().writeAsString('["mehmet-id"]');
      final s = yeniServis(istemci: sahteSunucu(), baglanti: () => [ConnectivityResult.none]);

      await s.baslat(klasor: klasor.path, kimlik: () => (id: 'benim-id', ad: 'Ben'));
      await bitmesiniBekle(s);

      expect(istekler, isEmpty);
      expect(s.banlilar, {'mehmet-id'});
      s.dispose();
    });
  });

  test('en yakın 3 toplanma alanı yakından uzağa', () {
    const ben = Konum(41.0, 29.0);
    ToplanmaAlani alan(int id, double metre) {
      final k = ben.kaydir(metre, 90);
      return ToplanmaAlani(id: id, ad: 'A$id', enlem: k.enlem, boylam: k.boylam);
    }

    final sonuc = ToplanmaAlani.enYakinlar([alan(1, 900), alan(2, 100), alan(3, 5000), alan(4, 400)], ben);
    expect(sonuc.map((a) => a.id), [2, 4, 1]);
  });
}
