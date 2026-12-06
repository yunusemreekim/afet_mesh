import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

/// Mesajın türü. JSON'da büyük harfli metin olarak taşınır.
// JSON'daki adlarla birebir aynı olsun diye büyük harf kullanıyoruz.
// ignore: constant_identifier_names
enum MesajTipi { SOS, MESAJ, GUVENDEYIM }

/// Ağda telefondan telefona taşınan mesaj (CLAUDE.md'deki JSON formatı).
///
/// Örnek JSON:
/// {"id":"3f2a…","tip":"MESAJ","gonderenId":"…","gonderenAd":"Cihaz-4F2A",
///  "icerik":"Merhaba","enlem":null,"boylam":null,"pil":null,
///  "zaman":"2026-12-06T12:00:00.000Z","ttl":10,"olayId":null}
///
/// [olayId]: Aynı olaya ait mesajları birbirine bağlar (ör. 60 sn'de bir
/// tekrarlanan SOS'lar ve onu kapatan GUVENDEYIM). Normal mesajda boştur.
class Mesaj {
  /// Yeni bir mesajın başlangıç TTL'i (en fazla kaç kez iletilebileceği)
  static const int baslangicTtl = 10;

  final String id; // UUID: mesajı ağ genelinde tekil yapan kimlik
  final MesajTipi tip;
  final String gonderenId; // mesajı İLK yazan cihazın kalıcı kimliği
  final String gonderenAd; // mesajı ilk yazan cihazın takma adı
  final String icerik;
  final double? enlem; // konum (normal mesajda boş, SOS'ta dolu olabilir)
  final double? boylam;
  final int? pil; // pil yüzdesi
  final DateTime zaman; // mesajın yazıldığı an (UTC)
  final int ttl; // kalan iletim hakkı; her adımda 1 azalır
  final String? olayId; // aynı SOS olayının tüm mesajlarında aynı (bkz. yukarı)

  const Mesaj({
    required this.id,
    required this.tip,
    required this.gonderenId,
    required this.gonderenAd,
    required this.icerik,
    this.enlem,
    this.boylam,
    this.pil,
    required this.zaman,
    required this.ttl,
    this.olayId,
  });

  /// Bu cihazda yazılan yeni bir mesaj: yeni UUID, şu anki zaman, tam TTL.
  factory Mesaj.yeni({
    required MesajTipi tip,
    required String gonderenId,
    required String gonderenAd,
    required String icerik,
    double? enlem,
    double? boylam,
    int? pil,
    String? olayId,
  }) {
    return Mesaj(
      id: const Uuid().v4(),
      tip: tip,
      gonderenId: gonderenId,
      gonderenAd: gonderenAd,
      icerik: icerik,
      enlem: enlem,
      boylam: boylam,
      pil: pil,
      zaman: DateTime.now().toUtc(),
      ttl: baslangicTtl,
      olayId: olayId,
    );
  }

  /// Mesaj bize kaç adımda (kaç telefon üzerinden) geldi?
  ///
  /// Yazan cihaz ttl=10 ile gönderir; ilk komşu 10 görür (1. adım), o 9 ile
  /// iletir, sonraki 9 görür (2. adım)... Yani: adım = başlangıç - kalan + 1.
  int get adimSayisi => baslangicTtl - ttl + 1;

  /// Log'da okunabilirlik için UUID'nin ilk 8 karakteri
  String get kisaId => id.length > 8 ? id.substring(0, 8) : id;

  /// Bazı alanları değiştirilmiş bir kopya (ör. iletirken ttl - 1)
  Mesaj copyWith({
    String? id,
    MesajTipi? tip,
    String? gonderenId,
    String? gonderenAd,
    String? icerik,
    double? enlem,
    double? boylam,
    int? pil,
    DateTime? zaman,
    int? ttl,
    String? olayId,
  }) {
    return Mesaj(
      id: id ?? this.id,
      tip: tip ?? this.tip,
      gonderenId: gonderenId ?? this.gonderenId,
      gonderenAd: gonderenAd ?? this.gonderenAd,
      icerik: icerik ?? this.icerik,
      enlem: enlem ?? this.enlem,
      boylam: boylam ?? this.boylam,
      pil: pil ?? this.pil,
      zaman: zaman ?? this.zaman,
      ttl: ttl ?? this.ttl,
      olayId: olayId ?? this.olayId,
    );
  }

  // ---------------------------------------------------------------------------
  // JSON
  // ---------------------------------------------------------------------------

  Map<String, dynamic> toJson() => {
        'id': id,
        'tip': tip.name,
        'gonderenId': gonderenId,
        'gonderenAd': gonderenAd,
        'icerik': icerik,
        'enlem': enlem,
        'boylam': boylam,
        'pil': pil,
        'zaman': zaman.toUtc().toIso8601String(),
        'ttl': ttl,
        'olayId': olayId,
      };

  /// JSON'dan mesaj oluşturur. Eksik/yanlış alan varsa [FormatException] atar;
  /// böylece bozuk veya tanınmayan bir paket uygulamayı çökertmez, üst katman
  /// yakalayıp log'a yazar.
  factory Mesaj.fromJson(Map<String, dynamic> json) {
    String metin(String alan) {
      final v = json[alan];
      if (v is! String) throw FormatException('"$alan" alanı eksik veya metin değil');
      return v;
    }

    double? ondalik(String alan) {
      final v = json[alan];
      if (v == null) return null;
      if (v is! num) throw FormatException('"$alan" sayı değil');
      return v.toDouble();
    }

    final id = metin('id');
    if (id.isEmpty) throw const FormatException('"id" boş');

    final tipAdi = metin('tip');
    final tip = MesajTipi.values.where((t) => t.name == tipAdi).firstOrNull;
    if (tip == null) throw FormatException('Tanınmayan mesaj tipi: $tipAdi');

    final zaman = DateTime.tryParse(metin('zaman'));
    if (zaman == null) throw const FormatException('"zaman" ISO8601 değil');

    final ttl = json['ttl'];
    if (ttl is! int || ttl < 0) throw const FormatException('"ttl" geçersiz');

    // olayId isteğe bağlı: Aşama 2'deki (olayId'siz) paketler de çözülebilsin
    final olayId = json['olayId'];
    if (olayId != null && olayId is! String) throw const FormatException('"olayId" metin değil');

    final pil = json['pil'];
    if (pil != null && pil is! int) throw const FormatException('"pil" tam sayı değil');

    return Mesaj(
      id: id,
      tip: tip,
      gonderenId: metin('gonderenId'),
      gonderenAd: metin('gonderenAd'),
      icerik: metin('icerik'),
      enlem: ondalik('enlem'),
      boylam: ondalik('boylam'),
      pil: pil as int?,
      zaman: zaman.toUtc(),
      // Kötü niyetli/hatalı bir cihaz çok büyük TTL ile ağı boğmasın diye
      // TTL'i başlangıç değeriyle sınırlıyoruz.
      ttl: ttl > baslangicTtl ? baslangicTtl : ttl,
      olayId: olayId as String?,
    );
  }

  /// Ağda gönderilecek hali: JSON metninin UTF-8 byte'ları
  Uint8List toBytes() => Uint8List.fromList(utf8.encode(jsonEncode(toJson())));

  /// Ağdan gelen byte'ları mesaja çevirir. Geçersizse [FormatException] atar.
  static Mesaj fromBytes(Uint8List bytes) {
    final Object? cozulmus;
    try {
      cozulmus = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const FormatException('UTF-8 / JSON değil');
    }
    if (cozulmus is! Map<String, dynamic>) {
      throw const FormatException('JSON nesnesi değil');
    }
    return Mesaj.fromJson(cozulmus);
  }
}
