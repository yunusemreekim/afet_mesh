import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import 'fake_transport.dart';
import 'mesh_transport.dart';
import 'nearby_transport.dart';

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

/// Uygulamanın ağ durumunu tutan servis (ekran bunu dinler).
///
/// Bağlantıyı kendisi kurmaz; bir [MeshTransport]'a devreder. Böylece gerçek
/// Nearby ile sahte (emülatör) bağlantı arasında geçiş yapılabilir.
class MeshService extends ChangeNotifier {
  static const _kanal = MethodChannel('afet_mesh/cihaz');

  MeshTransport _transport = NearbyTransport();
  MeshTransport get transport => _transport;

  /// Sahte transport kullanılıyorsa true
  bool get sahteMod => _transport is FakeTransport;

  /// Uygulama emülatörde mi çalışıyor (açılışta tespit edilir)
  bool emulatorMu = false;

  String takmaAd = '';
  bool calisiyor = false;

  /// Bağlı cihazlar: endpointId -> takma ad
  final Map<String, String> baglilar = {};

  final List<Mesaj> mesajlar = [];
  final List<String> loglar = [];

  bool _kapatildi = false;

  MeshService() {
    _olaylariBagla(_transport);
  }

  /// Ekranın üstünde gösterilen durum metni
  String get durumMetni {
    if (!calisiyor) return 'Kapalı';
    if (baglilar.isEmpty) return 'Aranıyor...';
    return '${baglilar.length} cihaz bağlı';
  }

  // ---------------------------------------------------------------------------
  // Açılış
  // ---------------------------------------------------------------------------

  /// Takma adı yükler ve emülatördeysek otomatik olarak sahte transport'a geçer.
  Future<void> hazirla() async {
    await _takmaAdiYukle();
    try {
      emulatorMu = await _kanal.invokeMethod<bool>('emulatorMu') ?? false;
    } catch (e) {
      _log('HATA emülatör kontrolü: $e');
    }
    if (emulatorMu) {
      _log('Emülatör algılandı → sahte cihazlar kullanılacak');
      await transportSec(sahte: true);
    }
    _bildir();
  }

  /// Takma adı dosyadan okur; ilk açılışta "Cihaz-4F2A" gibi yeni bir ad üretip kaydeder.
  Future<void> _takmaAdiYukle() async {
    try {
      final klasor = await _kanal.invokeMethod<String>('dosyaKlasoru');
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
      final kod = Random().nextInt(0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0');
      takmaAd = 'Cihaz-$kod';
      _log('HATA takma ad dosyası: $e (geçici ad: $takmaAd)');
    }
    _bildir();
  }

  // ---------------------------------------------------------------------------
  // Transport seçimi
  // ---------------------------------------------------------------------------

  /// Gerçek (Nearby) ve sahte transport arasında geçiş yapar.
  /// Çalışırken geçilirse eskisini durdurup yenisini başlatır.
  Future<void> transportSec({required bool sahte}) async {
    if (sahte == sahteMod) return;
    final calisiyorduk = calisiyor;

    // Eski transport'u durdur ve olaylarını kes
    await durdur();
    _olaylariKes(_transport);

    _transport = sahte ? FakeTransport() : NearbyTransport();
    _olaylariBagla(_transport);
    _log('Bağlantı katmanı: ${_transport.ad}');

    if (calisiyorduk) await baslat();
    _bildir();
  }

  /// Transport'tan gelen olayları bu servise yönlendirir.
  void _olaylariBagla(MeshTransport t) {
    t.onLog = _log;
    t.onBaglandi = (id, ad) {
      baglilar[id] = ad;
      _bildir();
    };
    t.onKoptu = (id) {
      baglilar.remove(id);
      _bildir();
    };
    t.onVeriGeldi = _veriGeldi;
  }

  void _olaylariKes(MeshTransport t) {
    t.onLog = null;
    t.onBaglandi = null;
    t.onKoptu = null;
    t.onVeriGeldi = null;
  }

  // ---------------------------------------------------------------------------
  // Başlat / Durdur
  // ---------------------------------------------------------------------------

  Future<bool> baslat() async {
    if (calisiyor) return true;
    final ok = await _transport.baslat(takmaAd);
    calisiyor = ok;
    _bildir();
    return ok;
  }

  Future<void> durdur() async {
    final calisiyorduk = calisiyor;
    await _transport.durdur();
    baglilar.clear();
    calisiyor = false;
    if (calisiyorduk) _log('Durduruldu');
    _bildir();
  }

  // ---------------------------------------------------------------------------
  // Mesajlaşma
  // ---------------------------------------------------------------------------

  /// Gelen byte'ları UTF-8 olarak çözüp mesaj listesine ekler.
  void _veriGeldi(String id, Uint8List veri) {
    // utf8.decode Türkçe karakterleri (ç, ğ, ı, ö, ş, ü) doğru çözer.
    final metin = utf8.decode(veri, allowMalformed: true);
    final ad = baglilar[id] ?? id;

    mesajlar.add(Mesaj(gonderen: ad, metin: metin, zaman: DateTime.now(), benden: false));
    _log('Mesaj geldi: $ad (${veri.length} byte)');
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
    final hedefler = baglilar.entries.toList();
    for (final hedef in hedefler) {
      try {
        await _transport.gonder(hedef.key, bytes);
        basarili++;
      } catch (e) {
        final hata = e is PlatformException ? '${e.code} ${e.message ?? ''}' : '$e';
        _log('HATA gönderilemedi (${hedef.value}): $hata');
      }
    }

    mesajlar.add(Mesaj(gonderen: takmaAd, metin: metin, zaman: DateTime.now(), benden: true));
    _log('Mesaj gönderildi: $basarili/${hedefler.length} cihaz');
    _bildir();
    return basarili > 0;
  }

  // ---------------------------------------------------------------------------
  // Log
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

  void _bildir() {
    if (!_kapatildi) notifyListeners();
  }

  @override
  void dispose() {
    _kapatildi = true;
    _transport.durdur();
    super.dispose();
  }
}

/// "14:05" veya "14:05:09" biçiminde saat metni
String saatMetni(DateTime t, {bool saniye = false}) {
  String iki(int n) => n.toString().padLeft(2, '0');
  final s = '${iki(t.hour)}:${iki(t.minute)}';
  return saniye ? '$s:${iki(t.second)}' : s;
}
