import 'dart:math';

/// Enlem/boylam çifti (derece). Eklenti bağımlılığı yok; testlerde de kullanılır.
class Konum {
  final double enlem;
  final double boylam;

  const Konum(this.enlem, this.boylam);

  static const double _dunyaYaricapi = 6371000; // metre

  /// İki konum arasındaki kuş uçuşu mesafe (metre), haversine formülü.
  double mesafe(Konum diger) {
    double rad(double derece) => derece * pi / 180;
    final dEnlem = rad(diger.enlem - enlem);
    final dBoylam = rad(diger.boylam - boylam);
    final a = sin(dEnlem / 2) * sin(dEnlem / 2) +
        cos(rad(enlem)) * cos(rad(diger.enlem)) * sin(dBoylam / 2) * sin(dBoylam / 2);
    return _dunyaYaricapi * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  /// Bu konumdan [metre] uzaklıkta, [yonDerece] yönündeki nokta
  /// (0 = kuzey, 90 = doğu). Kısa mesafeler için yeterince doğru.
  Konum kaydir(double metre, double yonDerece) {
    final yon = yonDerece * pi / 180;
    final dEnlem = metre * cos(yon) / 111320;
    final dBoylam = metre * sin(yon) / (111320 * cos(enlem * pi / 180));
    return Konum(enlem + dEnlem, boylam + dBoylam);
  }

  @override
  String toString() => '${enlem.toStringAsFixed(5)}, ${boylam.toStringAsFixed(5)}';
}
