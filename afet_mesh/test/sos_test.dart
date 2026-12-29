import 'package:afet_mesh/data/konum.dart';
import 'package:afet_mesh/data/mesaj.dart';
import 'package:afet_mesh/data/mesaj_kaydi.dart';
import 'package:afet_mesh/data/sos_durumu.dart';
import 'package:flutter_test/flutter_test.dart';

final _t0 = DateTime.utc(2026, 12, 6, 12, 0, 0);

/// [dakika] sonra yazılmış, [olayId]'li bir SOS/GUVENDEYIM kaydı
MesajKaydi sos({
  required String olayId,
  int dakika = 0,
  MesajTipi tip = MesajTipi.SOS,
  String ad = 'Mehmet',
  double? enlem,
  double? boylam,
  int? pil,
  int ttl = 8,
  bool benden = false,
}) {
  return MesajKaydi(
    mesaj: Mesaj(
      id: 'id-$olayId-$dakika-${tip.name}', // her tekrar FARKLI mesaj id'si
      olayId: olayId, // ama AYNI olay id'si
      tip: tip,
      gonderenId: '$ad-kimlik',
      gonderenAd: ad,
      icerik: tip == MesajTipi.SOS ? 'SOS' : 'Güvendeyim',
      enlem: enlem,
      boylam: boylam,
      pil: pil,
      zaman: _t0.add(Duration(minutes: dakika)),
      ttl: ttl,
    ),
    benden: benden,
    alinma: DateTime.now(),
  );
}

void main() {
  test('aynı olay_id\'li SOS tekrarları tek satırda, en güncel konum ve pille birleşir', () {
    final liste = SosDurumu.listeOlustur([
      sos(olayId: 'A', dakika: 0, enlem: 41.000, boylam: 29.000, pil: 60, ttl: 7),
      sos(olayId: 'A', dakika: 1, enlem: 41.001, boylam: 29.001, pil: 58, ttl: 8),
      sos(olayId: 'A', dakika: 2, enlem: 41.002, boylam: 29.002, pil: 57, ttl: 9),
    ]);

    expect(liste.length, 1);
    final s = liste['A']!;
    expect(s.konum!.enlem, 41.002);
    expect(s.pil, 57);
    expect(s.adim, 2); // en yeni mesajın adımı (ttl 9)
    expect(s.tekrarSayisi, 3);
    expect(s.guvende, isFalse);
  });

  test('sıra karışsa da (eski tekrar sonradan gelse de) en güncel bilgi kalır', () {
    final liste = SosDurumu.listeOlustur([
      sos(olayId: 'A', dakika: 2, enlem: 41.002, boylam: 29.002, pil: 57),
      sos(olayId: 'A', dakika: 0, enlem: 41.000, boylam: 29.000, pil: 60), // geç geldi
    ]);
    expect(liste['A']!.konum!.enlem, 41.002);
    expect(liste['A']!.pil, 57);
  });

  test('yeni tekrarda konum yoksa önceki konum korunur', () {
    final liste = SosDurumu.listeOlustur([
      sos(olayId: 'A', dakika: 0, enlem: 41.0, boylam: 29.0, pil: 60),
      sos(olayId: 'A', dakika: 1, pil: 59), // GPS alınamadı
    ]);
    expect(liste['A']!.konum, isNotNull);
    expect(liste['A']!.pil, 59);
  });

  test('GUVENDEYIM aynı olayı güvende işaretler; sonra gelen eski SOS geri açmaz', () {
    final liste = SosDurumu.listeOlustur([
      sos(olayId: 'A', dakika: 0),
      sos(olayId: 'A', dakika: 2, tip: MesajTipi.GUVENDEYIM),
      sos(olayId: 'A', dakika: 1), // ağda gecikmiş eski tekrar
    ]);
    expect(liste['A']!.guvende, isTrue);
  });

  test('farklı olaylar ayrı satır; güvende olanlar en altta, aktifler yeniden eskiye', () {
    final liste = SosDurumu.sirala(SosDurumu.listeOlustur([
      sos(olayId: 'eski', ad: 'Ayşe', dakika: 0),
      sos(olayId: 'kapandi', ad: 'Zeynep', dakika: 5),
      sos(olayId: 'kapandi', ad: 'Zeynep', dakika: 6, tip: MesajTipi.GUVENDEYIM),
      sos(olayId: 'yeni', ad: 'Mehmet', dakika: 3),
    ]).values);

    expect(liste.map((s) => s.gonderenAd), ['Mehmet', 'Ayşe', 'Zeynep']);
    expect(liste.last.guvende, isTrue);
  });

  test('kendi SOS\'larım ve normal mesajlar listeye girmez', () {
    final normal = MesajKaydi(
      mesaj: Mesaj.yeni(tip: MesajTipi.MESAJ, gonderenId: 'x', gonderenAd: 'X', icerik: 'selam'),
      benden: false,
      alinma: DateTime.now(),
    );
    final liste = SosDurumu.listeOlustur([sos(olayId: 'benim', benden: true), normal]);
    expect(liste, isEmpty);
  });

  test('olayId olmayan eski sürüm SOS\'u kendi id\'siyle ayrı olay sayılır', () {
    final k = MesajKaydi(
      mesaj: Mesaj.yeni(tip: MesajTipi.SOS, gonderenId: 'x', gonderenAd: 'X', icerik: 'SOS'),
      benden: false,
      alinma: DateTime.now(),
    );
    final liste = SosDurumu.listeOlustur([k]);
    expect(liste.keys.single, k.mesaj.id);
  });

  group('Konum', () {
    test('mesafe: 1 derece enlem ≈ 111 km', () {
      final d = const Konum(40, 29).mesafe(const Konum(41, 29));
      expect(d, closeTo(111195, 200));
    });

    test('kaydir ile 500 m ötedeki nokta 500 m uzakta ölçülür', () {
      const merkez = Konum(41.0082, 28.9784);
      for (final yon in [0.0, 90.0, 220.0]) {
        expect(merkez.mesafe(merkez.kaydir(500, yon)), closeTo(500, 2));
      }
    });
  });
}
