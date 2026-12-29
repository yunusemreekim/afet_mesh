import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../data/konum.dart';
import '../data/mesaj.dart';
import '../data/mesaj_kaydi.dart';
import '../data/sos_durumu.dart';
import '../data/veritabani.dart';
import '../services/konum_servisi.dart';
import '../services/pil_servisi.dart';
import 'fake_transport.dart';
import 'flooding_router.dart';
import 'mesh_transport.dart';
import 'nearby_transport.dart';

// Ekran MesajKaydi ve SosDurumu'nu bu dosya üzerinden kullanabilsin
export '../data/mesaj_kaydi.dart';
export '../data/sos_durumu.dart';
export '../data/veritabani.dart' show CihazKaydi;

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

  /// Sunucudaki banlı gönderen id'leri (SyncServisi indirir, main.dart buraya aktarır)
  Set<String> _banlilar = {};

  final List<MesajKaydi> mesajlar = [];
  final List<String> loglar = [];

  /// Kalıcı kayıt (mesajlar, cihazlar)
  final DatabaseHelper _db = DatabaseHelper.instance;

  // --- Konum ---

  /// Benim son bilinen konumum (SOS'lara uzaklık için), 60 sn'de bir yenilenir
  Konum? benimKonumum;
  String? konumHatasi; // konum alınamadıysa nedeni
  Timer? _konumZamanlayici;

  // --- SOS ---

  /// SOS'un tekrar yayılma aralığı
  static const Duration sosTekrarAraligi = Duration(seconds: 60);

  /// Benim SOS'um aktif mi, hangi olaya ait, en son ne zaman yayıldı
  bool sosAktif = false;
  String? _sosOlayId;
  Timer? _sosZamanlayici;
  DateTime? sonSosYayini;
  bool sonSosKonumlu = false;
  int? sonSosPil;

  /// Biri bağlanınca SOS'u hemen yeniden yaymak için kısa bekleme
  /// (aynı anda birkaç cihaz bağlanırsa tek yayın yapılsın)
  Timer? _baglantiSosZamanlayici;

  /// Şu an bir SOS yayını hazırlanıyor mu (konum bekleniyor olabilir)
  bool _sosYayiliyor = false;

  /// Kimse bağlı değilken söylenen "Güvendeyim": ilk bağlanan komşuya gönderilir
  Mesaj? _bekleyenGuvendeyim;

  /// İlk açılış karşılaması tamamlandı mı (ad + izin açıklaması)
  bool karsilamaTamam = false;

  /// Daha önce bağlanılan cihazlar (Yakındakiler ekranı için), en yeni üstte
  List<CihazKaydi> cihazKayitlari = [];

  /// Başkalarının SOS'ları: olayId -> özet (aynı olayın tekrarları tek satır)
  final Map<String, SosDurumu> _sosler = {};

  /// Ekrandaki "Aktif SOS'lar" listesi: aktifler üstte, güvende olanlar altta
  List<SosDurumu> get sosListesi => SosDurumu.sirala(_sosler.values);

  // --- Gerçek mod test ayarı: izinli cihazlar ---

  /// Açıksa sadece [izinliAdlar] içindeki takma adlarla bağlantı kurulur
  bool izinliFiltresi = false;
  final Set<String> izinliAdlar = {};

  /// Keşifte görülen takma adlar (ayarlarda işaretlenebilsin diye)
  final Set<String> gorulenAdlar = {};

  String? _dosyaKlasoru;
  bool _kapatildi = false;

  /// Uygulamanın dosya klasörü (SyncServisi API adresini buraya yazar)
  String? get dosyaKlasoru => _dosyaKlasoru;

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
    karsilamaTamam = await File('$_dosyaKlasoru/karsilama_tamam.txt').exists();
    _router = FloodingRouter(benimId: cihazId)..banlilar = _banlilar;
    await _veritabaniniYukle();
    await _cihazlariYenile();

    try {
      emulatorMu = await _kanal.invokeMethod<bool>('emulatorMu') ?? false;
    } catch (e) {
      _log('HATA emülatör kontrolü: $e');
    }
    if (emulatorMu) {
      _log('Emülatör algılandı → sahte cihazlar kullanılacak');
      await transportSec(sahte: true);
    }

    // Konumumu şimdi ve 60 sn'de bir güncelle (SOS'lara uzaklık için)
    // İlk açılışta izin karşılama ekranında istenir; burada pencere açma
    unawaited(_konumuGuncelle(izinIste: karsilamaTamam));
    _konumZamanlayici = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _konumuGuncelle(izinIste: false),
    );

    // Uygulama SOS aktifken kapandıysa aynı olay_id ile devam et
    await _sosaDevamEt();
    _bildir();
  }

  /// Karşılama bitti: bir daha gösterme.
  Future<void> karsilamayiTamamla() async {
    karsilamaTamam = true;
    try {
      await File('$_dosyaKlasoru/karsilama_tamam.txt').writeAsString('1');
    } catch (e) {
      _log('HATA karşılama bayrağı yazılamadı: $e');
    }
    unawaited(_konumuGuncelle(izinIste: false));
    _bildir();
  }

  /// Takma adı değiştirir (mesajlarda görünen ad). Ağ çalışıyorsa yeni adla
  /// yeniden başlatılır, çünkü Nearby adı yayın başlarken alır.
  Future<void> takmaAdDegistir(String yeniAd) async {
    yeniAd = yeniAd.trim();
    if (yeniAd.isEmpty || yeniAd == takmaAd) return;
    takmaAd = yeniAd;
    try {
      await File('$_dosyaKlasoru/takma_ad.txt').writeAsString(takmaAd);
    } catch (e) {
      _log('HATA takma ad yazılamadı: $e');
    }
    _log('Takma ad değişti: $takmaAd');
    if (calisiyor) {
      await durdur();
      await baslat();
    }
    _bildir();
  }

  /// cihazlar tablosunu belleğe okur (Yakındakiler ekranı için)
  Future<void> _cihazlariYenile() async {
    if (!_db.acikMi) return;
    try {
      cihazKayitlari = await _db.cihazlar();
      _bildir();
    } catch (e) {
      _log('HATA cihaz listesi okunamadı: $e');
    }
  }

  /// Veritabanını açar; eski mesajları ekrana, id'lerini router hafızasına,
  /// SOS'ları listeye yükler.
  Future<void> _veritabaniniYukle() async {
    try {
      await _db.ac();
      await _db.tumCihazlarKopuk();

      final eskiMesajlar = await _db.sonMesajlar(limit: 200);
      mesajlar.insertAll(0, eskiMesajlar);

      // Yeniden başlatma sonrası eski bir mesaj tekrar gelirse "yeni" sanılmasın
      final idler = await _db.sonMesajIdleri(limit: 1000);
      _router.gorulenleriYukle(idler);

      _sosler.addAll(SosDurumu.listeOlustur(await _db.sosMesajlari()));
      _log('Veritabanı: ${eskiMesajlar.length} mesaj yüklendi, '
          '${idler.length} id hafızada, ${_sosler.length} SOS olayı');
    } catch (e) {
      _log('HATA veritabanı açılamadı: $e (mesajlar kaydedilmeyecek)');
    }
  }

  /// Veritabanı işlemini arka planda çalıştırır; hata olursa sadece log'a yazar.
  void _dbIslem(Future<void> Function() islem) {
    if (!_db.acikMi) return;
    islem().catchError((Object e) => _log('HATA veritabanı: $e'));
  }

  /// Konumumu yeniler (alınamazsa eski konum korunur).
  Future<void> _konumuGuncelle({required bool izinIste}) async {
    final sonuc = await KonumServisi.konumAl(izinIste: izinIste);
    final ilkKonum = benimKonumum == null && sonuc.konum != null;
    if (sonuc.konum != null) benimKonumum = sonuc.konum;
    // Sadece durum değişince log'a yaz (ilk konum ya da hata değişti)
    if (ilkKonum || sonuc.hata != konumHatasi) {
      konumHatasi = sonuc.hata;
      _log(sonuc.konum != null
          ? 'Konumum: ${sonuc.konum}${sonuc.hata != null ? ' (${sonuc.hata})' : ''}'
          : 'Konum alınamadı: ${sonuc.hata}');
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
        merkez: () => benimKonumum, // sahte cihazlar benim etrafımda dursun
      )..banlilar = _banlilar;

  /// Ban listesini benim router'ıma ve (sahte moddaysak) sanal telefonlara aktarır.
  /// Router ya da sahte ağ yeniden kurulursa liste [_banlilar]'dan tekrar verilir.
  /// (SyncServisi her bildiriminde çağrılır; liste aynıysa bir şey yapmaz.)
  void banlilariAyarla(Set<String> liste) {
    if (setEquals(liste, _banlilar)) return;
    _banlilar = Set.of(liste);
    _log('Ban listesi: ${_banlilar.length} banlı gönderen');
    _router.banlilar = _banlilar;
    final t = _transport;
    if (t is FakeTransport) t.banlilar = _banlilar;
  }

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

  /// Demo: sahte cihaz SOS başlatsın / güvende olsun
  void sahteSosBaslat(String cihazId) {
    final t = _transport;
    if (t is FakeTransport) t.sahteSosBaslat(cihazId);
    _bildir();
  }

  void sahteGuvende(String cihazId) {
    final t = _transport;
    if (t is FakeTransport) t.sahteGuvende(cihazId);
    _bildir();
  }

  bool sahteSosAktifMi(String cihazId) {
    final t = _transport;
    return t is FakeTransport && t.sahteSosAktifMi(cihazId);
  }

  /// Transport'tan gelen olayları bu servise yönlendirir.
  void _olaylariBagla(MeshTransport t) {
    t.onLog = _log;
    t.onBaglandi = (id, ad) {
      baglilar[id] = ad;
      _dbIslem(() async {
        await _db.cihazGoruldu(ad, bagli: true, endpointId: id);
        await _cihazlariYenile();
      });
      _yeniKomsuyaBekleyenleriGonder(id);
      _bildir();
    };
    t.onKoptu = (id) {
      final ad = baglilar.remove(id);
      if (ad != null) {
        _dbIslem(() async {
          await _db.cihazGoruldu(ad, bagli: false, endpointId: id);
          await _cihazlariYenile();
        });
      }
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
    _dbIslem(_db.tumCihazlarKopuk);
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

      case Karar.engellendi:
        // Banlı kişinin SOS dışı mesajı: ekrana/DB'ye eklenmez, iletilmez
        _log('BANLI GÖNDEREN, ATILDI (${mesaj.gonderenAd}, kimden: $komsuAd) $etiket');

      case Karar.yeni:
        final kayit = MesajKaydi(
          mesaj: mesaj,
          benden: false,
          uzerinden: komsuAd,
          alinma: DateTime.now(),
        );
        mesajlar.add(kayit);
        _dbIslem(() => _db.mesajKaydet(kayit));
        _log('ALINDI (${mesaj.adimSayisi} adım, ${mesaj.gonderenAd} yazdı, '
            '$komsuAd üzerinden) $etiket');

        // SOS / GUVENDEYIM ise aynı olay_id'li satırı güncelle
        if (SosDurumu.ilgiliMi(mesaj)) {
          final olay = SosDurumu.olayKimligi(mesaj);
          final yeniOlay = !_sosler.containsKey(olay);
          _sosler[olay] = SosDurumu.birlestir(_sosler[olay], kayit);
          _log('${mesaj.tip.name} ${mesaj.gonderenAd}: '
              '${yeniOlay ? 'yeni olay' : '${_sosler[olay]!.tekrarSayisi}. mesaj, aynı olay'}, '
              'konum ${mesaj.enlem != null ? 'var' : 'yok'}, pil ${mesaj.pil ?? '?'}');
        }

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
    return await _kendiMesajimiYay(mesaj) > 0;
  }

  /// Bu cihazda yazılan bir mesajı yayar, kaydeder, ekrana ekler.
  /// Kaç komşuya gönderildiğini döner (bağlı kimse yoksa 0; yine de kaydedilir).
  Future<int> _kendiMesajimiYay(Mesaj mesaj) async {
    // Router id'yi kaydeder: mesaj dolaşıp geri gelirse tanıyacağız
    final hedefler = _router.kendiMesajim(mesaj, baglilar.keys);
    final n = await _paketiGonder(mesaj, hedefler);

    final kayit = MesajKaydi(mesaj: mesaj, benden: true, alinma: DateTime.now());
    mesajlar.add(kayit);
    _dbIslem(() => _db.mesajKaydet(kayit));
    _log('GÖNDERİLDİ ${mesaj.tip.name} ($n/${hedefler.length} cihaza) '
        '"${mesaj.icerik}" [${mesaj.kisaId}]');
    _bildir();
    return n;
  }

  // ---------------------------------------------------------------------------
  // SOS
  // ---------------------------------------------------------------------------

  /// SOS'u başlatır: hemen bir SOS yayar, sonra 60 sn'de bir tekrarlar.
  /// Tüm tekrarlar aynı olay_id'yi, her biri farklı mesaj id'sini taşır.
  Future<void> sosBaslat() async {
    if (sosAktif) return;
    _sosOlayId = const Uuid().v4();
    _log('SOS BAŞLADI (olay ${_sosOlayId!.substring(0, 8)}), '
        '${sosTekrarAraligi.inSeconds} sn\'de bir tekrarlanacak');
    // Uygulama kapanırsa açılışta devam edebilmek için olay_id'yi dosyaya yaz
    await _aktifSosuKaydet(_sosOlayId);
    await _sosuCalistir();
  }

  /// SOS'u aktif yapar, hemen yayar ve 60 sn'lik tekrarı kurar.
  Future<void> _sosuCalistir() async {
    sosAktif = true;
    _bekleyenGuvendeyim = null; // yeni SOS, eski güvendeyim beklemesini geçersiz kılar
    _bildir();
    await _sosYay();
    _sosZamanlayici?.cancel();
    _sosZamanlayici = Timer.periodic(sosTekrarAraligi, (_) => _sosYay());
  }

  /// Açılışta: dosyada aktif SOS varsa aynı olay_id ile devam et.
  Future<void> _sosaDevamEt() async {
    try {
      final dosya = File('$_dosyaKlasoru/aktif_sos.txt');
      if (!await dosya.exists()) return;
      final olayId = (await dosya.readAsString()).trim();
      if (olayId.isEmpty) return;
      _sosOlayId = olayId;
      _log('Uygulama SOS aktifken kapanmış: SOS devam ediyor (olay ${olayId.substring(0, 8)})');
      unawaited(_sosuCalistir());
    } catch (e) {
      _log('HATA aktif SOS okunamadı: $e');
    }
  }

  /// Aktif SOS'un olay_id'sini dosyaya yazar; null ise dosyayı siler.
  Future<void> _aktifSosuKaydet(String? olayId) async {
    try {
      final dosya = File('$_dosyaKlasoru/aktif_sos.txt');
      if (olayId == null) {
        if (await dosya.exists()) await dosya.delete();
      } else {
        await dosya.writeAsString(olayId);
      }
    } catch (e) {
      _log('HATA aktif SOS kaydedilemedi: $e');
    }
  }

  /// Yeni bir komşu bağlandı: bekleyen SOS/Güvendeyim varsa hemen gönder.
  void _yeniKomsuyaBekleyenleriGonder(String komsuId) {
    // Aktif SOS: 2 sn içinde (başka bağlantılar da gelsin diye) güncel SOS yay
    if (sosAktif) {
      _baglantiSosZamanlayici?.cancel();
      _baglantiSosZamanlayici = Timer(const Duration(seconds: 2), () {
        // Bir yayın zaten sürüyorsa (konum bekleniyor) o yayın konumu alınca
        // yeni komşu dahil herkese gider; az önce yayıldıysa da tekrar gerekmez.
        final son = sonSosYayini;
        final yeniYayildi = son != null && DateTime.now().difference(son).inSeconds < 5;
        if (_sosYayiliyor || yeniYayildi) return;
        _log('Yeni bağlantı: aktif SOS hemen yeniden yayılıyor');
        _sosYay();
      });
    }
    // Kimse yokken söylenmiş "Güvendeyim": aynı mesajı yeni komşuya ilet
    final g = _bekleyenGuvendeyim;
    if (g != null) {
      _paketiGonder(g, [komsuId]).then((n) {
        if (n > 0) {
          _bekleyenGuvendeyim = null;
          _log('Bekleyen GÜVENDEYİM gönderildi (${baglilar[komsuId] ?? komsuId})');
        }
      });
    }
  }

  /// Güncel konum ve pille YENİ bir SOS mesajı (aynı olay_id) yayar.
  Future<void> _sosYay() async {
    final olayId = _sosOlayId;
    if (!sosAktif || olayId == null || _sosYayiliyor) return;
    _sosYayiliyor = true;
    try {
      await _sosMesajiniYay(olayId);
    } finally {
      _sosYayiliyor = false;
    }
  }

  Future<void> _sosMesajiniYay(String olayId) async {
    // Konum alınamazsa (izin/GPS/10 sn zaman aşımı) SOS yine gider, konum boş
    final konum = await KonumServisi.konumAl(izinIste: true);
    if (konum.konum != null) benimKonumum = konum.konum;
    final pil = await PilServisi.pilAl();
    if (!sosAktif || _sosOlayId != olayId) return; // bu arada "Güvendeyim" dendiyse

    final mesaj = Mesaj.yeni(
      tip: MesajTipi.SOS,
      gonderenId: cihazId,
      gonderenAd: takmaAd,
      icerik: 'SOS! Yardım lazım',
      enlem: konum.konum?.enlem,
      boylam: konum.konum?.boylam,
      pil: pil,
      olayId: olayId,
    );
    sonSosYayini = DateTime.now();
    sonSosKonumlu = konum.konum != null;
    sonSosPil = pil;
    if (konum.hata != null) _log('SOS konumu: ${konum.hata}');

    final n = await _kendiMesajimiYay(mesaj);
    if (n == 0) _log('SOS: şu an bağlı cihaz yok; kaydedildi, biri bağlanınca hemen gönderilecek');
  }

  /// "Güvendeyim": SOS tekrarını durdurur ve aynı olay_id ile GUVENDEYIM yayar.
  Future<void> guvendeyim() async {
    final olayId = _sosOlayId;
    _sosZamanlayici?.cancel();
    _sosZamanlayici = null;
    _baglantiSosZamanlayici?.cancel();
    sosAktif = false;
    _sosOlayId = null;
    _bildir();
    await _aktifSosuKaydet(null);
    if (olayId == null) return;

    final konum = await KonumServisi.konumAl(izinIste: false);
    final pil = await PilServisi.pilAl();
    final mesaj = Mesaj.yeni(
      tip: MesajTipi.GUVENDEYIM,
      gonderenId: cihazId,
      gonderenAd: takmaAd,
      icerik: 'Güvendeyim',
      enlem: konum.konum?.enlem,
      boylam: konum.konum?.boylam,
      pil: pil,
      olayId: olayId,
    );
    _log('GÜVENDEYİM (olay ${olayId.substring(0, 8)}), SOS durduruldu');
    final n = await _kendiMesajimiYay(mesaj);
    if (n == 0) {
      // Kimse duymadı: karşı tarafta SOS sonsuza dek aktif görünmesin diye
      // ilk bağlanan komşuya bu mesajı gönder
      _bekleyenGuvendeyim = mesaj;
      _log('GÜVENDEYİM: bağlı cihaz yok; biri bağlanınca gönderilecek');
    }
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
    _sosZamanlayici?.cancel();
    _baglantiSosZamanlayici?.cancel();
    _konumZamanlayici?.cancel();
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
