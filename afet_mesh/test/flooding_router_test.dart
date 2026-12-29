import 'package:afet_mesh/data/mesaj.dart';
import 'package:afet_mesh/mesh/flooding_router.dart';
import 'package:flutter_test/flutter_test.dart';

/// Testlerde kullanılan örnek mesaj (başkası yazmış)
Mesaj ornekMesaj({
  String gonderenId = 'baskasi',
  int ttl = Mesaj.baslangicTtl,
  MesajTipi tip = MesajTipi.MESAJ,
}) {
  return Mesaj.yeni(
    tip: tip,
    gonderenId: gonderenId,
    gonderenAd: 'Başkası',
    icerik: 'Merhaba',
  ).copyWith(ttl: ttl);
}

/// Zamanlayıcısız, senkron ağ simülasyonu. Her düğümün kendi router'ı vardır;
/// paketler bir kuyrukta sırayla işlenir. Sonsuz döngü olursa test patlar.
class SenkronAg {
  final Map<String, Set<String>> komsular = {};
  final Map<String, FloodingRouter> routerlar = {};
  final Map<String, int> alinanSayisi = {}; // düğüm -> kaç kez "yeni" aldı
  final Map<String, int> adimlar = {}; // düğüm -> mesajı kaçıncı adımda aldı
  int tekrarSayisi = 0;
  int engellenenSayisi = 0; // banlı gönderen yüzünden atılan paket
  int iletimSayisi = 0; // ağda taşınan toplam paket

  SenkronAg(List<List<String>> kenarlar) {
    for (final k in kenarlar) {
      komsular.putIfAbsent(k[0], () => {}).add(k[1]);
      komsular.putIfAbsent(k[1], () => {}).add(k[0]);
    }
    for (final d in komsular.keys) {
      routerlar[d] = FloodingRouter(benimId: d);
    }
  }

  /// [kaynak] düğüm yeni bir mesaj yazar; ağ sakinleşene kadar paketleri taşı.
  void yay(String kaynak, {MesajTipi tip = MesajTipi.MESAJ}) {
    final mesaj = ornekMesaj(gonderenId: kaynak, tip: tip);
    final kuyruk = <(String kime, String kimden, Mesaj m)>[];

    for (final h in routerlar[kaynak]!.kendiMesajim(mesaj, komsular[kaynak]!)) {
      kuyruk.add((h, kaynak, mesaj));
    }

    while (kuyruk.isNotEmpty) {
      iletimSayisi++;
      if (iletimSayisi > 10000) fail('Sonsuz döngü: paketler bitmiyor');

      final (kime, kimden, m) = kuyruk.removeAt(0);
      final sonuc = routerlar[kime]!.gelenMesaj(m, kimden, komsular[kime]!);
      if (sonuc.karar == Karar.tekrar) tekrarSayisi++;
      if (sonuc.karar == Karar.engellendi) engellenenSayisi++;
      if (sonuc.karar == Karar.yeni) {
        alinanSayisi[kime] = (alinanSayisi[kime] ?? 0) + 1;
        adimlar[kime] = m.adimSayisi;
      }
      final kopya = sonuc.iletilecek;
      if (kopya != null) {
        for (final h in sonuc.hedefler) {
          kuyruk.add((h, kime, kopya));
        }
      }
    }
  }
}

void main() {
  group('FloodingRouter', () {
    test('tekrar eden id atılır', () {
      final r = FloodingRouter(benimId: 'ben');
      final m = ornekMesaj();

      expect(r.gelenMesaj(m, 'a', ['a', 'b']).karar, Karar.yeni);
      // Aynı mesaj başka bir komşudan tekrar gelirse
      expect(r.gelenMesaj(m, 'b', ['a', 'b']).karar, Karar.tekrar);
      // ...ve tekrar eden mesaj kimseye iletilmez
      expect(r.gelenMesaj(m, 'a', ['a', 'b']).hedefler, isEmpty);
    });

    test('ttl 0 olan mesaj gösterilir ama iletilmez', () {
      final r = FloodingRouter(benimId: 'ben');
      final sonuc = r.gelenMesaj(ornekMesaj(ttl: 0), 'a', ['a', 'b', 'c']);

      expect(sonuc.karar, Karar.yeni);
      expect(sonuc.iletilecek, isNull);
      expect(sonuc.hedefler, isEmpty);
      expect(sonuc.ttlBitti, isTrue);
    });

    test('ttl 1 olan mesaj ttl 0 ile iletilir', () {
      final r = FloodingRouter(benimId: 'ben');
      final sonuc = r.gelenMesaj(ornekMesaj(ttl: 1), 'a', ['a', 'b']);
      expect(sonuc.iletilecek!.ttl, 0);
    });

    test('mesaj geldiği cihaza geri gönderilmez', () {
      final r = FloodingRouter(benimId: 'ben');
      final sonuc = r.gelenMesaj(ornekMesaj(ttl: 5), 'a', ['a', 'b', 'c']);

      expect(sonuc.hedefler, unorderedEquals(['b', 'c']));
      expect(sonuc.hedefler, isNot(contains('a')));
      expect(sonuc.iletilecek!.ttl, 4); // bir azaltıldı
    });

    test('kendi mesajım geri gelirse gösterilmez', () {
      final r = FloodingRouter(benimId: 'ben');
      final benim = ornekMesaj(gonderenId: 'ben');

      expect(r.kendiMesajim(benim, ['a', 'b']), ['a', 'b']);
      final sonuc = r.gelenMesaj(benim, 'b', ['a', 'b']);
      expect(sonuc.karar, Karar.kendiMesajim);
      expect(sonuc.hedefler, isEmpty);
    });

    test('görülen id kümesi kapasiteyi aşmaz, en eskisi unutulur', () {
      final r = FloodingRouter(benimId: 'ben', kapasite: 3);
      final mesajlar = List.generate(4, (_) => ornekMesaj());
      for (final m in mesajlar) {
        r.gelenMesaj(m, 'a', ['a']);
      }
      expect(r.gorulenSayisi, 3);
      expect(r.gorulduMu(mesajlar.first.id), isFalse); // en eski silindi
      expect(r.gorulduMu(mesajlar.last.id), isTrue);
    });

    test('banlı gönderenin MESAJ\'ı engellenir: gösterilmez, iletilmez, id görüldü sayılır', () {
      final r = FloodingRouter(benimId: 'ben')..banlilar = {'banli'};
      final m = ornekMesaj(gonderenId: 'banli', ttl: 5);

      final sonuc = r.gelenMesaj(m, 'a', ['a', 'b', 'c']);
      expect(sonuc.karar, Karar.engellendi);
      expect(sonuc.iletilecek, isNull);
      expect(sonuc.hedefler, isEmpty);
      expect(r.gorulduMu(m.id), isTrue);
      // Aynı paket başka komşudan gelirse artık "tekrar"
      expect(r.gelenMesaj(m, 'b', ['a', 'b', 'c']).karar, Karar.tekrar);
    });

    test('banlı gönderenin SOS\'u ve GUVENDEYIM\'i engellenmez, normal iletilir', () {
      final r = FloodingRouter(benimId: 'ben')..banlilar = {'banli'};

      final guvende = ornekMesaj(gonderenId: 'banli', tip: MesajTipi.GUVENDEYIM);
      expect(r.gelenMesaj(guvende, 'a', ['a', 'b']).karar, Karar.yeni);

      final sos = r.gelenMesaj(ornekMesaj(gonderenId: 'banli', ttl: 5, tip: MesajTipi.SOS), 'a', ['a', 'b']);
      expect(sos.karar, Karar.yeni);
      expect(sos.hedefler, ['b']);
      expect(sos.iletilecek!.ttl, 4);
    });

    test('banlı olmayan gönderen etkilenmez', () {
      final r = FloodingRouter(benimId: 'ben')..banlilar = {'banli'};
      expect(r.gelenMesaj(ornekMesaj(gonderenId: 'temiz'), 'a', ['a', 'b']).karar, Karar.yeni);
    });
  });

  group('Ağ simülasyonu', () {
    test('zincirde mesaj 4 adımda en uca ulaşır', () {
      final ag = SenkronAg([
        ['ben', 'ali'],
        ['ali', 'ayse'],
        ['ayse', 'mehmet'],
        ['mehmet', 'zeynep'],
      ]);
      ag.yay('ben');
      expect(ag.adimlar['zeynep'], 4);
      expect(ag.alinanSayisi.values, everyElement(1)); // herkes tam 1 kez
      expect(ag.tekrarSayisi, 0); // zincirde tekrar olmaz
    });

    test('döngülü topolojide sonsuz döngü olmaz, herkes 1 kez alır', () {
      // Üçgen (ali-ayse-mehmet) + kare (mehmet-zeynep-can-ayse) + tam bağlı kısım
      final ag = SenkronAg([
        ['ben', 'ali'],
        ['ali', 'ayse'],
        ['ayse', 'mehmet'],
        ['mehmet', 'ali'],
        ['mehmet', 'zeynep'],
        ['zeynep', 'can'],
        ['can', 'ayse'],
        ['can', 'ben'],
      ]);
      ag.yay('ben');

      // Kuyruk boşaldı (yoksa SenkronAg fail ederdi) ve:
      expect(ag.alinanSayisi.keys, unorderedEquals(['ali', 'ayse', 'mehmet', 'zeynep', 'can']));
      expect(ag.alinanSayisi.values, everyElement(1));
      expect(ag.tekrarSayisi, greaterThan(0)); // döngüler tekrar üretti ama atıldı

      // Her düğüm bir mesajı en fazla bir kez iletir, yani toplam paket sayısı
      // kenar sayısının iki katını geçemez.
      expect(ag.iletimSayisi, lessThanOrEqualTo(2 * 8));
    });

    test('TTL uzun zincirde yayılmayı sınırlar', () {
      // n0 — n1 — ... — n15
      final ag = SenkronAg([
        for (var i = 0; i < 15; i++) ['n$i', 'n${i + 1}'],
      ]);
      ag.yay('n0');
      // ttl 10 ile başlayan mesaj en fazla 11 adım gider
      expect(ag.adimlar['n11'], 11);
      expect(ag.alinanSayisi.containsKey('n12'), isFalse);
    });

    test('banlı kişinin MESAJ\'ı ilk komşuda durur, SOS\'u zincirin sonuna ulaşır', () {
      // zeynep banlı; herkesin router'ı ban listesini biliyor
      final ag = SenkronAg([
        ['zeynep', 'mehmet'],
        ['mehmet', 'ayse'],
        ['ayse', 'ali'],
        ['ali', 'ben'],
      ]);
      for (final r in ag.routerlar.values) {
        r.banlilar = {'zeynep'};
      }

      ag.yay('zeynep');
      expect(ag.alinanSayisi, isEmpty); // kimse göstermedi
      expect(ag.engellenenSayisi, 1); // sadece mehmet aldı ve attı
      expect(ag.iletimSayisi, 1); // mehmet kimseye iletmedi

      ag.yay('zeynep', tip: MesajTipi.SOS);
      expect(ag.adimlar['ben'], 4); // SOS herkese ulaştı
      expect(ag.alinanSayisi.keys, unorderedEquals(['mehmet', 'ayse', 'ali', 'ben']));
    });
  });
}
