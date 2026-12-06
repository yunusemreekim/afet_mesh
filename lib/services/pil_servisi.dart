import 'package:battery_plus/battery_plus.dart';

/// battery_plus ile pil yüzdesi. Okunamazsa null döner (SOS yine gider).
class PilServisi {
  static final Battery _pil = Battery();

  static Future<int?> pilAl() async {
    try {
      return await _pil.batteryLevel;
    } catch (_) {
      return null;
    }
  }
}
