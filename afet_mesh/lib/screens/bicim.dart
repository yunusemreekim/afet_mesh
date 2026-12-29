import 'dart:math';

import '../data/konum.dart';

/// Ekranda gösterilen kısa metinler için yardımcılar.
class Bicim {
  /// 540 → "540 m", 1234 → "1,2 km"
  static String mesafe(double metre) {
    if (metre < 1000) return '${metre.round()} m';
    return '${(metre / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  /// [nereden] noktasından [nereye] bakış yönü, kuzeyden saat yönünde derece (0-360).
  static double yonDerece(Konum nereden, Konum nereye) {
    double rad(double d) => d * pi / 180;
    final e1 = rad(nereden.enlem), e2 = rad(nereye.enlem);
    final dB = rad(nereye.boylam - nereden.boylam);
    final y = sin(dB) * cos(e2);
    final x = cos(e1) * sin(e2) - sin(e1) * cos(e2) * cos(dB);
    return (atan2(y, x) * 180 / pi + 360) % 360;
  }

  static const List<String> _yonler = ['K', 'KD', 'D', 'GD', 'G', 'GB', 'B', 'KB'];

  /// 0° → "K", 135° → "GD", 300° → "KB" (8 ana yön)
  static String yonAdi(double derece) => _yonler[((derece + 22.5) % 360 ~/ 45)];

  /// "az önce", "12 sn önce", "2 dk önce", "3 sa önce", "2 gün önce"
  static String gecenSure(DateTime zaman, {DateTime? simdi}) {
    final fark = (simdi ?? DateTime.now()).difference(zaman);
    if (fark.inSeconds < 5) return 'az önce';
    if (fark.inSeconds < 60) return '${fark.inSeconds} sn önce';
    if (fark.inMinutes < 60) return '${fark.inMinutes} dk önce';
    if (fark.inHours < 24) return '${fark.inHours} sa önce';
    return '${fark.inDays} gün önce';
  }
}
