import 'konum.dart';
import 'mesaj.dart';
import 'mesaj_kaydi.dart';

/// Bir SOS olayının özeti: "Aktif SOS'lar" listesinde TEK satır.
///
/// Aynı olay_id'yi taşıyan bütün SOS tekrarları ve GUVENDEYIM mesajı bu tek
/// nesnede birleşir; satır her zaman en güncel konumu/pili gösterir.
class SosDurumu {
  final String olayId;
  final String gonderenId;
  final String gonderenAd;
  final Konum? konum; // en son bilinen konum (hiç gelmediyse null)
  final int? pil; // en son bilinen pil yüzdesi
  final DateTime sonGuncelleme; // en yeni SOS/GUVENDEYIM mesajının zamanı (UTC)
  final int adim; // en yeni mesaj kaç adımdan geldi
  final bool guvende; // GUVENDEYIM geldi mi
  final int tekrarSayisi; // bu olaya ait kaç mesaj alındı

  const SosDurumu({
    required this.olayId,
    required this.gonderenId,
    required this.gonderenAd,
    required this.konum,
    required this.pil,
    required this.sonGuncelleme,
    required this.adim,
    required this.guvende,
    required this.tekrarSayisi,
  });

  /// SOS telefonu 60 sn'de bir yeni konum yollar. Bu kadar süre hiç
  /// güncelleme gelmediyse telefon kapanmış / ağdan kopmuş olabilir.
  static const Duration sinyalKesilmeSuresi = Duration(minutes: 5);

  /// Aktif (güvende değil) ama [sinyalKesilmeSuresi]'dir haber alınamayan SOS.
  /// Listeden silinmez: son bilinen konum kurtarma için hâlâ değerli.
  bool sinyalKesildi([DateTime? simdi]) =>
      !guvende && (simdi ?? DateTime.now()).toUtc().difference(sonGuncelleme) > sinyalKesilmeSuresi;

  /// SOS ya da GUVENDEYIM mi? (Sadece bunlar listeye girer.)
  static bool ilgiliMi(Mesaj m) =>
      m.tip == MesajTipi.SOS || m.tip == MesajTipi.GUVENDEYIM;

  /// Olay kimliği: olayId yoksa (eski sürüm paketi) mesajın kendi id'si
  static String olayKimligi(Mesaj m) => m.olayId ?? m.id;

  /// Mevcut özete ([mevcut], ilk mesajda null) yeni bir kaydı katar.
  ///
  /// Mesajlar ağda farklı yollardan gelip sıra karışabilir; bu yüzden
  /// "en güncel" kararını mesajın YAZILDIĞI zamana (mesaj.zaman) göre veririz.
  static SosDurumu birlestir(SosDurumu? mevcut, MesajKaydi kayit) {
    final m = kayit.mesaj;
    final konum = (m.enlem != null && m.boylam != null) ? Konum(m.enlem!, m.boylam!) : null;

    if (mevcut == null) {
      return SosDurumu(
        olayId: olayKimligi(m),
        gonderenId: m.gonderenId,
        gonderenAd: m.gonderenAd,
        konum: konum,
        pil: m.pil,
        sonGuncelleme: m.zaman,
        adim: kayit.adim,
        guvende: m.tip == MesajTipi.GUVENDEYIM,
        tekrarSayisi: 1,
      );
    }

    // Bu mesaj elimizdekinden daha yeni mi yazılmış?
    final dahaYeni = m.zaman.isAfter(mevcut.sonGuncelleme);
    return SosDurumu(
      olayId: mevcut.olayId,
      gonderenId: mevcut.gonderenId,
      gonderenAd: mevcut.gonderenAd,
      // Yeni mesajda konum yoksa (GPS alınamadı) eski konumu koru
      konum: (dahaYeni && konum != null) ? konum : (mevcut.konum ?? konum),
      pil: (dahaYeni && m.pil != null) ? m.pil : (mevcut.pil ?? m.pil),
      sonGuncelleme: dahaYeni ? m.zaman : mevcut.sonGuncelleme,
      adim: dahaYeni ? kayit.adim : mevcut.adim,
      // Bir kez "güvende" olan olay öyle kalır: GUVENDEYIM'den sonra geç gelen
      // eski bir SOS tekrarı onu tekrar aktif yapmaz.
      guvende: mevcut.guvende || m.tip == MesajTipi.GUVENDEYIM,
      tekrarSayisi: mevcut.tekrarSayisi + 1,
    );
  }

  /// Kayıt listesinden SOS özetlerini çıkarır (kendi SOS'larım hariç).
  static Map<String, SosDurumu> listeOlustur(Iterable<MesajKaydi> kayitlar) {
    final sonuc = <String, SosDurumu>{};
    for (final k in kayitlar) {
      if (k.benden || !ilgiliMi(k.mesaj)) continue;
      final id = olayKimligi(k.mesaj);
      sonuc[id] = birlestir(sonuc[id], k);
    }
    return sonuc;
  }

  /// Ekran sırası: aktifler üstte (en yeni önce), güvende olanlar en altta.
  static List<SosDurumu> sirala(Iterable<SosDurumu> sosler) {
    final liste = sosler.toList();
    liste.sort((a, b) {
      if (a.guvende != b.guvende) return a.guvende ? 1 : -1;
      return b.sonGuncelleme.compareTo(a.sonGuncelleme);
    });
    return liste;
  }
}
