import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// İzin kontrolünün sonucu: hangi izinler eksik, GPS ve Bluetooth açık mı.
class IzinSonucu {
  final int sdkInt;
  final List<String> reddedilenler;
  final bool konumServisiAcik;
  final bool bluetoothAcik;

  IzinSonucu({
    required this.sdkInt,
    required this.reddedilenler,
    required this.konumServisiAcik,
    required this.bluetoothAcik,
  });

  /// Tüm izinler verildiyse true (GPS/Bluetooth ayrıca kontrol edilir).
  bool get izinlerTamam => reddedilenler.isEmpty;
}

/// Telefonun Android sürümüne göre gerekli izinleri isteyen yardımcı sınıf.
class IzinServisi {
  // MainActivity.kt içindeki kanalla aynı isim olmalı.
  static const _kanal = MethodChannel('afet_mesh/cihaz');

  /// Android API seviyesini döndürür (31 = Android 12, 33 = Android 13).
  static Future<int> sdkInt() async {
    return await _kanal.invokeMethod<int>('sdkInt') ?? 0;
  }

  /// Bu Android sürümünde gereken izinler ve ekranda gösterilecek adları.
  static Map<Permission, String> _gerekliIzinler(int sdk) {
    // Konum her sürümde isteniyor (Android 11 ve altında keşif için zorunlu,
    // ileride SOS için de lazım olacak).
    final izinler = <Permission, String>{Permission.location: 'Konum'};

    // Android 12+ : yeni Bluetooth izinleri
    if (sdk >= 31) {
      izinler[Permission.bluetoothScan] = 'Bluetooth tarama';
      izinler[Permission.bluetoothAdvertise] = 'Bluetooth yayın';
      izinler[Permission.bluetoothConnect] = 'Bluetooth bağlantı';
    }

    // Android 13+ : yakındaki Wi-Fi cihazları
    if (sdk >= 33) {
      izinler[Permission.nearbyWifiDevices] = 'Yakındaki Wi-Fi cihazları';
    }
    return izinler;
  }

  /// İzinleri kontrol eder. [iste] true ise eksik izinleri kullanıcıdan ister,
  /// false ise sadece mevcut durumu okur (ör. ayarlardan dönünce).
  static Future<IzinSonucu> kontrolEt({bool iste = true}) async {
    final sdk = await sdkInt();
    final izinler = _gerekliIzinler(sdk);

    // İzinleri iste veya sadece durumlarını oku
    final Map<Permission, PermissionStatus> durumlar;
    if (iste) {
      durumlar = await izinler.keys.toList().request();
    } else {
      durumlar = {for (final p in izinler.keys) p: await p.status};
    }

    // Verilmeyen izinlerin adlarını topla.
    // Not: request() sonucunda istemediğimiz izinler de olabiliyor (Android
    // bazı izinleri grup halinde döndürüyor), bu yüzden KENDİ listemizi geziyoruz.
    final reddedilenler = <String>[];
    izinler.forEach((izin, ad) {
      final durum = durumlar[izin] ?? PermissionStatus.denied;
      if (!durum.isGranted) {
        reddedilenler.add(
          durum.isPermanentlyDenied ? '$ad (kalıcı reddedildi, ayarlardan açın)' : ad,
        );
      }
    });

    // Konum servisi (GPS) ve Bluetooth açık mı?
    final konumAcik = await Permission.location.serviceStatus.isEnabled;
    final bluetoothAcik = await Permission.bluetooth.serviceStatus.isEnabled;

    return IzinSonucu(
      sdkInt: sdk,
      reddedilenler: reddedilenler,
      konumServisiAcik: konumAcik,
      bluetoothAcik: bluetoothAcik,
    );
  }
}
