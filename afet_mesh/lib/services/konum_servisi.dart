import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../data/konum.dart';

/// Konum isteğinin sonucu: konum ya da neden alınamadığı
class KonumSonucu {
  final Konum? konum;
  final String? hata; // konum null ise kısa açıklama (log için)
  const KonumSonucu(this.konum, [this.hata]);
}

/// geolocator ile cihaz konumu. Hiçbir durumda exception fırlatmaz:
/// SOS konum alınamasa bile gitmeli, bu yüzden hata = "konum yok" demektir.
class KonumServisi {
  static const Duration zamanAsimi = Duration(seconds: 10);

  /// Güncel konumu ister. [izinIste] false ise izin penceresi açmaz
  /// (ör. arka planda periyodik güncellemede).
  static Future<KonumSonucu> konumAl({bool izinIste = true}) async {
    try {
      // 1) GPS / konum servisi açık mı?
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const KonumSonucu(null, 'konum servisi (GPS) kapalı');
      }

      // 2) İzin var mı? Yoksa (istenirse) iste.
      var izin = await Geolocator.checkPermission();
      if (izin == LocationPermission.denied && izinIste) {
        izin = await Geolocator.requestPermission();
      }
      if (izin == LocationPermission.denied || izin == LocationPermission.deniedForever) {
        return const KonumSonucu(null, 'konum izni yok');
      }

      // 3) Konumu al; en fazla 10 sn bekle.
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: zamanAsimi,
        ),
      ).timeout(zamanAsimi + const Duration(seconds: 1));
      return KonumSonucu(Konum(p.latitude, p.longitude));
    } on TimeoutException {
      // Zaman aşımı: son bilinen konum varsa onu kullan (bina içinde sık olur)
      return _sonBilinen('zaman aşımı (10 sn)');
    } catch (e) {
      return _sonBilinen('hata: $e');
    }
  }

  static Future<KonumSonucu> _sonBilinen(String neden) async {
    try {
      final p = await Geolocator.getLastKnownPosition();
      if (p != null) return KonumSonucu(Konum(p.latitude, p.longitude), '$neden, son bilinen konum kullanıldı');
    } catch (_) {
      // son bilinen konum da yok
    }
    return KonumSonucu(null, neden);
  }
}
