import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:nearby_connections/nearby_connections.dart';

import 'mesh_transport.dart';

/// Gerçek bağlantı: Google Nearby Connections (Bluetooth + Wi-Fi).
/// Sadece gerçek Android telefonda çalışır.
class NearbyTransport extends MeshTransport {
  /// Test modu: bu takma adla bağlantı kurulabilir mi? (null ise herkes)
  /// Aynı odada A–B–C zinciri kurmak için kullanılır.
  final bool Function(String ad)? izinliMi;

  /// Keşifte görülen her takma ad bildirilir (ayarlardaki listeyi doldurmak için)
  final void Function(String ad)? onCihazGoruldu;

  NearbyTransport({this.izinliMi, this.onCihazGoruldu});

  // Tüm cihazlarda AYNI olmalı; farklı serviceId'ler birbirini görmez.
  static const String serviceId = 'com.afetmesh.mesh';

  // P2P_CLUSTER: her cihaz hem yayın yapar hem arar, çoklu bağlantıya izin verir.
  static const Strategy strateji = Strategy.P2P_CLUSTER;

  // Bir cihaza en fazla kaç kez bağlantı denemesi yapılacağı
  static const int _maksDeneme = 4;

  final Nearby _nearby = Nearby();
  final Random _rastgele = Random();

  String _takmaAd = '';
  bool _calisiyor = false;

  /// Bağlı cihazlar: endpointId -> takma ad
  final Map<String, String> _baglilar = {};

  /// Bulunan ama henüz bağlanmamış cihazlar: endpointId -> takma ad
  final Map<String, String> _bulunanlar = {};

  /// Bağlantı süreci devam eden cihazlar: endpointId -> takma ad
  final Map<String, String> _bekleyenler = {};

  /// Her cihaz için deneme sayısı ve bekleyen yeniden deneme zamanlayıcısı
  final Map<String, int> _denemeSayisi = {};
  final Map<String, Timer> _zamanlayicilar = {};

  @override
  String get ad => 'Nearby';

  @override
  bool get izinGerektirir => true;

  // ---------------------------------------------------------------------------
  // Başlat / Durdur
  // ---------------------------------------------------------------------------

  /// Hem advertising (görünür ol) hem discovery (başkalarını ara) başlatır.
  @override
  Future<bool> baslat(String takmaAd) async {
    if (_calisiyor) return true;
    _takmaAd = takmaAd;

    // Önceki oturumdan (ör. hot restart) kalan yayın/arama varsa temizle,
    // yoksa "zaten yayın yapılıyor" hatası alınabilir.
    await _sessizce(_nearby.stopAdvertising);
    await _sessizce(_nearby.stopDiscovery);
    await _sessizce(_nearby.stopAllEndpoints);

    try {
      // 1) Advertising: diğer cihazlar bizi bulabilsin
      final yayin = await _nearby.startAdvertising(
        _takmaAd,
        strateji,
        serviceId: serviceId,
        onConnectionInitiated: _baglantiBasladi,
        onConnectionResult: _baglantiSonucu,
        onDisconnected: _baglantiKoptu,
      );
      _log('Advertising başladı: $yayin');

      // 2) Discovery: diğer cihazları ara
      final arama = await _nearby.startDiscovery(
        _takmaAd,
        strateji,
        serviceId: serviceId,
        onEndpointFound: _cihazBulundu,
        onEndpointLost: _cihazKayboldu,
      );
      _log('Discovery başladı: $arama');

      _calisiyor = true;
      return true;
    } catch (e) {
      _log('HATA başlatılamadı: ${_hataMetni(e)}');
      await durdur();
      return false;
    }
  }

  /// Yayını, aramayı ve tüm bağlantıları durdurur.
  @override
  Future<void> durdur() async {
    _calisiyor = false;
    for (final t in _zamanlayicilar.values) {
      t.cancel();
    }
    _zamanlayicilar.clear();

    await _sessizce(_nearby.stopAdvertising);
    await _sessizce(_nearby.stopDiscovery);
    await _sessizce(_nearby.stopAllEndpoints);

    _baglilar.clear();
    _bulunanlar.clear();
    _bekleyenler.clear();
    _denemeSayisi.clear();
  }

  // ---------------------------------------------------------------------------
  // Keşif (discovery) olayları
  // ---------------------------------------------------------------------------

  /// Yakında aynı serviceId ile yayın yapan bir cihaz bulundu.
  void _cihazBulundu(String id, String ad, String bulunanServiceId) {
    _log('Bulundu: $ad ($id)');
    onCihazGoruldu?.call(ad);
    if (_baglilar.containsKey(id) || _bekleyenler.containsKey(id)) return;

    // Test modu: izinli listede olmayan cihaza hiç istek gönderme
    if (!(izinliMi?.call(ad) ?? true)) {
      _log('İZİNLİ DEĞİL, bağlanılmadı: $ad');
      return;
    }

    _bulunanlar[id] = ad;
    _denemeSayisi[id] = 0;

    // AYNI ANDA İSTEK SORUNU: İki cihaz birbirini aynı anda bulup ikisi de
    // istek gönderirse Nearby bağlantıları çakışıp hata verebilir.
    // Çözüm: takma adı alfabetik olarak küçük olan cihaz isteği gönderir,
    // büyük olan bekler. Karşı taraf bizi hiç bulamazsa diye büyük olan da
    // birkaç saniye sonra kendisi dener (yedek plan).
    if (_takmaAd.compareTo(ad) <= 0) {
      _istekGonder(id);
    } else {
      _log('$ad isteği gönderecek, bekleniyor (gelmezse 6 sn sonra ben denerim)');
      _yenidenDenemeZamanla(id, const Duration(seconds: 6));
    }
  }

  /// Bulunan cihaz artık görünmüyor.
  void _cihazKayboldu(String? id) {
    if (id == null) return;
    final ad = _bulunanlar.remove(id) ?? id;
    _zamanlayicilar.remove(id)?.cancel();
    _log('Kayboldu: $ad');
  }

  // ---------------------------------------------------------------------------
  // Bağlantı kurma
  // ---------------------------------------------------------------------------

  /// Bulunan cihaza bağlantı isteği gönderir.
  Future<void> _istekGonder(String id) async {
    if (!_calisiyor) return;
    if (_baglilar.containsKey(id) || _bekleyenler.containsKey(id)) return;

    final ad = _bulunanlar[id] ?? id;
    _denemeSayisi[id] = (_denemeSayisi[id] ?? 0) + 1;
    _bekleyenler[id] = ad;
    _log('Bağlantı isteği gönderiliyor: $ad (deneme ${_denemeSayisi[id]})');

    try {
      await _nearby.requestConnection(
        _takmaAd,
        id,
        onConnectionInitiated: _baglantiBasladi,
        onConnectionResult: _baglantiSonucu,
        onDisconnected: _baglantiKoptu,
      );
    } catch (e) {
      // Çakışma vb. durumda istek reddedilebilir; rastgele bir süre sonra tekrar dene.
      // (Karşı tarafın isteği bu arada gelirse zaten bağlanmış oluruz.)
      _bekleyenler.remove(id);
      _log('HATA bağlantı isteği ($ad): ${_hataMetni(e)}');
      _yenidenDenemeZamanla(id, Duration(milliseconds: 1500 + _rastgele.nextInt(2500)));
    }
  }

  /// [sure] sonra hâlâ bağlı değilsek bağlantıyı tekrar dener.
  void _yenidenDenemeZamanla(String id, Duration sure) {
    _zamanlayicilar.remove(id)?.cancel();
    if ((_denemeSayisi[id] ?? 0) >= _maksDeneme) {
      _log('${_bulunanlar[id] ?? id} için deneme hakkı bitti (Durdur/Başlat ile tekrar deneyin)');
      return;
    }
    _zamanlayicilar[id] = Timer(sure, () {
      _zamanlayicilar.remove(id);
      if (_calisiyor && _bulunanlar.containsKey(id)) {
        _istekGonder(id);
      }
    });
  }

  /// Bağlantı başlatıldı (gelen ya da giden). Her iki cihazda da çağrılır.
  /// Aşama 1'de doğrulama yok: tüm istekleri otomatik kabul ediyoruz.
  Future<void> _baglantiBasladi(String id, ConnectionInfo bilgi) async {
    final yon = bilgi.isIncomingConnection ? 'gelen' : 'giden';
    _log('Bağlantı isteği ($yon): ${bilgi.endpointName}');

    // Test modu: izinli olmayan cihazdan gelen isteği reddet
    if (!(izinliMi?.call(bilgi.endpointName) ?? true)) {
      _log('İZİNLİ DEĞİL, istek reddedildi: ${bilgi.endpointName}');
      try {
        await _nearby.rejectConnection(id);
      } catch (e) {
        _log('HATA reddedilemedi: ${_hataMetni(e)}');
      }
      return;
    }
    _bekleyenler[id] = bilgi.endpointName;
    _zamanlayicilar.remove(id)?.cancel(); // karşı taraf bağlanıyor, yedek denemeye gerek yok

    try {
      await _nearby.acceptConnection(id, onPayLoadRecieved: _payloadGeldi);
    } catch (e) {
      _log('HATA kabul edilemedi (${bilgi.endpointName}): ${_hataMetni(e)}');
    }
  }

  /// Bağlantının sonucu geldi: CONNECTED, REJECTED veya ERROR.
  void _baglantiSonucu(String id, Status durum) {
    final ad = _bekleyenler.remove(id) ?? _bulunanlar[id] ?? id;

    if (durum == Status.CONNECTED) {
      _baglilar[id] = ad;
      _bulunanlar.remove(id);
      _zamanlayicilar.remove(id)?.cancel();
      _denemeSayisi.remove(id);
      _log('BAĞLANDI: $ad');
      onBaglandi?.call(id, ad); // üst katmana bildir
    } else {
      _log('Bağlantı başarısız ($ad): ${durum.name}');
      // Cihaz hâlâ görünüyorsa biraz sonra tekrar dene
      if (_bulunanlar.containsKey(id)) {
        _yenidenDenemeZamanla(id, Duration(milliseconds: 2000 + _rastgele.nextInt(3000)));
      }
    }
  }

  /// Bağlı bir cihazla bağlantı koptu.
  void _baglantiKoptu(String id) {
    final ad = _baglilar.remove(id) ?? _bekleyenler.remove(id) ?? id;
    _log('KOPTU: $ad');
    onKoptu?.call(id); // üst katmana bildir

    // Cihaz yakında olabilir; tekrar bağlanmayı dene. Gerçekten gittiyse
    // deneme hakkı bitince vazgeçeriz.
    if (_calisiyor) {
      _bulunanlar[id] = ad;
      _denemeSayisi[id] = 0;
      _yenidenDenemeZamanla(id, Duration(milliseconds: 2000 + _rastgele.nextInt(3000)));
    }
  }

  // ---------------------------------------------------------------------------
  // Veri
  // ---------------------------------------------------------------------------

  /// Gelen payload'ı üst katmana ham byte olarak iletir.
  void _payloadGeldi(String id, Payload payload) {
    if (payload.type != PayloadType.BYTES || payload.bytes == null) return;
    onVeriGeldi?.call(id, payload.bytes!);
  }

  @override
  Future<void> gonder(String id, Uint8List veri) {
    return _nearby.sendBytesPayload(id, veri);
  }

  // ---------------------------------------------------------------------------
  // Yardımcılar
  // ---------------------------------------------------------------------------

  void _log(String metin) => onLog?.call(metin);

  /// PlatformException'larda Nearby'nin hata kodunu da göster (ör. 8002).
  String _hataMetni(Object e) {
    if (e is PlatformException) return '${e.code} ${e.message ?? ''}'.trim();
    return e.toString();
  }

  /// Hata verirse önemsenmeyen çağrılar için (durdurma işlemleri)
  Future<void> _sessizce(Future<void> Function() islem) async {
    try {
      await islem();
    } catch (_) {
      // zaten durmuş olabilir, sorun değil
    }
  }
}
