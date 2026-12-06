import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:uuid/uuid.dart';

/// Ekranda gösterilen tek bir sohbet mesajı.
class Mesaj {
  final String gonderen;
  final String metin;
  final DateTime zaman;
  final bool benden; // true ise bu cihazdan gönderildi

  Mesaj({
    required this.gonderen,
    required this.metin,
    required this.zaman,
    required this.benden,
  });
}

/// Nearby Connections ile cihazları bulan, bağlayan ve mesaj taşıyan servis.
/// Aşama 1: mesh/flooding yok, sadece doğrudan bağlı cihazlara mesaj gider.
class NearbyService extends ChangeNotifier {
  // Tüm cihazlarda AYNI olmalı; farklı serviceId'ler birbirini görmez.
  static const String serviceId = 'com.afetmesh.mesh';

  // P2P_CLUSTER: her cihaz hem yayın yapar hem arar, çoklu bağlantıya izin verir.
  static const Strategy strateji = Strategy.P2P_CLUSTER;

  // Bir cihaza en fazla kaç kez bağlantı denemesi yapılacağı
  static const int _maksDeneme = 4;

  final Nearby _nearby = Nearby();
  final Random _rastgele = Random();

  String takmaAd = '';
  bool calisiyor = false;

  /// Bağlı cihazlar: endpointId -> takma ad
  final Map<String, String> baglilar = {};

  /// Bulunan ama henüz bağlanmamış cihazlar: endpointId -> takma ad
  final Map<String, String> _bulunanlar = {};

  /// Bağlantı süreci devam eden cihazlar: endpointId -> takma ad
  final Map<String, String> _bekleyenler = {};

  /// Her cihaz için deneme sayısı ve bekleyen yeniden deneme zamanlayıcısı
  final Map<String, int> _denemeSayisi = {};
  final Map<String, Timer> _zamanlayicilar = {};

  final List<Mesaj> mesajlar = [];
  final List<String> loglar = [];

  bool _kapatildi = false;

  // ---------------------------------------------------------------------------
  // Durum bilgisi
  // ---------------------------------------------------------------------------

  /// Ekranın üstünde gösterilen durum metni
  String get durumMetni {
    if (!calisiyor) return 'Kapalı';
    if (baglilar.isEmpty) return 'Aranıyor...';
    return '${baglilar.length} cihaz bağlı';
  }

  // ---------------------------------------------------------------------------
  // Takma ad
  // ---------------------------------------------------------------------------

  /// Takma adı dosyadan okur; ilk açılışta "Cihaz-4F2A" gibi yeni bir ad üretip kaydeder.
  Future<void> takmaAdiYukle() async {
    try {
      const kanal = MethodChannel('afet_mesh/cihaz');
      final klasor = await kanal.invokeMethod<String>('dosyaKlasoru');
      final dosya = File('$klasor/takma_ad.txt');

      if (await dosya.exists()) {
        takmaAd = (await dosya.readAsString()).trim();
      }
      if (takmaAd.isEmpty) {
        // UUID'nin ilk 4 karakteri yeterince ayırt edici
        final kod = const Uuid().v4().replaceAll('-', '').substring(0, 4).toUpperCase();
        takmaAd = 'Cihaz-$kod';
        await dosya.writeAsString(takmaAd);
        _log('Yeni takma ad üretildi: $takmaAd');
      }
    } catch (e) {
      // Dosya okunamazsa bile uygulama çalışsın: geçici ad kullan
      takmaAd = 'Cihaz-${_rastgele.nextInt(0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0')}';
      _log('HATA takma ad dosyası: $e (geçici ad: $takmaAd)');
    }
    _bildir();
  }

  // ---------------------------------------------------------------------------
  // Başlat / Durdur
  // ---------------------------------------------------------------------------

  /// Hem advertising (görünür ol) hem discovery (başkalarını ara) başlatır.
  Future<bool> baslat() async {
    if (calisiyor) return true;

    // Önceki oturumdan (ör. hot restart) kalan yayın/arama varsa temizle,
    // yoksa "zaten yayın yapılıyor" hatası alınabilir.
    await _sessizce(_nearby.stopAdvertising);
    await _sessizce(_nearby.stopDiscovery);
    await _sessizce(_nearby.stopAllEndpoints);

    try {
      // 1) Advertising: diğer cihazlar bizi bulabilsin
      final yayin = await _nearby.startAdvertising(
        takmaAd,
        strateji,
        serviceId: serviceId,
        onConnectionInitiated: _baglantiBasladi,
        onConnectionResult: _baglantiSonucu,
        onDisconnected: _baglantiKoptu,
      );
      _log('Advertising başladı: $yayin');

      // 2) Discovery: diğer cihazları ara
      final arama = await _nearby.startDiscovery(
        takmaAd,
        strateji,
        serviceId: serviceId,
        onEndpointFound: _cihazBulundu,
        onEndpointLost: _cihazKayboldu,
      );
      _log('Discovery başladı: $arama');

      calisiyor = true;
      _bildir();
      return true;
    } catch (e) {
      _log('HATA başlatılamadı: ${_hataMetni(e)}');
      await durdur();
      return false;
    }
  }

  /// Yayını, aramayı ve tüm bağlantıları durdurur.
  Future<void> durdur() async {
    for (final t in _zamanlayicilar.values) {
      t.cancel();
    }
    _zamanlayicilar.clear();

    await _sessizce(_nearby.stopAdvertising);
    await _sessizce(_nearby.stopDiscovery);
    await _sessizce(_nearby.stopAllEndpoints);

    baglilar.clear();
    _bulunanlar.clear();
    _bekleyenler.clear();
    _denemeSayisi.clear();

    if (calisiyor) _log('Durduruldu');
    calisiyor = false;
    _bildir();
  }

  // ---------------------------------------------------------------------------
  // Keşif (discovery) olayları
  // ---------------------------------------------------------------------------

  /// Yakında aynı serviceId ile yayın yapan bir cihaz bulundu.
  void _cihazBulundu(String id, String ad, String bulunanServiceId) {
    _log('Bulundu: $ad ($id)');
    if (baglilar.containsKey(id) || _bekleyenler.containsKey(id)) return;

    _bulunanlar[id] = ad;
    _denemeSayisi[id] = 0;

    // AYNI ANDA İSTEK SORUNU: İki cihaz birbirini aynı anda bulup ikisi de
    // istek gönderirse Nearby bağlantıları çakışıp hata verebilir.
    // Çözüm: takma adı alfabetik olarak küçük olan cihaz isteği gönderir,
    // büyük olan bekler. Karşı taraf bizi hiç bulamazsa diye büyük olan da
    // birkaç saniye sonra kendisi dener (yedek plan).
    if (takmaAd.compareTo(ad) <= 0) {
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
    _bildir();
  }

  // ---------------------------------------------------------------------------
  // Bağlantı kurma
  // ---------------------------------------------------------------------------

  /// Bulunan cihaza bağlantı isteği gönderir.
  Future<void> _istekGonder(String id) async {
    if (!calisiyor) return;
    if (baglilar.containsKey(id) || _bekleyenler.containsKey(id)) return;

    final ad = _bulunanlar[id] ?? id;
    _denemeSayisi[id] = (_denemeSayisi[id] ?? 0) + 1;
    _bekleyenler[id] = ad;
    _log('Bağlantı isteği gönderiliyor: $ad (deneme ${_denemeSayisi[id]})');

    try {
      await _nearby.requestConnection(
        takmaAd,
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
    _bildir();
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
      if (calisiyor && _bulunanlar.containsKey(id)) {
        _istekGonder(id);
      }
    });
  }

  /// Bağlantı başlatıldı (gelen ya da giden). Her iki cihazda da çağrılır.
  /// Aşama 1'de doğrulama yok: tüm istekleri otomatik kabul ediyoruz.
  Future<void> _baglantiBasladi(String id, ConnectionInfo bilgi) async {
    final yon = bilgi.isIncomingConnection ? 'gelen' : 'giden';
    _log('Bağlantı isteği ($yon): ${bilgi.endpointName}');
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
      baglilar[id] = ad;
      _bulunanlar.remove(id);
      _zamanlayicilar.remove(id)?.cancel();
      _denemeSayisi.remove(id);
      _log('BAĞLANDI: $ad');
    } else {
      _log('Bağlantı başarısız ($ad): ${durum.name}');
      // Cihaz hâlâ görünüyorsa biraz sonra tekrar dene
      if (_bulunanlar.containsKey(id)) {
        _yenidenDenemeZamanla(id, Duration(milliseconds: 2000 + _rastgele.nextInt(3000)));
      }
    }
    _bildir();
  }

  /// Bağlı bir cihazla bağlantı koptu: listeden çıkar.
  void _baglantiKoptu(String id) {
    final ad = baglilar.remove(id) ?? _bekleyenler.remove(id) ?? id;
    _log('KOPTU: $ad');

    // Cihaz yakında olabilir; tekrar bağlanmayı dene. Gerçekten gittiyse
    // deneme hakkı bitince vazgeçeriz.
    if (calisiyor) {
      _bulunanlar[id] = ad;
      _denemeSayisi[id] = 0;
      _yenidenDenemeZamanla(id, Duration(milliseconds: 2000 + _rastgele.nextInt(3000)));
    }
    _bildir();
  }

  // ---------------------------------------------------------------------------
  // Mesajlaşma
  // ---------------------------------------------------------------------------

  /// Gelen payload'ı UTF-8 olarak çözüp mesaj listesine ekler.
  void _payloadGeldi(String id, Payload payload) {
    if (payload.type != PayloadType.BYTES || payload.bytes == null) return;

    // utf8.decode Türkçe karakterleri (ç, ğ, ı, ö, ş, ü) doğru çözer.
    final metin = utf8.decode(payload.bytes!, allowMalformed: true);
    final ad = baglilar[id] ?? _bekleyenler[id] ?? id;

    mesajlar.add(Mesaj(gonderen: ad, metin: metin, zaman: DateTime.now(), benden: false));
    _log('Mesaj geldi: $ad (${payload.bytes!.length} byte)');
    _bildir();
  }

  /// Metni UTF-8 byte'lara çevirip bağlı TÜM cihazlara gönderir.
  Future<bool> mesajGonder(String metin) async {
    metin = metin.trim();
    if (metin.isEmpty) return false;
    if (baglilar.isEmpty) {
      _log('Mesaj gönderilemedi: bağlı cihaz yok');
      return false;
    }

    // String -> UTF-8 byte dizisi (Türkçe karakterler 2 byte olur)
    final bytes = Uint8List.fromList(utf8.encode(metin));

    var basarili = 0;
    for (final entry in baglilar.entries.toList()) {
      try {
        await _nearby.sendBytesPayload(entry.key, bytes);
        basarili++;
      } catch (e) {
        _log('HATA gönderilemedi (${entry.value}): ${_hataMetni(e)}');
      }
    }

    mesajlar.add(Mesaj(gonderen: takmaAd, metin: metin, zaman: DateTime.now(), benden: true));
    _log('Mesaj gönderildi: $basarili/${baglilar.length} cihaz');
    _bildir();
    return basarili > 0;
  }

  // ---------------------------------------------------------------------------
  // Log ve yardımcılar
  // ---------------------------------------------------------------------------

  /// Saat damgalı log satırı ekler (en fazla 500 satır tutulur).
  void _log(String metin) {
    final satir = '[${saatMetni(DateTime.now(), saniye: true)}] $metin';
    loglar.add(satir);
    if (loglar.length > 500) loglar.removeAt(0);
    debugPrint('AfetMesh $satir');
    _bildir();
  }

  /// Dışarıdan (ör. ekrandan) log eklemek için
  void log(String metin) => _log(metin);

  void loglariTemizle() {
    loglar.clear();
    _bildir();
  }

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

  void _bildir() {
    if (!_kapatildi) notifyListeners();
  }

  @override
  void dispose() {
    _kapatildi = true;
    durdur();
    super.dispose();
  }
}

/// "14:05" veya "14:05:09" biçiminde saat metni
String saatMetni(DateTime t, {bool saniye = false}) {
  String iki(int n) => n.toString().padLeft(2, '0');
  final s = '${iki(t.hour)}:${iki(t.minute)}';
  return saniye ? '$s:${iki(t.second)}' : s;
}
