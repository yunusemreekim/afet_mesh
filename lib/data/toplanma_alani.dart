import 'konum.dart';

/// Afet sonrası toplanma alanı. Sunucudan indirilip SQLite'a yazılır;
/// internet yokken de son indirilen liste kullanılır.
class ToplanmaAlani {
  final int id;
  final String ad;
  final double enlem;
  final double boylam;
  final String? aciklama;

  const ToplanmaAlani({
    required this.id,
    required this.ad,
    required this.enlem,
    required this.boylam,
    this.aciklama,
  });

  Konum get konum => Konum(enlem, boylam);

  /// Sunucunun JSON'u: {"id":1,"ad":"…","enlem":41.0,"boylam":28.9,"aciklama":"…"}
  /// Sayılar JSON'da tam sayı gibi gelebilir (41 → int), o yüzden num.
  factory ToplanmaAlani.fromJson(Map<String, dynamic> j) => ToplanmaAlani(
        id: j['id'] as int,
        ad: j['ad'] as String,
        enlem: (j['enlem'] as num).toDouble(),
        boylam: (j['boylam'] as num).toDouble(),
        aciklama: j['aciklama'] as String?,
      );

  /// SQLite satırı (sütun adları JSON'la aynı)
  Map<String, Object?> toMap() => {
        'id': id,
        'ad': ad,
        'enlem': enlem,
        'boylam': boylam,
        'aciklama': aciklama,
      };

  factory ToplanmaAlani.fromMap(Map<String, Object?> m) => ToplanmaAlani(
        id: m['id'] as int,
        ad: m['ad'] as String,
        enlem: (m['enlem'] as num).toDouble(),
        boylam: (m['boylam'] as num).toDouble(),
        aciklama: m['aciklama'] as String?,
      );

  /// [ben]'e en yakın [adet] alan (yakından uzağa)
  static List<ToplanmaAlani> enYakinlar(List<ToplanmaAlani> alanlar, Konum ben, {int adet = 3}) {
    final sirali = [...alanlar]..sort((a, b) => ben.mesafe(a.konum).compareTo(ben.mesafe(b.konum)));
    return sirali.take(adet).toList();
  }
}
