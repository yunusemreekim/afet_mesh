import 'package:material_ui/material_ui.dart';

import '../data/mesaj.dart';
import '../data/mesaj_kaydi.dart';
import '../mesh/mesh_service.dart' show saatMetni;
import 'tema.dart';

/// Sohbet ekranı: kendi mesajlarım sağda, diğerleri solda.
/// SOS/GUVENDEYIM mesajları balon değil, tek satırlık renkli olay kartıdır.
/// Metin kutusu ekranın altına sabittir; listedeki hiçbir şey onu oynatmaz.
class MesajlarEkrani extends StatefulWidget {
  final List<MesajKaydi> mesajlar;
  final int bagliSayisi;

  /// Mesajı gönderir; başarılıysa true (kutu temizlenir)
  final Future<bool> Function(String metin) onGonder;

  const MesajlarEkrani({
    super.key,
    required this.mesajlar,
    required this.bagliSayisi,
    required this.onGonder,
  });

  @override
  State<MesajlarEkrani> createState() => _MesajlarEkraniState();
}

class _MesajlarEkraniState extends State<MesajlarEkrani> {
  final TextEditingController _kutu = TextEditingController();

  @override
  void dispose() {
    _kutu.dispose();
    super.dispose();
  }

  Future<void> _gonder() async {
    final metin = _kutu.text.trim();
    if (metin.isEmpty) return;
    if (widget.bagliSayisi == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Şu an bağlı kimse yok. Biri bağlanınca tekrar deneyin.')),
      );
      return;
    }
    if (await widget.onGonder(metin)) _kutu.clear();
  }

  /// Ekranda gösterilecek satırlar: aynı olayın SOS tekrarları (60 sn'de bir)
  /// sohbeti doldurmasın diye her olaydan sadece İLK SOS gösterilir.
  /// Güncel konum Yakındakiler ekranındadır.
  List<MesajKaydi> _gosterilecekler() {
    final gorulenOlaylar = <String>{};
    final sonuc = <MesajKaydi>[];
    for (final k in widget.mesajlar) {
      final m = k.mesaj;
      if (m.tip == MesajTipi.SOS && !gorulenOlaylar.add('${m.gonderenId}|${m.olayId ?? m.id}')) {
        continue;
      }
      sonuc.add(k);
    }
    return sonuc;
  }

  @override
  Widget build(BuildContext context) {
    final satirlar = _gosterilecekler();
    return Column(
      children: [
        Expanded(
          child: satirlar.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      'Henüz mesaj yok.\nYazdığın mesaj yakındaki telefonlar üzerinden yayılır.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: AnlamRenkleri.pasif(context)),
                    ),
                  ),
                )
              : ListView.builder(
                  // reverse: en yeni mesaj en altta, liste kendiliğinden altta kalır
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  itemCount: satirlar.length,
                  itemBuilder: (context, i) {
                    final k = satirlar[satirlar.length - 1 - i];
                    return k.mesaj.tip == MesajTipi.MESAJ ? _Balon(k) : _OlayKarti(k);
                  },
                ),
        ),
        _girisCubugu(context),
      ],
    );
  }

  /// Alttaki sabit metin kutusu + gönder butonu
  Widget _girisCubugu(BuildContext context) {
    final renkler = Theme.of(context).colorScheme;
    return Material(
      color: renkler.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _kutu,
                  maxLength: 500, // Nearby paketleri küçük olmalı
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _gonder(),
                  style: const TextStyle(fontSize: 18),
                  decoration: InputDecoration(
                    hintText: widget.bagliSayisi == 0 ? 'Mesaj (şu an kimse bağlı değil)' : 'Mesaj yaz…',
                    counterText: '',
                    filled: true,
                    fillColor: renkler.surfaceContainerHighest,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(28),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Gönder',
                iconSize: 28,
                constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
                onPressed: _gonder,
                icon: const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Normal mesaj balonu
class _Balon extends StatelessWidget {
  final MesajKaydi k;
  const _Balon(this.k);

  @override
  Widget build(BuildContext context) {
    final renkler = Theme.of(context).colorScheme;
    final yazi = Theme.of(context).textTheme;
    final gri = yazi.bodySmall?.copyWith(color: AnlamRenkleri.pasif(context));
    final saat = saatMetni(k.mesaj.zaman.toLocal());
    final nasil = k.benden
        ? saat
        : '$saat · ${k.adim <= 1 ? 'doğrudan' : '${k.adim} adım · ${k.uzerinden} üzerinden'}';

    return Align(
      alignment: k.benden ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
        child: Container(
          key: ValueKey('balon-${k.mesaj.id}'),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          decoration: BoxDecoration(
            color: k.benden ? renkler.primaryContainer : renkler.surfaceContainerHighest,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(20),
              topRight: const Radius.circular(20),
              bottomLeft: Radius.circular(k.benden ? 20 : 4),
              bottomRight: Radius.circular(k.benden ? 4 : 20),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!k.benden)
                Text(k.mesaj.gonderenAd, style: yazi.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
              Text(
                k.mesaj.icerik,
                style: yazi.bodyLarge?.copyWith(
                  color: k.benden ? renkler.onPrimaryContainer : renkler.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              Text(nasil, style: gri),
            ],
          ),
        ),
      ),
    );
  }
}

/// SOS / GUVENDEYIM için tek satırlık renkli kart
class _OlayKarti extends StatelessWidget {
  final MesajKaydi k;
  const _OlayKarti(this.k);

  @override
  Widget build(BuildContext context) {
    final sos = k.mesaj.tip == MesajTipi.SOS;
    final renk = sos ? AnlamRenkleri.sos : AnlamRenkleri.guvende;
    final ad = k.mesaj.gonderenAd;
    final baslik = k.benden
        ? (sos ? 'SOS gönderdin' : 'Güvende olduğunu bildirdin')
        : (sos ? '$ad SOS gönderdi' : '$ad güvende');
    final ek = k.benden ? '' : ' · ${k.adim} adım';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: sos ? AnlamRenkleri.sosZemin(context) : AnlamRenkleri.guvendeZemin(context),
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: renk, width: 5)),
      ),
      child: Row(
        children: [
          Icon(sos ? Icons.sos : Icons.verified_user, color: renk),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              baslik,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            '${saatMetni(k.mesaj.zaman.toLocal())}$ek',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AnlamRenkleri.pasif(context)),
          ),
        ],
      ),
    );
  }
}
