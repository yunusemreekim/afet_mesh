import 'dart:typed_data';

/// Bağlantı katmanının arayüzü.
///
/// Üst katman (MeshService) cihazların NASIL bulunup bağlandığını bilmez;
/// sadece "bağlandı / koptu / veri geldi" olaylarını dinler ve byte gönderir.
/// Böylece gerçek Nearby Connections ile emülatördeki sahte bağlantı
/// birbirinin yerine takılabilir.
abstract class MeshTransport {
  /// Ekranda gösterilecek kısa ad (ör. "Nearby", "Sahte")
  String get ad;

  /// Gerçek radyo (Bluetooth/Wi-Fi) kullanıyorsa true; izin kontrolü buna göre yapılır.
  bool get izinGerektirir;

  // --- Olaylar: MeshService bu geri çağrıları atar ---

  /// Bir cihazla bağlantı kuruldu (endpointId, takma ad)
  void Function(String id, String ad)? onBaglandi;

  /// Bağlı bir cihazla bağlantı koptu
  void Function(String id)? onKoptu;

  /// Bağlı bir cihazdan byte verisi geldi
  void Function(String id, Uint8List veri)? onVeriGeldi;

  /// Log satırı (bulundu, istek, hata vb.)
  void Function(String metin)? onLog;

  // --- Komutlar ---

  /// Görünür olmayı ve aramayı başlatır. Başarılıysa true.
  Future<bool> baslat(String takmaAd);

  /// Her şeyi durdurur ve tüm bağlantıları keser.
  Future<void> durdur();

  /// Bağlı tek bir cihaza byte gönderir. Hata olursa exception fırlatır.
  Future<void> gonder(String id, Uint8List veri);
}
