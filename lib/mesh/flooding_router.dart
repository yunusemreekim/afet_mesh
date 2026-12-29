import 'dart:collection';

import '../data/mesaj.dart';

/// Gelen bir mesaj için verilen karar
enum Karar {
  yeni, // ilk kez görüldü: göster (ve TTL izin veriyorsa ilet)
  tekrar, // bu id daha önce görüldü: at
  kendiMesajim, // benim yazdığım mesaj geri döndü: at
  engellendi, // gönderen banlı ve mesaj normal MESAJ: gösterme, kaydetme, iletme
}

/// [FloodingRouter.gelenMesaj]'ın sonucu: ne yapılacağı ve kime iletileceği
class YonlendirmeSonucu {
  final Karar karar;

  /// İletilecek kopya (ttl - 1). İletilmeyecekse null.
  final Mesaj? iletilecek;

  /// İletilecek komşuların id'leri (mesajın geldiği komşu hariç)
  final List<String> hedefler;

  const YonlendirmeSonucu(this.karar, {this.iletilecek, this.hedefler = const []});

  /// Yeni mesajdı ama TTL bittiği için iletilmiyor
  bool get ttlBitti => karar == Karar.yeni && iletilecek == null;
}

/// Flooding (taşkın) yönlendirme algoritması.
///
/// Ağ ile ilgili hiçbir şey bilmez (Nearby, timer, ekran yok); sadece
/// "bu mesajı ne yapayım, kime ileteyim?" sorusunu cevaplar. Bu sayede:
///  - gerçek telefonda MeshService,
///  - emülatördeki her sahte cihaz (FakeTransport),
///  - birim testleri
/// AYNI kodu kullanır.
class FloodingRouter {
  /// Bu cihazın kalıcı kimliği (kendi mesajımı tanımak için)
  final String benimId;

  /// Hafızada tutulacak en fazla görülen-id sayısı
  final int kapasite;

  /// Daha önce görülen mesaj id'leri. LinkedHashSet ekleme sırasını korur;
  /// kapasite aşılınca EN ESKİ id silinir (küme sınırsız büyümez).
  final LinkedHashSet<String> _gorulenler = LinkedHashSet<String>();

  /// Sunucudan indirilen banlı gönderen id'leri (Mesaj.gonderenId).
  /// Banlı kişinin normal mesajları ağda yayılmaz; SOS'ları yine geçer.
  Set<String> banlilar = {};

  FloodingRouter({required this.benimId, this.kapasite = 1000});

  int get gorulenSayisi => _gorulenler.length;

  bool gorulduMu(String mesajId) => _gorulenler.contains(mesajId);

  /// Id'yi "görüldü" olarak kaydet; kapasite aşıldıysa en eskisini unut.
  void _kaydet(String mesajId) {
    _gorulenler.add(mesajId);
    if (_gorulenler.length > kapasite) {
      _gorulenler.remove(_gorulenler.first);
    }
  }

  /// Açılışta veritabanındaki son mesajların id'leriyle hafızayı doldurur
  /// (eskiden yeniye sıralı verin). Böylece uygulama yeniden başlayınca
  /// ağda hâlâ dolaşan eski bir mesaj "yeni" sanılıp tekrar gösterilmez.
  void gorulenleriYukle(Iterable<String> mesajIdleri) {
    for (final id in mesajIdleri) {
      _kaydet(id);
    }
  }

  /// Bu cihazda yazılan yeni mesaj: id'yi kaydet (geri dönerse tanıyalım)
  /// ve TÜM komşulara gönder. TTL azaltılmaz; ilk komşu tam TTL'i görür.
  List<String> kendiMesajim(Mesaj mesaj, Iterable<String> komsular) {
    _kaydet(mesaj.id);
    return komsular.toList();
  }

  /// Komşulardan biri ([geldigiKomsu]) bize bir mesaj iletti. Ne yapalım?
  YonlendirmeSonucu gelenMesaj(
    Mesaj mesaj,
    String geldigiKomsu,
    Iterable<String> komsular,
  ) {
    // 1) Benim yazdığım mesaj dolaşıp bana geri geldiyse gösterme, iletme.
    if (mesaj.gonderenId == benimId) {
      _kaydet(mesaj.id);
      return const YonlendirmeSonucu(Karar.kendiMesajim);
    }

    // 2) Bu mesajı daha önce gördüysem at. (Döngüleri bu satır kırar.)
    if (gorulduMu(mesaj.id)) {
      return const YonlendirmeSonucu(Karar.tekrar);
    }

    // 3) İlk kez görüyorum: kaydet.
    _kaydet(mesaj.id);

    // 4) Gönderen banlıysa normal MESAJ'ını at (gösterme, kaydetme, iletme).
    //    Id yukarıda "görüldü" kaydedildi; başka komşudan tekrar gelirse
    //    "tekrar" sayılır. SOS hayat kurtarabilir, GUVENDEYIM de o SOS'u kapatır
    //    (yoksa ekip kurtulmuş birini arar): ikisi banlı da olsa normal akışta devam eder.
    if (banlilar.contains(mesaj.gonderenId) && mesaj.tip == MesajTipi.MESAJ) {
      return const YonlendirmeSonucu(Karar.engellendi);
    }

    // 5) TTL bittiyse göster ama iletme.
    if (mesaj.ttl <= 0) {
      return const YonlendirmeSonucu(Karar.yeni);
    }

    // 6) TTL'i bir azaltıp geldiği komşu HARİÇ herkese ilet.
    final hedefler = komsular.where((k) => k != geldigiKomsu).toList();
    return YonlendirmeSonucu(
      Karar.yeni,
      iletilecek: mesaj.copyWith(ttl: mesaj.ttl - 1),
      hedefler: hedefler,
    );
  }
}
