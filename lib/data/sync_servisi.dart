import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'toplanma_alani.dart';
import 'veritabani.dart';

/// Bir senkronizasyon denemesinin sonucu (elle "Şimdi senkronize et" için)
enum SyncSonucu { basarili, internetYok, sunucuyaUlasilamadi, zatenCalisiyor }

/// İnternet bulunca yerel mesajları sunucuya taşır.
///
/// PROJENİN ANA FİKRİ: Sadece kendi mesajlarımızı değil, mesh'ten aldığımız
/// HERKESİN mesajını (özellikle SOS'ları) yükleriz. Böylece ağdaki tek bir
/// telefonun internet bulması, internetsiz kalan herkesin SOS'unu kurtarma
/// ekibine ulaştırır. Aynı SOS'u başka bir telefon da yüklese sorun olmaz:
/// sunucu aynı id'yi ikinci kez kaydetmez (idempotent).
///
/// Ne zaman çalışır?
///  - internet bağlantısı geldiği an (connectivity_plus olayı)
///  - internet varken her [aralik]'ta bir (varsayılan 30 sn)
///  - Ayarlar'daki "Şimdi senkronize et" ile
///
/// Sunucuya ulaşılamazsa sessizce bir sonraki denemeyi bekler; asla hata
/// fırlatmaz, ekrana uyarı çıkarmaz (sadece Ayarlar'daki satırda görünür).
class SyncServisi extends ChangeNotifier {
  /// Emülatörden bilgisayardaki sunucuya: 10.0.2.2 = bilgisayarın localhost'u
  static const String varsayilanAdres = 'http://10.0.2.2:5080';

  /// Tek istekte gönderilecek en fazla mesaj
  static const int paketBoyutu = 200;

  /// Toplanma alanları bu sıklıktan fazla indirilmez (liste nadiren değişir)
  static const Duration alanYenilemeAraligi = Duration(minutes: 10);

  static const Duration _istekZamanAsimi = Duration(seconds: 10);

  final DatabaseHelper _db;
  final http.Client _http;
  final Duration aralik;
  final void Function(String) _log;

  // Bağlantı bilgisi dışarıdan verilebilir (testte sahte ağ durumu için)
  final Future<List<ConnectivityResult>> Function() _baglantiKontrol;
  final Stream<List<ConnectivityResult>> _baglantiDegisimi;

  SyncServisi({
    DatabaseHelper? db,
    http.Client? istemci,
    this.aralik = const Duration(seconds: 30),
    void Function(String)? log,
    Future<List<ConnectivityResult>> Function()? baglantiKontrol,
    Stream<List<ConnectivityResult>>? baglantiDegisimi,
  })  : _db = db ?? DatabaseHelper.instance,
        _http = istemci ?? http.Client(),
        _log = log ?? ((_) {}),
        _baglantiKontrol = baglantiKontrol ?? Connectivity().checkConnectivity,
        _baglantiDegisimi = baglantiDegisimi ?? Connectivity().onConnectivityChanged;

  // ---------------------------------------------------------------------------
  // Ekranın okuduğu durum
  // ---------------------------------------------------------------------------

  String adres = varsayilanAdres;

  /// Sunucuyla son başarılı senkronizasyon anı (hiç olmadıysa null)
  DateTime? sonSenkron;

  /// Bu oturumda sunucuya gönderilen toplam mesaj
  int gonderilenMesaj = 0;

  /// Telefonda henüz gönderilmemiş mesaj sayısı
  int bekleyenMesaj = 0;

  /// Son deneme başarısızsa kısa açıklama (başarılı olunca null)
  String? sonHata;

  bool calisiyor = false;

  /// Son indirilen toplanma alanları (internet yokken SQLite'tan gelir)
  List<ToplanmaAlani> toplanmaAlanlari = const [];

  /// Sunucuda banlı gönderen id'leri (Mesaj.gonderenId). Her senkronda indirilir,
  /// banlilar.json'a yazılır; internet yokken dosyadaki son liste geçerlidir.
  Set<String> banlilar = {};

  // ---------------------------------------------------------------------------

  String? _klasor; // api_adresi.txt'nin yazıldığı klasör
  ({String id, String ad}) Function()? _kimlik;
  String? _kayitliAd; // sunucuya en son bildirilen ad (değişince yeniden kayıt)
  DateTime? _sonAlanIndirme;
  Timer? _zamanlayici;
  StreamSubscription<List<ConnectivityResult>>? _abonelik;

  /// Uygulama açılışında bir kez çağrılır.
  /// [klasor]: adres dosyasının klasörü · [kimlik]: cihaz id'si ve takma ad
  Future<void> baslat({String? klasor, required ({String id, String ad}) Function() kimlik}) async {
    _klasor = klasor;
    _kimlik = kimlik;
    await _adresiYukle();
    await _banlilariYukle();
    try {
      toplanmaAlanlari = await _db.toplanmaAlanlari();
      bekleyenMesaj = await _db.senkronizeEdilmemisSayisi();
    } catch (e) {
      _log('Senkron: yerel veri okunamadı: $e');
    }
    notifyListeners();

    // İnternet geldiği an dene
    _abonelik = _baglantiDegisimi.listen((sonuc) {
      if (_internetVar(sonuc)) senkronizeEt();
    });
    // İnternet varken düzenli aralıklarla dene
    _zamanlayici = Timer.periodic(aralik, (_) => senkronizeEt());
    unawaited(senkronizeEt());
  }

  static bool _internetVar(List<ConnectivityResult> sonuc) =>
      sonuc.any((r) => r != ConnectivityResult.none);

  /// Bir senkronizasyon turu: kayıt → mesajları yükle → toplanma alanlarını
  /// indir → ban listesini indir.
  /// [elle]: kullanıcı butona bastı (alanları da hemen yeniler).
  Future<SyncSonucu> senkronizeEt({bool elle = false}) async {
    if (calisiyor) return SyncSonucu.zatenCalisiyor;
    calisiyor = true;
    notifyListeners();
    try {
      if (!_internetVar(await _baglantiKontrol())) return SyncSonucu.internetYok;

      await _kullaniciKaydet();
      final gonderilen = await _mesajlariGonder();
      await _toplanmaAlanlariniIndir(zorla: elle);
      await _banlilariIndir();

      sonSenkron = DateTime.now();
      gonderilenMesaj += gonderilen;
      if (gonderilen > 0 || sonHata != null) {
        _log('Senkron: $gonderilen mesaj sunucuya gönderildi ($adres)');
      }
      sonHata = null;
      return SyncSonucu.basarili;
    } catch (e) {
      // Sunucu kapalı, yanlış adres, zaman aşımı, 500... Hepsi aynı: sonra tekrar dene.
      final ilkHata = sonHata == null;
      sonHata = _hataMetni(e);
      if (ilkHata) _log('Senkron: sunucuya ulaşılamadı ($adres): $e');
      return SyncSonucu.sunucuyaUlasilamadi;
    } finally {
      try {
        bekleyenMesaj = await _db.senkronizeEdilmemisSayisi();
      } catch (_) {}
      calisiyor = false;
      notifyListeners();
    }
  }

  /// Gönderilmemiş tüm mesajları 200'lük paketler halinde yükler.
  Future<int> _mesajlariGonder() async {
    var toplam = 0;
    while (true) {
      final paket = await _db.senkronizeEdilmemisler(limit: paketBoyutu);
      if (paket.isEmpty) break;

      final govde = {
        'iletenCihazId': _kimlik?.call().id,
        'mesajlar': [
          // Telefondaki JSON + bu telefona kaç adımda geldiği (kendi mesajımda 0)
          for (final k in paket) {...k.mesaj.toJson(), 'adim': k.adim},
        ],
      };
      final cevap = await _istek('POST', '/api/mesajlar/toplu', govde);
      final sonuc = jsonDecode(cevap) as Map<String, dynamic>;

      // Sunucu 200 döndüyse hepsi işlendi (yeni, tekrar ya da banlı kişiden
      // gelip "engellendi" sayılanlar dahil); hepsi gönderildi işaretlenir,
      // yoksa engellenen mesajlar sonsuza dek tekrar gönderilirdi.
      await _db.senkronizeIsaretle([for (final k in paket) k.mesaj.id]);
      toplam += paket.length;
      if (sonuc['tekrar'] != null && sonuc['tekrar'] != 0) {
        _log('Senkron: ${sonuc['yeni']} yeni, ${sonuc['tekrar']} zaten sunucudaydı');
      }
      if (sonuc['engellendi'] != null && sonuc['engellendi'] != 0) {
        _log('Senkron: ${sonuc['engellendi']} mesaj banlı gönderenden, sunucu kaydetmedi');
      }
      if (paket.length < paketBoyutu) break;
    }
    return toplam;
  }

  /// Cihazı sunucuya kaydeder (oturumda bir kez, ad değişince yeniden)
  Future<void> _kullaniciKaydet() async {
    final kimlik = _kimlik?.call();
    if (kimlik == null || kimlik.id.isEmpty || kimlik.ad == _kayitliAd) return;
    await _istek('POST', '/api/kullanicilar', {'cihazId': kimlik.id, 'ad': kimlik.ad});
    _kayitliAd = kimlik.ad;
  }

  Future<void> _toplanmaAlanlariniIndir({required bool zorla}) async {
    final son = _sonAlanIndirme;
    if (!zorla && son != null && DateTime.now().difference(son) < alanYenilemeAraligi) return;

    final cevap = await _istek('GET', '/api/toplanma-alanlari');
    final alanlar = (jsonDecode(cevap) as List)
        .map((j) => ToplanmaAlani.fromJson(j as Map<String, dynamic>))
        .toList();
    await _db.toplanmaAlanlariniYaz(alanlar);
    toplanmaAlanlari = alanlar;
    _sonAlanIndirme = DateTime.now();
  }

  // ---------------------------------------------------------------------------
  // Ban listesi (GET /api/banlilar → ["gonderenId1", "gonderenId2", ...])
  // ---------------------------------------------------------------------------

  Future<void> _banlilariIndir() async {
    final String cevap;
    try {
      cevap = await _istek('GET', '/api/banlilar');
    } on HttpException catch (e) {
      // Eski sunucuda bu uç yok (404): senkron başarısız SAYILMAZ, eski liste kalır.
      // Diğer hatalar (500 vb.) her zamanki gibi yukarı gider.
      if (e.message == 'HTTP 404') return;
      rethrow;
    }
    final yeni = _banListesiniCoz(jsonDecode(cevap));
    if (setEquals(yeni, banlilar)) return; // değişiklik yok: dosyaya yazma

    banlilar = yeni;
    _log('Senkron: ban listesi güncellendi (${banlilar.length} kişi)');
    notifyListeners(); // main.dart listeyi MeshService'e aktarır
    final k = _klasor;
    if (k != null) {
      try {
        await File('$k/banlilar.json').writeAsString(jsonEncode(banlilar.toList()));
      } catch (e) {
        _log('Senkron: ban listesi kaydedilemedi: $e');
      }
    }
  }

  /// Açılışta son indirilen listeyi dosyadan okur (internet olmasa da geçerli)
  Future<void> _banlilariYukle() async {
    final k = _klasor;
    if (k == null) return;
    try {
      final dosya = File('$k/banlilar.json');
      if (await dosya.exists()) {
        banlilar = _banListesiniCoz(jsonDecode(await dosya.readAsString()));
      }
    } catch (e) {
      _log('Senkron: ban listesi dosyası okunamadı: $e');
    }
  }

  /// Beklenen biçim id dizisi: ["id1","id2"]. Sunucu nesne dizisi
  /// ([{"gonderenId":"id1"}]) ya da {"banlilar":[...]} dönerse onu da kabul et.
  static Set<String> _banListesiniCoz(Object? json) {
    final liste = json is Map ? json['banlilar'] : json;
    return {
      for (final e in liste as List) (e is Map ? e['gonderenId'] : e).toString(),
    };
  }

  /// HTTP isteği; 2xx değilse ya da 10 sn'de cevap gelmezse hata fırlatır.
  Future<String> _istek(String yontem, String yol, [Object? govde]) async {
    final uri = Uri.parse('$adres$yol');
    final basliklar = {'Content-Type': 'application/json; charset=utf-8'};
    final http.Response cevap = await (yontem == 'GET'
            ? _http.get(uri)
            : _http.post(uri, headers: basliklar, body: jsonEncode(govde)))
        .timeout(_istekZamanAsimi);
    if (cevap.statusCode < 200 || cevap.statusCode >= 300) {
      throw HttpException('HTTP ${cevap.statusCode}', uri: uri);
    }
    // Türkçe karakterler bozulmasın diye byte'lardan UTF-8 çöz
    return utf8.decode(cevap.bodyBytes);
  }

  static String _hataMetni(Object e) {
    if (e is TimeoutException) return 'zaman aşımı';
    if (e is HttpException) return e.message;
    return 'sunucuya ulaşılamadı';
  }

  // ---------------------------------------------------------------------------
  // API adresi (Ayarlar'dan değiştirilebilir, dosyada saklanır)
  // ---------------------------------------------------------------------------

  Future<void> adresDegistir(String yeni) async {
    yeni = yeni.trim();
    while (yeni.endsWith('/')) {
      yeni = yeni.substring(0, yeni.length - 1);
    }
    if (yeni.isEmpty) return;
    // "192.168.1.20:5080" yazıldıysa başına http:// ekle (yoksa Uri hatalı olur)
    if (!yeni.contains('://')) yeni = 'http://$yeni';
    // Düz HTTP'de port yazılmadıysa geliştirme sunucusunun portunu ekle
    // (http://192.168.1.20 → http://192.168.1.20:5080). HTTPS'e dokunma.
    final uri = Uri.tryParse(yeni);
    if (uri != null && uri.scheme == 'http' && uri.host.isNotEmpty && !uri.hasPort && uri.path.isEmpty) {
      yeni = '$yeni:5080';
    }
    if (yeni == adres) return;
    adres = yeni;
    sonHata = null;
    _sonAlanIndirme = null;
    _kayitliAd = null; // yeni sunucuya da kaydol
    notifyListeners();
    final k = _klasor;
    if (k != null) {
      try {
        await File('$k/api_adresi.txt').writeAsString(adres);
      } catch (e) {
        _log('Senkron: adres kaydedilemedi: $e');
      }
    }
    unawaited(senkronizeEt(elle: true));
  }

  Future<void> _adresiYukle() async {
    final k = _klasor;
    if (k == null) return;
    try {
      final dosya = File('$k/api_adresi.txt');
      if (await dosya.exists()) {
        final kayitli = (await dosya.readAsString()).trim();
        if (kayitli.isNotEmpty) adres = kayitli;
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _zamanlayici?.cancel();
    _abonelik?.cancel();
    _http.close();
    super.dispose();
  }
}
