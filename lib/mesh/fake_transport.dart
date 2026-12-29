import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../data/konum.dart';
import '../data/mesaj.dart';
import 'flooding_router.dart';
import 'mesh_transport.dart';

/// Sahte ağın şekli
enum SahteTopoloji {
  /// Ben — Ali — Ayşe — Mehmet — Zeynep
  zincir('Zincir', 'Ben — Ali — Ayşe — Mehmet — Zeynep'),

  /// Zincir + Ali–Mehmet bağlantısı: Ali, Ayşe, Mehmet üçgen oluşturur
  dongulu('Döngülü', 'Ben — Ali — Ayşe — Mehmet — Zeynep, ayrıca Ali — Mehmet (üçgen)');

  final String ad;
  final String aciklama;
  const SahteTopoloji(this.ad, this.aciklama);
}

/// Emülatörde test için sahte mesh ağı.
///
/// İçinde 4 sanal telefon (Ali, Ayşe, Mehmet, Zeynep) vardır. Uygulama ("Ben")
/// sadece Ali'ye doğrudan bağlıdır, diğerlerini göremez. Her sanal telefonun
/// KENDİ [FloodingRouter]'ı vardır; yani gerçek uygulamadaki algoritmanın
/// aynısını çalıştırırlar. Mesajlar sanal telefonlar arasında küçük gecikmelerle
/// adım adım ilerler, böylece log'da yayılma izlenebilir.
class FakeTransport extends MeshTransport {
  /// Ağ içinde uygulamanın kendisini temsil eden düğüm
  static const String ben = 'ben';

  /// Sanal telefonlar: id -> takma ad
  static const Map<String, String> sahteCihazlar = {
    'sahte-ali': 'Ali',
    'sahte-ayse': 'Ayşe',
    'sahte-mehmet': 'Mehmet',
    'sahte-zeynep': 'Zeynep',
  };

  /// Kendiliğinden mesaj atabilecek "uzak" cihazlar (Ali hariç)
  static const List<String> _uzakCihazlar = ['sahte-ayse', 'sahte-mehmet', 'sahte-zeynep'];

  static const List<String> _hazirMesajlar = [
    'Buradayım, iyiyim',
    'Su ihtiyacımız var',
    'Ana yol kapalı',
    'Toplanma alanına gidiyorum',
    'Yanımda yaralı var, yardım lazım',
    'Okulun bahçesindeyiz',
  ];

  /// Sanal telefonların bana göre yeri: (uzaklık metre, yön derece).
  /// Hepsi 50-800 m aralığında.
  static const Map<String, (double, double)> _yerler = {
    'sahte-ali': (120, 40),
    'sahte-ayse': (310, 130),
    'sahte-mehmet': (560, 220),
    'sahte-zeynep': (780, 300),
  };

  /// Benim konumum bilinmiyorsa sahte cihazlar bu noktanın etrafına konur
  /// (Android emülatörünün varsayılan konumu).
  static const Konum varsayilanMerkez = Konum(37.4220, -122.0841);

  final SahteTopoloji topoloji;

  /// Uygulamanın (benim) güncel konumu; sahte cihazlar bunun etrafında durur
  final Konum? Function() _merkez;

  /// Sahte SOS'ların tekrar aralığı (gerçek uygulamadaki gibi 60 sn; testte kısa)
  final Duration sosAraligi;

  /// Ben–Ali bağlantısı ara sıra kopsun mu?
  final bool rastgeleKopma;

  /// Uzak cihazlar 10-15 sn'de bir kendiliğinden mesaj atsın mı?
  final bool otomatikMesaj;

  /// Bir adımın (telefondan telefona) süresi. Testte kısaltılır.
  final Duration Function() _gecikme;

  FakeTransport({
    this.topoloji = SahteTopoloji.zincir,
    this.rastgeleKopma = false,
    this.otomatikMesaj = true,
    this.sosAraligi = const Duration(seconds: 60),
    Konum? Function()? merkez,
    Duration Function()? gecikme,
  })  : _gecikme = gecikme ?? _varsayilanGecikme,
        _merkez = merkez ?? (() => null);

  static final Random _rastgele = Random();

  /// Varsayılan: her adım 300-700 ms sürer (log'da yayılma görünsün)
  static Duration _varsayilanGecikme() => Duration(milliseconds: 300 + _rastgele.nextInt(400));

  bool _calisiyor = false;

  /// Her sanal telefonun kendi flooding algoritması
  final Map<String, FloodingRouter> _routerlar = {};

  /// Banlı gönderenler: sanal telefonlar da aynı listeyi kullanır
  /// (gerçekte her telefon listeyi kendi senkronunda indirir).
  Set<String> _banlilar = {};

  Set<String> get banlilar => _banlilar;

  /// Yeni ban listesini tüm sanal telefonların router'larına aktarır.
  set banlilar(Set<String> liste) {
    _banlilar = liste;
    for (final r in _routerlar.values) {
      r.banlilar = liste;
    }
  }

  /// Ağdaki bağlantılar: düğüm -> komşuları ("ben" dahil)
  final Map<String, Set<String>> _komsular = {};

  /// Ben'in şu an AKTİF bağlantıları (uygulamanın gördüğü bağlı cihazlar)
  final Set<String> _benimBaglantilarim = {};

  final List<Timer> _zamanlayicilar = [];
  Timer? _kopmaZamanlayici;

  /// Sahte cihazların süren SOS olayları: cihazId -> (olayId, tekrar zamanlayıcısı)
  final Map<String, (String, Timer)> _sosOlaylari = {};

  /// Sahte pil seviyeleri (her SOS tekrarında biraz azalır)
  final Map<String, int> _piller = {};

  @override
  String get ad => 'Sahte (${topoloji.ad})';

  @override
  bool get izinGerektirir => false;

  // ---------------------------------------------------------------------------
  // Başlat / Durdur
  // ---------------------------------------------------------------------------

  @override
  Future<bool> baslat(String takmaAd) async {
    if (_calisiyor) return true;
    _calisiyor = true;
    _agiKur();
    _log('[SAHTE] Ağ kuruldu (${topoloji.ad}): ${topoloji.aciklama}');

    // Ben'in komşuları (sadece Ali) kısa bir süre sonra "bağlanır"
    for (final komsu in _komsular[ben]!) {
      _sonra(_gecikme() * 3, () => _benBaglan(komsu));
    }

    if (otomatikMesaj) _otomatikMesajZamanla();

    if (rastgeleKopma) {
      // Her 8 sn'de %30 ihtimalle Ben–Ali bağlantısını kopar / geri bağla
      _kopmaZamanlayici = Timer.periodic(const Duration(seconds: 8), (_) {
        if (_rastgele.nextDouble() > 0.3) return;
        for (final komsu in _komsular[ben]!) {
          _benimBaglantilarim.contains(komsu) ? _benKopar(komsu) : _benBaglan(komsu);
        }
      });
    }
    return true;
  }

  @override
  Future<void> durdur() async {
    if (!_calisiyor) return;
    _calisiyor = false;
    _kopmaZamanlayici?.cancel();
    _kopmaZamanlayici = null;
    for (final sos in _sosOlaylari.values) {
      sos.$2.cancel();
    }
    _sosOlaylari.clear();
    for (final t in _zamanlayicilar) {
      t.cancel();
    }
    _zamanlayicilar.clear();
    _benimBaglantilarim.clear();
    _log('[SAHTE] Durdu');
  }

  /// Topolojiye göre düğümleri ve bağlantıları oluşturur.
  /// Her başlatmada sanal telefonların hafızası (görülen id'ler) sıfırlanır.
  void _agiKur() {
    _routerlar.clear();
    _komsular.clear();
    for (final id in sahteCihazlar.keys) {
      _routerlar[id] = FloodingRouter(benimId: _cihazKimligi(id))..banlilar = _banlilar;
    }

    final kenarlar = <List<String>>[
      [ben, 'sahte-ali'],
      ['sahte-ali', 'sahte-ayse'],
      ['sahte-ayse', 'sahte-mehmet'],
      ['sahte-mehmet', 'sahte-zeynep'],
      // Döngülü: Ali–Mehmet eklenince Ali, Ayşe, Mehmet üçgen olur
      if (topoloji == SahteTopoloji.dongulu) ['sahte-ali', 'sahte-mehmet'],
    ];
    for (final k in kenarlar) {
      _komsular.putIfAbsent(k[0], () => {}).add(k[1]);
      _komsular.putIfAbsent(k[1], () => {}).add(k[0]);
    }
  }

  // ---------------------------------------------------------------------------
  // Uygulama -> ağ
  // ---------------------------------------------------------------------------

  /// Uygulama doğrudan komşusuna (Ali) bir paket gönderdi.
  @override
  Future<void> gonder(String id, Uint8List veri) async {
    if (!_benimBaglantilarim.contains(id)) {
      throw StateError('Sahte cihaz bağlı değil: $id');
    }
    _ilet(kimden: ben, kime: id, veri: veri);
  }

  /// Demo/test için: bir sanal telefon kendiliğinden yeni mesaj yazar.
  void sahteMesajGonder(String cihazId, String icerik) {
    if (!_calisiyor) return;
    _sahteYay(cihazId, Mesaj.yeni(
      tip: MesajTipi.MESAJ,
      gonderenId: _cihazKimligi(cihazId),
      gonderenAd: sahteCihazlar[cihazId]!,
      icerik: icerik,
    ));
  }

  /// Demo: sanal telefon SOS başlatır; [sosAraligi]'nda bir güncel konum ve
  /// pille tekrar eder. Her tekrar YENİ id, AYNI olayId taşır.
  void sahteSosBaslat(String cihazId) {
    if (!_calisiyor || _sosOlaylari.containsKey(cihazId)) return;
    final olayId = 'sahte-olay-${DateTime.now().microsecondsSinceEpoch}';
    _sahteSosYay(cihazId, olayId);
    final t = Timer.periodic(sosAraligi, (_) {
      if (_calisiyor) _sahteSosYay(cihazId, olayId);
    });
    _sosOlaylari[cihazId] = (olayId, t);
  }

  /// Demo: sanal telefon "güvendeyim" der: SOS tekrarı durur, aynı olayId ile
  /// GUVENDEYIM yayılır.
  void sahteGuvende(String cihazId) {
    final sos = _sosOlaylari.remove(cihazId);
    if (!_calisiyor || sos == null) return;
    sos.$2.cancel();
    final konum = _sahteKonum(cihazId);
    _sahteYay(cihazId, Mesaj.yeni(
      tip: MesajTipi.GUVENDEYIM,
      gonderenId: _cihazKimligi(cihazId),
      gonderenAd: sahteCihazlar[cihazId]!,
      icerik: 'Güvendeyim',
      enlem: konum.enlem,
      boylam: konum.boylam,
      pil: _piller[cihazId],
      olayId: sos.$1,
    ));
  }

  bool sahteSosAktifMi(String cihazId) => _sosOlaylari.containsKey(cihazId);

  void _sahteSosYay(String cihazId, String olayId) {
    // Pil her tekrarda 1-2 puan düşsün (gerçekçi görünsün)
    final pil = (_piller[cihazId] ?? 64) - _rastgele.nextInt(2) - 1;
    _piller[cihazId] = pil.clamp(1, 100);
    final konum = _sahteKonum(cihazId);
    _sahteYay(cihazId, Mesaj.yeni(
      tip: MesajTipi.SOS,
      gonderenId: _cihazKimligi(cihazId),
      gonderenAd: sahteCihazlar[cihazId]!,
      icerik: 'SOS! Yardım lazım',
      enlem: konum.enlem,
      boylam: konum.boylam,
      pil: _piller[cihazId],
      olayId: olayId,
    ));
  }

  /// Sanal telefonun konumu: benim konumuma göre sabit uzaklık/yön, üstüne
  /// birkaç metrelik rastgele oynama (konum güncellemesi görünsün diye).
  Konum _sahteKonum(String cihazId) {
    final (uzaklik, yon) = _yerler[cihazId]!;
    final merkez = _merkez() ?? varsayilanMerkez;
    return merkez.kaydir(uzaklik + _rastgele.nextInt(20) - 10, yon + _rastgele.nextInt(6) - 3);
  }

  /// Sanal telefonun yazdığı mesajı (gerçek uygulamadaki gibi) kendi
  /// hafızasına kaydedip tüm komşularına gönderir.
  void _sahteYay(String cihazId, Mesaj mesaj) {
    final ad = sahteCihazlar[cihazId]!;
    final hedefler = _routerlar[cihazId]!.kendiMesajim(mesaj, _aktifKomsular(cihazId));
    final olay = mesaj.olayId == null ? '' : ' olay=${mesaj.olayId!.substring(mesaj.olayId!.length - 6)}';
    _log('[$ad] YENİ ${mesaj.tip.name} "${mesaj.icerik}" [${mesaj.kisaId}]$olay → ${hedefler.length} komşu');
    final bytes = mesaj.toBytes();
    for (final h in hedefler) {
      _ilet(kimden: cihazId, kime: h, veri: bytes);
    }
  }

  // ---------------------------------------------------------------------------
  // Ağ içi taşıma
  // ---------------------------------------------------------------------------

  /// Bir paketi bir düğümden komşusuna, bir adım gecikmesiyle taşır.
  void _ilet({required String kimden, required String kime, required Uint8List veri}) {
    _sonra(_gecikme(), () {
      if (kime == ben) {
        // Paket uygulamaya ulaştı (bağlantı bu arada koptuysa ulaşmaz)
        if (_benimBaglantilarim.contains(kimden)) onVeriGeldi?.call(kimden, veri);
      } else {
        _sanalTelefonAldi(kime, kimden, veri);
      }
    });
  }

  /// Bir sanal telefon paket aldı: gerçek uygulamayla AYNI kararı verir.
  void _sanalTelefonAldi(String cihazId, String kimden, Uint8List veri) {
    final ad = sahteCihazlar[cihazId]!;
    final Mesaj mesaj;
    try {
      mesaj = Mesaj.fromBytes(veri);
    } on FormatException catch (e) {
      _log('[$ad] HATA bozuk paket, atıldı: ${e.message}');
      return;
    }

    final kimdenAd = kimden == ben ? 'Ben' : sahteCihazlar[kimden]!;
    final sonuc = _routerlar[cihazId]!.gelenMesaj(mesaj, kimden, _aktifKomsular(cihazId));
    final etiket = '"${mesaj.icerik}" [${mesaj.kisaId}]';

    switch (sonuc.karar) {
      case Karar.kendiMesajim:
        _log('[$ad] KENDİ MESAJIM GERİ GELDİ (kimden: $kimdenAd), ATILDI $etiket');
      case Karar.tekrar:
        _log('[$ad] TEKRAR, ATILDI (kimden: $kimdenAd) $etiket');
      case Karar.engellendi:
        _log('[$ad] BANLI GÖNDEREN, ATILDI (${mesaj.gonderenAd}, kimden: $kimdenAd) $etiket');
      case Karar.yeni:
        _log('[$ad] ALINDI (${mesaj.adimSayisi} adım, kimden: $kimdenAd) $etiket');
        final kopya = sonuc.iletilecek;
        if (kopya == null) {
          _log('[$ad] TTL BİTTİ, iletilmedi $etiket');
          return;
        }
        if (sonuc.hedefler.isNotEmpty) {
          final adlar = sonuc.hedefler.map((h) => h == ben ? 'Ben' : sahteCihazlar[h]).join(', ');
          _log('[$ad] İLETİLDİ (${sonuc.hedefler.length} cihaza: $adlar)');
        }
        final bytes = kopya.toBytes();
        for (final h in sonuc.hedefler) {
          _ilet(kimden: cihazId, kime: h, veri: bytes);
        }
    }
  }

  /// Bir düğümün şu an ulaşabildiği komşular. Ben–Ali bağlantısı kopuksa
  /// Ali, Ben'i komşu saymaz.
  Iterable<String> _aktifKomsular(String cihazId) {
    return (_komsular[cihazId] ?? const <String>{})
        .where((k) => k != ben || _benimBaglantilarim.contains(cihazId));
  }

  // ---------------------------------------------------------------------------
  // Ben'in bağlantıları ve zamanlayıcılar
  // ---------------------------------------------------------------------------

  void _benBaglan(String komsu) {
    if (!_calisiyor || !_benimBaglantilarim.add(komsu)) return;
    final ad = sahteCihazlar[komsu]!;
    _log('[SAHTE] Bulundu ve bağlantı isteği: $ad');
    _log('BAĞLANDI: $ad');
    onBaglandi?.call(komsu, ad);
  }

  void _benKopar(String komsu) {
    if (!_benimBaglantilarim.remove(komsu)) return;
    _log('KOPTU: ${sahteCihazlar[komsu]}');
    onKoptu?.call(komsu);
  }

  /// 10-15 sn sonra uzak bir cihazdan kısa bir mesaj, sonra tekrar zamanla
  void _otomatikMesajZamanla() {
    _sonra(Duration(milliseconds: 10000 + _rastgele.nextInt(5000)), () {
      final cihaz = _uzakCihazlar[_rastgele.nextInt(_uzakCihazlar.length)];
      final metin = _hazirMesajlar[_rastgele.nextInt(_hazirMesajlar.length)];
      sahteMesajGonder(cihaz, metin);
      _otomatikMesajZamanla();
    });
  }

  /// Sanal telefonun kalıcı kimliği (Mesaj.gonderenId)
  static String _cihazKimligi(String cihazId) => '$cihazId-kimlik';

  /// İptal edilebilir gecikmeli işlem (durdurunca hepsi iptal edilir)
  void _sonra(Duration sure, void Function() islem) {
    late final Timer t;
    t = Timer(sure, () {
      _zamanlayicilar.remove(t);
      if (_calisiyor) islem();
    });
    _zamanlayicilar.add(t);
  }

  void _log(String metin) => onLog?.call(metin);
}
