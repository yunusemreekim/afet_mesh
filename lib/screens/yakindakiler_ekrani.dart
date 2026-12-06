import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/konum.dart';
import '../data/sos_durumu.dart';
import '../data/veritabani.dart' show CihazKaydi;
import 'bicim.dart';
import 'tema.dart';
import 'yenileyici.dart';

/// Üstte yardım bekleyenler (aktif SOS'lar), altta bağlı/yakın cihazlar.
class YakindakilerEkrani extends StatelessWidget {
  /// Sıralı SOS listesi (aktifler üstte, güvende olanlar altta)
  final List<SosDurumu> sosler;
  final Konum? benimKonumum;

  /// Şu an bağlı cihazların takma adları
  final List<String> baglilar;

  /// Daha önce görülen cihazlar (veritabanından)
  final List<CihazKaydi> gecmisCihazlar;

  const YakindakilerEkrani({
    super.key,
    required this.sosler,
    required this.benimKonumum,
    required this.baglilar,
    required this.gecmisCihazlar,
  });

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    // Bağlı olmayan, daha önce görülmüş cihazlar
    final eskiler = gecmisCihazlar.where((c) => !baglilar.contains(c.ad)).toList();

    // "2 dk önce" metinleri güncel kalsın diye 15 sn'de bir yeniden çiz
    return ZamanlaYenile(
      aralik: const Duration(seconds: 15),
      builder: (context) => ListView(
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
            for (final s in sosler) _SosKarti(s, benimKonumum),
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
      ),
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

/// Tek SOS kartı: isim, uzaklık, yön (+ok), pil, son güncelleme, adım
class _SosKarti extends StatelessWidget {
  final SosDurumu s;
  final Konum? ben;
  const _SosKarti(this.s, this.ben);

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    // Güvende olanlar gri: renk sadece aktif SOS'ta
    final vurgu = s.guvende ? AnlamRenkleri.pasif(context) : AnlamRenkleri.sos;

    // Uzaklık ve yön (ikimizin de konumu biliniyorsa)
    final konum = s.konum;
    final biliniyor = konum != null && ben != null;
    final yon = biliniyor ? Bicim.yonDerece(ben!, konum) : null;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: s.guvende ? null : AnlamRenkleri.sosZemin(context),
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
                      Icon(s.guvende ? Icons.verified_user : Icons.sos, color: vurgu, size: 28),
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
                    [
                      if (s.pil != null) 'pil %${s.pil}',
                      Bicim.gecenSure(s.sonGuncelleme.toLocal()),
                      '${s.adim} adım',
                    ].join(' · '),
                    style: yazi.bodyMedium?.copyWith(color: AnlamRenkleri.pasif(context)),
                  ),
                ],
              ),
            ),
            // Sağ: uzaklık büyük, altında yön oku ve harfleri
            SizedBox(
              width: 96,
              child: Column(
                children: [
                  Text(
                    konum == null ? 'konum yok' : (ben == null ? '?' : Bicim.mesafe(ben!.mesafe(konum))),
                    textAlign: TextAlign.center,
                    style: (konum == null || ben == null ? yazi.bodyMedium : yazi.titleLarge)
                        ?.copyWith(fontWeight: FontWeight.w800, color: s.guvende ? vurgu : null),
                  ),
                  if (yon != null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Ok kuzeye göre döner (telefonun pusulası kullanılmıyor)
                        Transform.rotate(
                          angle: yon * pi / 180,
                          child: Icon(Icons.navigation, color: vurgu, size: 26),
                        ),
                        const SizedBox(width: 4),
                        Text(Bicim.yonAdi(yon), style: yazi.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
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
