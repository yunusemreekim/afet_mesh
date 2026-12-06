import 'package:material_ui/material_ui.dart';

import 'bicim.dart';
import 'sos_butonu.dart';
import 'tema.dart';
import 'yenileyici.dart';

/// Ana ekran: ortada büyük SOS butonu. SOS aktifken tüm ekran kırmızı olur
/// ve büyük yeşil "Güvendeyim" butonu çıkar.
///
/// MeshService'i doğrudan tanımaz; ihtiyacı olan her şeyi parametre olarak
/// alır (bu sayede widget testinde ağ olmadan çalışır).
class SosEkrani extends StatelessWidget {
  final bool sosAktif;
  final DateTime? sonSosYayini;
  final bool sonSosKonumlu;
  final int? sonSosPil;
  final bool agCalisiyor;
  final int bagliSayisi;
  final List<String> eksikIzinler; // boşsa uyarı gösterilmez
  final VoidCallback onSos;
  final VoidCallback onGuvendeyim;
  final VoidCallback onAgBaslat;
  final VoidCallback onIzinDuzelt;

  const SosEkrani({
    super.key,
    required this.sosAktif,
    required this.sonSosYayini,
    required this.sonSosKonumlu,
    required this.sonSosPil,
    required this.agCalisiyor,
    required this.bagliSayisi,
    required this.eksikIzinler,
    required this.onSos,
    required this.onGuvendeyim,
    required this.onAgBaslat,
    required this.onIzinDuzelt,
  });

  @override
  Widget build(BuildContext context) {
    return sosAktif ? _aktif(context) : _bekleme(context);
  }

  /// SOS yokken: büyük buton + tek satır ağ durumu
  Widget _bekleme(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            if (eksikIzinler.isNotEmpty) _izinUyarisi(context),
            const Spacer(),
            Text('Yardım mı lazım?', style: yazi.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 24),
            SosButonu(onTetiklendi: onSos),
            const SizedBox(height: 24),
            Text(
              '2 saniye basılı tutun.\nKonumun ve pil durumun yakındakilere gider.',
              textAlign: TextAlign.center,
              style: yazi.bodyLarge?.copyWith(color: AnlamRenkleri.pasif(context)),
            ),
            const Spacer(),
            _agDurumu(context),
          ],
        ),
      ),
    );
  }

  /// "Ağ: 3 cihaz bağlı" / "Kimse yok, aranıyor…" / "Ağ kapalı"
  Widget _agDurumu(BuildContext context) {
    final String metin;
    final Color nokta;
    if (!agCalisiyor) {
      metin = 'Ağ kapalı · başlatmak için dokunun';
      nokta = AnlamRenkleri.pasif(context);
    } else if (bagliSayisi == 0) {
      metin = 'Kimse yok, aranıyor…';
      nokta = AnlamRenkleri.pasif(context);
    } else {
      metin = 'Ağ: $bagliSayisi cihaz bağlı';
      nokta = AnlamRenkleri.guvende;
    }
    return InkWell(
      onTap: agCalisiyor ? null : onAgBaslat,
      borderRadius: BorderRadius.circular(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle, size: 12, color: nokta),
              const SizedBox(width: 10),
              Flexible(child: Text(metin, style: Theme.of(context).textTheme.titleMedium)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _izinUyarisi(BuildContext context) {
    return Card(
      child: ListTile(
        leading: Icon(Icons.warning_amber_rounded, color: AnlamRenkleri.uyari),
        title: const Text('Bazı izinler eksik'),
        subtitle: Text(eksikIzinler.join(', ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: onIzinDuzelt,
      ),
    );
  }

  /// SOS aktif: kırmızı ekran, durum ve büyük Güvendeyim butonu
  Widget _aktif(BuildContext context) {
    const beyaz = TextStyle(color: Colors.white);
    return Container(
      color: AnlamRenkleri.sosKoyu,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const Icon(Icons.sos, color: Colors.white, size: 96),
              const SizedBox(height: 12),
              Text(
                'SOS yayında',
                textAlign: TextAlign.center,
                style: beyaz.copyWith(fontSize: 36, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              // "son gönderim 12 sn önce" her saniye güncellensin
              ZamanlaYenile(
                builder: (_) => Text(
                  _durumSatiri(),
                  textAlign: TextAlign.center,
                  style: beyaz.copyWith(fontSize: 18, height: 1.5),
                ),
              ),
              if (bagliSayisi == 0) ...[
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    'Şu an yakında bağlı kimse yok.\n'
                    'SOS kaydedildi; biri bağlanır bağlanmaz otomatik gönderilecek.',
                    textAlign: TextAlign.center,
                    style: beyaz.copyWith(fontSize: 16, height: 1.4),
                  ),
                ),
              ],
              const Spacer(),
              SizedBox(
                height: 80,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AnlamRenkleri.guvende,
                    foregroundColor: Colors.white,
                    textStyle: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                  onPressed: () => _guvendeyimOnayi(context),
                  icon: const Icon(Icons.verified_user, size: 32),
                  label: const Text('Güvendeyim'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _durumSatiri() {
    final son = sonSosYayini;
    if (son == null) return 'ilk gönderim hazırlanıyor…';
    // 1. satır: ne zaman; 2. satır: ne gönderildi
    final ayrinti = [
      sonSosKonumlu ? 'konum var' : 'konum yok',
      if (sonSosPil != null) 'pil %$sonSosPil',
    ].join(' · ');
    return 'son gönderim ${Bicim.gecenSure(son)}\n$ayrinti';
  }

  /// Panikte yanlışlıkla SOS'u kapatmamak için tek bir onay sorusu
  Future<void> _guvendeyimOnayi(BuildContext context) async {
    final evet = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Güvende misin?'),
        content: const Text('SOS durdurulacak ve yakındakilere "güvendeyim" gönderilecek.'),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hayır, SOS devam'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AnlamRenkleri.guvende,
              foregroundColor: Colors.white, // koyu temada da yüksek kontrast
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Evet, güvendeyim'),
          ),
        ],
      ),
    );
    if (evet == true) onGuvendeyim();
  }
}
