import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../data/mesaj.dart';
import 'fake_transport.dart';
import 'flooding_router.dart';
import 'mesh_transport.dart';
import 'nearby_transport.dart';

/// Ekrandaki mesaj listesinin bir satırı: mesajın kendisi + bize nasıl geldiği.
class MesajKaydi {
  final Mesaj mesaj;
  final bool benden; // true ise bu cihazda yazıldı
  final String? uzerinden; // hangi komşu üzerinden geldi (takma ad)
  final DateTime alinma; // bu cihaza ulaştığı an

  MesajKaydi({
    required this.mesaj,
    required this.benden,
    this.uzerinden,
    required this.alinma,
  });

  /// Kaç adımda geldi (kendi mesajım için 0)
  int get adim => benden ? 0 : mesaj.adimSayisi;
}

/// Uygulamanın ağ durumunu tutan servis (ekran bunu dinler).
///
/// Bağlantıyı kendisi kurmaz; bir [MeshTransport]'a devreder. Gelen paketler
/// için ne yapılacağına [FloodingRouter] karar verir; bu sınıf kararı uygular
/// (ekrana ekle, komşulara ilet, log'a yaz).
class MeshService extends ChangeNotifier {
  static const _kanal = MethodChannel('afet_mesh/cihaz');

  late MeshTransport _transport = _yeniNearby();
  MeshTransport get transport => _transport;

  /// Sahte transport kullanılıyorsa true
  bool get sahteMod => _transport is FakeTransport;

  /// Uygulama emülatörde mi çalışıyor (açılışta tespit edilir)
  bool emulatorMu = false;

  /// Sahte ağ ayarları
  SahteTopoloji sahteTopoloji = SahteTopoloji.zincir;
  bool sahteRastgeleKopma = false;

  String takmaAd = '';
  String cihazId = ''; // kalıcı kimlik (Mesaj.gonderenId)
  bool calisiyor = false;

  /// Bağlı cihazlar: endpointId -> takma ad
  final Map<String, String> baglilar = {};

  /// Flooding kararlarını veren algoritma (kimlik yüklenince yeniden kurulur)
  FloodingRouter _router = FloodingRouter(benimId: '');

  final List<MesajKaydi> mesajlar = [];
  final List<String> loglar = [];

  // --- Gerçek mod test ayarı: izinli cihazlar ---

  /// Açıksa sadece [izinliAdlar] içindeki takma adlarla bağlantı kurulur
  bool izinliFiltresi = false;
  final Set<String> izinliAdlar = {};

  /// Keşifte görülen takma adlar (ayarlarda işaretlenebilsin diye)
  final Set<String> gorulenAdlar = {};

  String? _dosyaKlasoru;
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

  /// Kimliği/takma adı yükler, emülatördeysek otomatik sahte ağa geçer.
  Future<void> hazirla() async {
    try {
      _dosyaKlasoru = await _kanal.invokeMethod<String>('dosyaKlasoru');
    } catch (e) {
      _log('HATA dosya klasörü alınamadı: $e');
    }
    await _kimligiYukle();
    await _izinlileriYukle();
    _router = FloodingRouter(benimId: cihazId);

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

  /// Kalıcı cihaz kimliğini (UUID) ve takma adı dosyadan okur; ilk açılışta üretir.
  Future<void> _kimligiYukle() async {
    try {
      final idDosyasi = File('$_dosyaKlasoru/cihaz_id.txt');
      final adDosyasi = File('$_dosyaKlasoru/takma_ad.txt');

      if (await idDosyasi.exists()) cihazId = (await idDosyasi.readAsString()).trim();
      if (cihazId.isEmpty) {
        cihazId = const Uuid().v4();
        await idDosyasi.writeAsString(cihazId);
      }

      if (await adDosyasi.exists()) takmaAd = (await adDosyasi.readAsString()).trim();
      if (takmaAd.isEmpty) {
        // UUID'nin ilk 4 karakteri yeterince ayırt edici
        takmaAd = 'Cihaz-${cihazId.replaceAll('-', '').substring(0, 4).toUpperCase()}';
        await adDosyasi.writeAsString(takmaAd);
        _log('Yeni takma ad üretildi: $takmaAd');
      }
    } catch (e) {
      // Dosya okunamazsa bile uygulama çalışsın: geçici kimlik kullan
      cihazId = cihazId.isEmpty ? const Uuid().v4() : cihazId;
      final kod = Random().nextInt(0xFFFF).toRadixString(16).toUpperCase().padLeft(4, '0');
      takmaAd = takmaAd.isEmpty ? 'Cihaz-$kod' : takmaAd;
      _log('HATA kimlik dosyası: $e (geçici ad: $takmaAd)');
    }
    _bildir();
  }

  // ---------------------------------------------------------------------------
  // Transport seçimi
  // ---------------------------------------------------------------------------

  NearbyTransport _yeniNearby() => NearbyTransport(
        izinliMi: _izinliMi,
        onCihazGoruldu: (ad) {
          if (gorulenAdlar.add(ad)) _bildir();
        },
      );

  FakeTransport _yeniSahte() => FakeTransport(
        topoloji: sahteTopoloji,
        rastgeleKopma: sahteRastgeleKopma,
      );

  /// Gerçek (Nearby) ve sahte transport arasında geçiş yapar.
  Future<void> transportSec({required bool sahte}) async {
    if (sahte == sahteMod) return;
    await _transportDegistir(sahte ? _yeniSahte() : _yeniNearby());
  }

  /// Sahte ağın topolojisini değiştirir (sahte moddaysak ağ yeniden kurulur).
  Future<void> topolojiSec(SahteTopoloji t) async {
    sahteTopoloji = t;
    if (sahteMod) await _transportDegistir(_yeniSahte());
    _bildir();
  }

  Future<void> rastgeleKopmaSec(bool acik) async {
    sahteRastgeleKopma = acik;
    if (sahteMod) await _transportDegistir(_yeniSahte());
    _bildir();
  }

  /// Eski transport'u durdurup yenisini takar; çalışıyorduysak yenisini başlatır.
  Future<void> _transportDegistir(MeshTransport yeni) async {
    final calisiyorduk = calisiyor;
    await durdur();
    _olaylariKes(_transport);

    _transport = yeni;
    _olaylariBagla(_transport);
    _log('Bağlantı katmanı: ${_transport.ad}');

    if (calisiyorduk) await baslat();
    _bildir();
  }

  /// Demo: sahte ağdaki bir cihaz mesaj yazsın (sadece sahte modda)
  void sahteMesajYaz(String cihazId, String icerik) {
    final t = _transport;
    if (t is FakeTransport) t.sahteMesajGonder(cihazId, icerik);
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
    t.onVeriGeldi = _paketGeldi;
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
  // Flooding: gelen paket
  // ---------------------------------------------------------------------------

  /// Bir komşudan paket geldi: çöz, router'a sor, kararı uygula.
  void _paketGeldi(String komsuId, Uint8List veri) {
    final komsuAd = baglilar[komsuId] ?? komsuId;

    // 1) Byte -> Mesaj. Bozuk/tanınmayan paket uygulamayı çökertmesin.
    final Mesaj mesaj;
    try {
      mesaj = Mesaj.fromBytes(veri);
    } on FormatException catch (e) {
      _log('HATA bozuk paket ($komsuAd, ${veri.length} byte), atıldı: ${e.message}');
      return;
    }

    // 2) Ne yapacağımıza algoritma karar verir.
    final sonuc = _router.gelenMesaj(mesaj, komsuId, baglilar.keys);
    final etiket = '"${mesaj.icerik}" [${mesaj.kisaId}]';

    // 3) Kararı uygula.
    switch (sonuc.karar) {
      case Karar.kendiMesajim:
        _log('KENDİ MESAJIM GERİ GELDİ (kimden: $komsuAd), ATILDI $etiket');

      case Karar.tekrar:
        _log('TEKRAR, ATILDI (kimden: $komsuAd) $etiket');

      case Karar.yeni:
        mesajlar.add(MesajKaydi(
          mesaj: mesaj,
          benden: false,
          uzerinden: komsuAd,
          alinma: DateTime.now(),
        ));
        _log('ALINDI (${mesaj.adimSayisi} adım, ${mesaj.gonderenAd} yazdı, '
            '$komsuAd üzerinden) $etiket');

        final kopya = sonuc.iletilecek;
        if (kopya == null) {
          _log('TTL BİTTİ, iletilmedi $etiket');
        } else {
          _paketiGonder(kopya, sonuc.hedefler).then((n) {
            _log('İLETİLDİ ($n cihaza, ttl ${kopya.ttl}) $etiket');
          });
        }
    }
    _bildir();
  }

  // ---------------------------------------------------------------------------
  // Mesaj yazma
  // ---------------------------------------------------------------------------

  /// Bu cihazda yeni mesaj yazar ve bağlı TÜM komşulara gönderir.
  Future<bool> mesajGonder(String metin, {MesajTipi tip = MesajTipi.MESAJ}) async {
    metin = metin.trim();
    if (metin.isEmpty) return false;
    if (baglilar.isEmpty) {
      _log('Mesaj gönderilemedi: bağlı cihaz yok');
      return false;
    }

    final mesaj = Mesaj.yeni(
      tip: tip,
      gonderenId: cihazId,
      gonderenAd: takmaAd,
      icerik: metin,
    );
    // Router id'yi kaydeder: mesaj dolaşıp geri gelirse tanıyacağız
    final hedefler = _router.kendiMesajim(mesaj, baglilar.keys);
    final n = await _paketiGonder(mesaj, hedefler);

    mesajlar.add(MesajKaydi(mesaj: mesaj, benden: true, alinma: DateTime.now()));
    _log('GÖNDERİLDİ ($n/${hedefler.length} cihaza) "$metin" [${mesaj.kisaId}]');
    _bildir();
    return n > 0;
  }

  /// Mesajı JSON -> UTF-8 byte olarak verilen komşulara yollar; başarılı sayısını döner.
  Future<int> _paketiGonder(Mesaj mesaj, List<String> hedefler) async {
    final bytes = mesaj.toBytes();
    var basarili = 0;
    for (final id in hedefler) {
      try {
        await _transport.gonder(id, bytes);
        basarili++;
      } catch (e) {
        final hata = e is PlatformException ? '${e.code} ${e.message ?? ''}' : '$e';
        _log('HATA gönderilemedi (${baglilar[id] ?? id}): $hata');
      }
    }
    return basarili;
  }

  // ---------------------------------------------------------------------------
  // İzinli cihazlar (gerçek mod test ayarı)
  // ---------------------------------------------------------------------------

  /// Filtre kapalıysa herkes, açıksa sadece listedekiler izinli
  bool _izinliMi(String ad) => !izinliFiltresi || izinliAdlar.contains(ad);

  Future<void> izinliFiltresiSec(bool acik) async {
    izinliFiltresi = acik;
    _log('İzinli cihaz filtresi: ${acik ? 'AÇIK (${izinliAdlar.join(', ')})' : 'kapalı'}');
    await _izinlileriKaydet();
    _bildir();
  }

  Future<void> izinliAyarla(String ad, bool izinli) async {
    ad = ad.trim();
    if (ad.isEmpty) return;
    izinli ? izinliAdlar.add(ad) : izinliAdlar.remove(ad);
    await _izinlileriKaydet();
    _bildir();
  }

  /// Dosya biçimi: 1. satır filtre (1/0), sonraki satırlar izinli takma adlar
  Future<void> _izinlileriKaydet() async {
    if (_dosyaKlasoru == null) return;
    try {
      final satirlar = [izinliFiltresi ? '1' : '0', ...izinliAdlar];
      await File('$_dosyaKlasoru/izinli_cihazlar.txt').writeAsString(satirlar.join('\n'));
    } catch (e) {
      _log('HATA izinli liste kaydedilemedi: $e');
    }
  }

  Future<void> _izinlileriYukle() async {
    try {
      final dosya = File('$_dosyaKlasoru/izinli_cihazlar.txt');
      if (!await dosya.exists()) return;
      final satirlar = (await dosya.readAsLines()).where((s) => s.trim().isNotEmpty).toList();
      if (satirlar.isEmpty) return;
      izinliFiltresi = satirlar.first.trim() == '1';
      izinliAdlar.addAll(satirlar.skip(1).map((s) => s.trim()));
      if (izinliFiltresi) _log('İzinli cihaz filtresi AÇIK: ${izinliAdlar.join(', ')}');
    } catch (e) {
      _log('HATA izinli liste okunamadı: $e');
    }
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
