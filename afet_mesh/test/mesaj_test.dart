import 'dart:convert';
import 'dart:typed_data';

import 'package:afet_mesh/data/mesaj.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ornek = Mesaj.yeni(
    tip: MesajTipi.SOS,
    gonderenId: 'cihaz-1',
    gonderenAd: 'Cihaz-4F2A',
    icerik: 'Enkaz altındayım, ışığı görüyorum: ĞÜŞİÖÇ ığüşöç',
    enlem: 41.0082,
    boylam: 28.9784,
    pil: 37,
  );

  test('JSON -> byte -> JSON gidiş-dönüşte hiçbir alan bozulmaz', () {
    final geri = Mesaj.fromBytes(ornek.toBytes());
    expect(geri.toJson(), ornek.toJson());
    expect(geri.icerik, ornek.icerik); // Türkçe karakterler
  });

  test('zaman ISO8601 UTC olarak yazılır, ttl 10 ile başlar', () {
    final json = ornek.toJson();
    expect(json['zaman'], endsWith('Z'));
    expect(json['tip'], 'SOS');
    expect(json['ttl'], 10);
  });

  test('adım sayısı: başlangıç - kalan + 1', () {
    expect(ornek.adimSayisi, 1); // ilk komşu
    expect(ornek.copyWith(ttl: 7).adimSayisi, 4);
  });

  test('copyWith sadece verilen alanı değiştirir', () {
    final k = ornek.copyWith(ttl: 3);
    expect(k.ttl, 3);
    expect(k.id, ornek.id);
    expect(k.icerik, ornek.icerik);
  });

  group('Bozuk paketler FormatException verir (çökme yok)', () {
    Uint8List b(String s) => Uint8List.fromList(utf8.encode(s));

    test('JSON olmayan metin', () {
      expect(() => Mesaj.fromBytes(b('merhaba')), throwsFormatException);
    });
    test('geçersiz UTF-8', () {
      expect(() => Mesaj.fromBytes(Uint8List.fromList([0xff, 0xfe, 0x00])), throwsFormatException);
    });
    test('JSON dizi (nesne değil)', () {
      expect(() => Mesaj.fromBytes(b('[1,2]')), throwsFormatException);
    });
    test('tanınmayan tip', () {
      final j = ornek.toJson()..['tip'] = 'BILINMEYEN';
      expect(() => Mesaj.fromJson(j), throwsFormatException);
    });
    test('eksik alan', () {
      final j = ornek.toJson()..remove('gonderenId');
      expect(() => Mesaj.fromJson(j), throwsFormatException);
    });
    test('negatif ttl', () {
      final j = ornek.toJson()..['ttl'] = -1;
      expect(() => Mesaj.fromJson(j), throwsFormatException);
    });
  });

  test('aşırı büyük ttl başlangıç değerine indirilir', () {
    final j = ornek.toJson()..['ttl'] = 9999;
    expect(Mesaj.fromJson(j).ttl, Mesaj.baslangicTtl);
  });

  test("olayId JSON'da taşınır; olmayan eski paket de çözülür", () {
    final sos = ornek.copyWith(olayId: 'olay-123');
    expect(Mesaj.fromBytes(sos.toBytes()).olayId, 'olay-123');

    final eski = ornek.toJson()..remove('olayId'); // Aşama 2 paketi
    expect(Mesaj.fromJson(eski).olayId, isNull);
  });

  test('olayId metin değilse FormatException', () {
    final j = ornek.toJson()..['olayId'] = 42;
    expect(() => Mesaj.fromJson(j), throwsFormatException);
  });
}
