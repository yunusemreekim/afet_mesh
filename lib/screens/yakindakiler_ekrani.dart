import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/konum.dart';
import '../data/sos_durumu.dart';
import '../data/toplanma_alani.dart';
import '../data/veritabani.dart' show CihazKaydi;
import 'bicim.dart';
import 'tema.dart';
import 'yenileyici.dart';

/// Üstte yardım bekleyenler (aktif SOS'lar), ortada en yakın toplanma
/// alanları, altta bağlı/yakın cihazlar.
class YakindakilerEkrani extends StatelessWidget {
  /// Sıralı SOS listesi (aktifler üstte, güvende olanlar altta)
  final List<SosDurumu> sosler;
  final Konum? benimKonumum;

  /// Şu an bağlı cihazların takma adları
  final List<String> baglilar;

  /// Daha önce görülen cihazlar (veritabanından)
  final List<CihazKaydi> gecmisCihazlar;

  /// Sunucudan son indirilen toplanma alanları (internetsizken de dolu)
  final List<ToplanmaAlani> toplanmaAlanlari;

  const YakindakilerEkrani({
    super.key,
    required this.sosler,
    required this.benimKonumum,
    required this.baglilar,
    required this.gecmisCihazlar,
    this.toplanmaAlanlari = const [],
  });

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    // Bağlı olmayan, daha önce görülmüş cihazlar
    final eskiler = gecmisCihazlar.where((c) => !baglilar.contains(c.ad)).toList();

    // "2 dk önce" ve "sinyal kesildi" güncel kalsın diye 15 sn'de bir yeniden çiz
    return ZamanlaYenile(
      aralik: const Duration(seconds: 15),
      builder: (context) {
        final ben = benimKonumum;
        // En yakın 3 alan; konumumuz bilinmiyorsa ilk 3'ü (uzaklıksız) göster
        final alanlar = ben == null
            ? toplanmaAlanlari.take(3).toList()
            : ToplanmaAlani.enYakinlar(toplanmaAlanlari, ben);

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            _Baslik('Yardım bekleyenler'),
            if (sosler.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  children: [
                    Icon(Icons.verified_user_outlined, size: 48, color: AnlamRenkleri.pasif(context)),
                    const SizedBox(height: 8),
                    Text(
                      'Yakında yardım bekleyen kimse yok.',
                      textAlign: TextAlign.center,
                      style: yazi.titleMedium?.copyWith(color: AnlamRenkleri.pasif(context)),
                    ),
                  ],
                ),
              )
            else
              // Sıra zaten doğru: aktifler (yeni → eski) en üstte; sinyali kesilenler
              // daha eski oldukları için onların altında; güvende olanlar en altta.
              for (final s in sosler) _SosKarti(s, ben),
            const SizedBox(height: 16),
            _Baslik('En yakın toplanma alanları'),
            if (alanlar.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Liste henüz indirilmedi. İnternet bulununca otomatik iner ve internetsizken de burada kalır.',
                  style: yazi.bodyLarge?.copyWith(color: AnlamRenkleri.pasif(context)),
                ),
              ),
            for (final a in alanlar) _AlanKarti(a, ben),
            const SizedBox(height: 16),
            _Baslik('Yakındaki cihazlar'),
            if (baglilar.isEmpty && eskiler.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'Henüz bağlanan cihaz yok.',
                  style: yazi.bodyLarge?.copyWith(color: AnlamRenkleri.pasif(context)),
                ),
              ),
            for (final ad in baglilar)
              _CihazSatiri(ad: ad, aciklama: 'bağlı', bagli: true),
            for (final c in eskiler)
              _CihazSatiri(ad: c.ad, aciklama: 'son görülme ${Bicim.gecenSure(c.sonGorulme.toLocal())}', bagli: false),
          ],
        );
      },
    );
  }
}

class _Baslik extends StatelessWidget {
  final String metin;
  const _Baslik(this.metin);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        metin,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Tek SOS kartı: isim, uzaklık, yön (+ok), pil, son güncelleme, adım.
/// Üç görünüm: aktif (kırmızı), sinyal kesildi (turuncu), güvende (gri).
class _SosKarti extends StatelessWidget {
  final SosDurumu s;
  final Konum? ben;
  const _SosKarti(this.s, this.ben);

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    final kesildi = s.sinyalKesildi();
    // Renk anlam taşır: kırmızı = yardım bekliyor, turuncu = haber alınamıyor, gri = güvende
    final vurgu = s.guvende
        ? AnlamRenkleri.pasif(context)
        : (kesildi ? AnlamRenkleri.uyari : AnlamRenkleri.sos);
    final zemin = s.guvende
        ? null
        : (kesildi ? AnlamRenkleri.uyariZemin(context) : AnlamRenkleri.sosZemin(context));

    final ayrinti = kesildi
        ? 'Sinyal kesildi · son konum ${Bicim.gecenSure(s.sonGuncelleme.toLocal())}'
        : [
            if (s.pil != null) 'pil %${s.pil}',
            Bicim.gecenSure(s.sonGuncelleme.toLocal()),
            '${s.adim} adım',
          ].join(' · ');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: zemin,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: vurgu.withValues(alpha: s.guvende ? 0.3 : 1), width: s.guvende ? 1 : 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            // Sol: isim ve ayrıntılar
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        s.guvende ? Icons.verified_user : (kesildi ? Icons.signal_cellular_off : Icons.sos),
                        color: vurgu,
                        size: 28,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          s.gonderenAd,
                          overflow: TextOverflow.ellipsis,
                          style: yazi.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: s.guvende ? vurgu : null),
                        ),
                      ),
                      if (s.guvende) ...[
                        const SizedBox(width: 8),
                        Text('güvende', style: yazi.labelLarge?.copyWith(color: vurgu)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    ayrinti,
                    style: kesildi
                        ? yazi.bodyMedium?.copyWith(color: vurgu, fontWeight: FontWeight.w700)
                        : yazi.bodyMedium?.copyWith(color: AnlamRenkleri.pasif(context)),
                  ),
                  // Sinyal kesilince pil/adım bilgisi alt satıra iner
                  if (kesildi && s.pil != null)
                    Text('pil %${s.pil} · ${s.adim} adım',
                        style: yazi.bodyMedium?.copyWith(color: AnlamRenkleri.pasif(context))),
                ],
              ),
            ),
            _UzaklikYon(hedef: s.konum, ben: ben, renk: vurgu, soluk: s.guvende),
          ],
        ),
      ),
    );
  }
}

/// Toplanma alanı satırı: ad, semt, uzaklık ve yön
class _AlanKarti extends StatelessWidget {
  final ToplanmaAlani alan;
  final Konum? ben;
  const _AlanKarti(this.alan, this.ben);

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    final renk = Theme.of(context).colorScheme.primary;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.flag_outlined, color: renk, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(alan.ad, style: yazi.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  if (alan.aciklama != null)
                    Text(alan.aciklama!, style: yazi.bodyMedium?.copyWith(color: AnlamRenkleri.pasif(context))),
                ],
              ),
            ),
            _UzaklikYon(hedef: alan.konum, ben: ben, renk: renk),
          ],
        ),
      ),
    );
  }
}

/// Sağdaki sütun: uzaklık büyük, altında kuzeye göre dönen ok ve yön harfleri
class _UzaklikYon extends StatelessWidget {
  final Konum? hedef;
  final Konum? ben;
  final Color renk;
  final bool soluk; // güvende olanlarda uzaklık da gri yazılır
  const _UzaklikYon({required this.hedef, required this.ben, required this.renk, this.soluk = false});

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    final h = hedef;
    final b = ben;
    final biliniyor = h != null && b != null;
    final yon = biliniyor ? Bicim.yonDerece(b, h) : null;

    return SizedBox(
      width: 96,
      child: Column(
        children: [
          Text(
            h == null ? 'konum yok' : (b == null ? '?' : Bicim.mesafe(b.mesafe(h))),
            textAlign: TextAlign.center,
            style: (biliniyor ? yazi.titleLarge : yazi.bodyMedium)
                ?.copyWith(fontWeight: FontWeight.w800, color: soluk ? renk : null),
          ),
          if (yon != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Ok kuzeye göre döner (telefonun pusulası kullanılmıyor)
                Transform.rotate(
                  angle: yon * pi / 180,
                  child: Icon(Icons.navigation, color: renk, size: 26),
                ),
                const SizedBox(width: 4),
                Text(Bicim.yonAdi(yon), style: yazi.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
        ],
      ),
    );
  }
}

class _CihazSatiri extends StatelessWidget {
  final String ad;
  final String aciklama;
  final bool bagli;
  const _CihazSatiri({required this.ad, required this.aciklama, required this.bagli});

  @override
  Widget build(BuildContext context) {
    final renk = bagli ? AnlamRenkleri.guvende : AnlamRenkleri.pasif(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(Icons.smartphone, color: renk),
      title: Text(ad, style: const TextStyle(fontSize: 18)),
      subtitle: Text(aciklama),
      trailing: Icon(Icons.circle, size: 12, color: renk),
    );
  }
}
