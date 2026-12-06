import 'package:material_ui/material_ui.dart';

import '../mesh/mesh_service.dart';
import '../services/izin_servisi.dart';
import 'tema.dart';

/// İlk açılış: 1) ad gir, 2) izinlerin NEDEN gerektiğini oku ve izin ver.
class KarsilamaEkrani extends StatefulWidget {
  final MeshService servis;
  const KarsilamaEkrani({super.key, required this.servis});

  @override
  State<KarsilamaEkrani> createState() => _KarsilamaEkraniState();
}

class _KarsilamaEkraniState extends State<KarsilamaEkrani> {
  late final TextEditingController _ad = TextEditingController(text: widget.servis.takmaAd);
  int _adim = 0;
  bool _bekliyor = false;

  @override
  void dispose() {
    _ad.dispose();
    super.dispose();
  }

  Future<void> _adiKaydet() async {
    await widget.servis.takmaAdDegistir(_ad.text);
    setState(() => _adim = 1);
  }

  Future<void> _izinleriIste() async {
    setState(() => _bekliyor = true);
    try {
      await IzinServisi.kontrolEt(iste: true);
    } catch (e) {
      widget.servis.log('HATA izin isteği: $e');
    }
    // İzin verilmese de devam: uygulama açılır, eksikler SOS ekranında uyarılır
    await widget.servis.karsilamayiTamamla();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: _adim == 0 ? _adEkrani(context) : _izinEkrani(context),
          ),
        ),
      ),
    );
  }

  Widget _adEkrani(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    return Column(
      key: const ValueKey('ad'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Spacer(),
        Icon(Icons.cell_tower, size: 72, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 16),
        Text('Afet Mesh', textAlign: TextAlign.center, style: yazi.headlineLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        Text(
          'İnternet ve şebeke yokken yakındaki telefonlar üzerinden yardım çağır, haberleş.',
          textAlign: TextAlign.center,
          style: yazi.bodyLarge?.copyWith(color: AnlamRenkleri.pasif(context)),
        ),
        const Spacer(),
        Text('Adın', style: yazi.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(
          controller: _ad,
          maxLength: 24,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(fontSize: 20),
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            helperText: 'Mesajlarında ve SOS\'unda bu ad görünür. Sonra değiştirebilirsin.',
          ),
          onSubmitted: (_) => _adiKaydet(),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _adiKaydet, child: const Text('Devam')),
      ],
    );
  }

  Widget _izinEkrani(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    return Column(
      key: const ValueKey('izin'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text('Neden izin istiyoruz?', style: yazi.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 24),
        const _Neden(
          ikon: Icons.bluetooth_searching,
          baslik: 'Yakındaki cihazlar',
          aciklama: 'İnternet olmadan yakındaki telefonları bulup bağlanmak için (Bluetooth ve Wi-Fi).',
        ),
        const _Neden(
          ikon: Icons.location_on_outlined,
          baslik: 'Konum',
          aciklama: 'SOS gönderdiğinde yerini eklemek ve yardım bekleyenlerin uzaklığını göstermek için. '
              'Konumun sadece yakındaki telefonlara gider.',
        ),
        const _Neden(
          ikon: Icons.battery_std,
          baslik: 'Pil durumu',
          aciklama: 'SOS\'ta pil yüzdeni paylaşmak için (izin gerekmez).',
        ),
        const Spacer(),
        Text(
          'İzin vermezsen uygulama açılır ama yakındakileri bulamaz.',
          textAlign: TextAlign.center,
          style: yazi.bodyMedium?.copyWith(color: AnlamRenkleri.pasif(context)),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _bekliyor ? null : _izinleriIste,
          child: Text(_bekliyor ? 'Bekleniyor…' : 'İzinleri ver'),
        ),
        TextButton(
          onPressed: _bekliyor ? null : () => setState(() => _adim = 0),
          child: const Text('Geri'),
        ),
      ],
    );
  }
}

class _Neden extends StatelessWidget {
  final IconData ikon;
  final String baslik;
  final String aciklama;
  const _Neden({required this.ikon, required this.baslik, required this.aciklama});

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ikon, size: 32, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(baslik, style: yazi.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(aciklama, style: yazi.bodyLarge),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
