import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../mesh/fake_transport.dart';
import '../mesh/mesh_service.dart';
import 'tema.dart';

/// Test ve sunum araçları: sahte ağ, topoloji, demo butonları, izinli
/// cihazlar ve log. Ana ekranlarda görünmez.
class GelistiriciEkrani extends StatefulWidget {
  final MeshService servis;
  final Future<void> Function(bool sahte) onTransportDegistir;

  const GelistiriciEkrani({super.key, required this.servis, required this.onTransportDegistir});

  @override
  State<GelistiriciEkrani> createState() => _GelistiriciEkraniState();
}

class _GelistiriciEkraniState extends State<GelistiriciEkrani> {
  final TextEditingController _izinliKutusu = TextEditingController();

  MeshService get _servis => widget.servis;

  @override
  void dispose() {
    _izinliKutusu.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Geliştirici')),
      body: ListenableBuilder(
        listenable: _servis,
        builder: (context, _) => ListView(
          children: [
            SwitchListTile(
              title: const Text('Sahte cihazlar (test modu)'),
              subtitle: Text(_servis.emulatorMu
                  ? 'Emülatör algılandı, otomatik açıldı'
                  : 'Gerçek telefonda kapalı tutun (Nearby kullanılır)'),
              value: _servis.sahteMod,
              onChanged: widget.onTransportDegistir,
            ),
            ListTile(
              leading: const Icon(Icons.hub_outlined),
              title: const Text('Bağlantı katmanı'),
              subtitle: Text('${_servis.transport.ad} · ${_servis.durumMetni}'),
            ),
            ListTile(
              leading: const Icon(Icons.terminal),
              title: const Text('Log'),
              subtitle: Text('${_servis.loglar.length} satır · hataları buradan kopyalayın'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => LogEkrani(servis: _servis),
              )),
            ),
            const Divider(),
            if (_servis.sahteMod) ..._sahteAgAyarlari() else ..._izinliCihazAyarlari(),
          ],
        ),
      ),
    );
  }

  /// Sahte ağ: topoloji, rastgele kopma ve sunum demo butonları
  List<Widget> _sahteAgAyarlari() {
    return [
      const _Baslik('Sahte ağ topolojisi'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SegmentedButton<SahteTopoloji>(
          segments: [
            for (final t in SahteTopoloji.values) ButtonSegment(value: t, label: Text(t.ad)),
          ],
          selected: {_servis.sahteTopoloji},
          onSelectionChanged: (secim) => _servis.topolojiSec(secim.first),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(_servis.sahteTopoloji.aciklama, style: TextStyle(color: AnlamRenkleri.pasif(context))),
      ),
      SwitchListTile(
        title: const Text('Rastgele kopma'),
        subtitle: const Text('Ben–Ali bağlantısı ara sıra kopup geri gelsin'),
        value: _servis.sahteRastgeleKopma,
        onChanged: _servis.rastgeleKopmaSec,
      ),
      const _Baslik('Demo'),
      ListTile(
        leading: const Icon(Icons.chat_bubble_outline),
        title: const Text('Zeynep mesaj yazsın'),
        subtitle: const Text('En uzaktaki cihaz: kaç adımda geldiğini izle'),
        enabled: _servis.calisiyor,
        onTap: () => _servis.sahteMesajYaz('sahte-zeynep', 'Merhaba, ben Zeynep'),
      ),
      ListTile(
        leading: const Icon(Icons.sos, color: AnlamRenkleri.sos),
        title: const Text('Mehmet SOS göndersin'),
        subtitle: const Text('60 sn\'de bir güncel konum ve pille tekrar eder'),
        enabled: _servis.calisiyor && !_servis.sahteSosAktifMi('sahte-mehmet'),
        onTap: () => _servis.sahteSosBaslat('sahte-mehmet'),
      ),
      ListTile(
        leading: const Icon(Icons.verified_user, color: AnlamRenkleri.guvende),
        title: const Text('Mehmet güvende'),
        subtitle: const Text('SOS durur, aynı olay_id ile GUVENDEYIM gider'),
        enabled: _servis.sahteSosAktifMi('sahte-mehmet'),
        onTap: () => _servis.sahteGuvende('sahte-mehmet'),
      ),
    ];
  }

  /// Gerçek mod: sadece işaretli takma adlarla bağlantı kur
  List<Widget> _izinliCihazAyarlari() {
    final adlar = {..._servis.gorulenAdlar, ..._servis.izinliAdlar}.toList()..sort();
    return [
      SwitchListTile(
        title: const Text('Sadece izinli cihazlarla bağlan'),
        subtitle: const Text('Aynı odada A–B–C zinciri kurmak için. Değişiklik yeni bağlantılarda geçerli.'),
        value: _servis.izinliFiltresi,
        onChanged: _servis.izinliFiltresiSec,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _izinliKutusu,
                decoration: const InputDecoration(hintText: 'Takma ad ekle (ör. Cihaz-4F2A)'),
                onSubmitted: (_) => _izinliEkle(),
              ),
            ),
            IconButton(tooltip: 'Ekle', icon: const Icon(Icons.add), onPressed: _izinliEkle),
          ],
        ),
      ),
      if (adlar.isEmpty)
        const ListTile(title: Text('Henüz cihaz görülmedi. Ağ açılınca bulunanlar burada listelenir.')),
      for (final ad in adlar)
        CheckboxListTile(
          title: Text(ad),
          subtitle: _servis.gorulenAdlar.contains(ad) ? const Text('yakında görüldü') : null,
          value: _servis.izinliAdlar.contains(ad),
          onChanged: (v) => _servis.izinliAyarla(ad, v ?? false),
        ),
    ];
  }

  void _izinliEkle() {
    _servis.izinliAyarla(_izinliKutusu.text, true);
    _izinliKutusu.clear();
  }
}

class _Baslik extends StatelessWidget {
  final String metin;
  const _Baslik(this.metin);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(
          metin,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
        ),
      );
}

/// Kaydırılabilir log; panoya kopyalama ve temizleme
class LogEkrani extends StatelessWidget {
  final MeshService servis;
  const LogEkrani({super.key, required this.servis});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Log'),
        actions: [
          IconButton(
            tooltip: 'Panoya kopyala',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: servis.loglar.join('\n')));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Log panoya kopyalandı (${servis.loglar.length} satır)')),
                );
              }
            },
          ),
          IconButton(tooltip: 'Temizle', icon: const Icon(Icons.delete_outline), onPressed: servis.loglariTemizle),
        ],
      ),
      backgroundColor: const Color(0xFF121212),
      body: ListenableBuilder(
        listenable: servis,
        builder: (context, _) => ListView.builder(
          reverse: true, // en yeni satır en altta
          padding: const EdgeInsets.all(12),
          itemCount: servis.loglar.length,
          itemBuilder: (context, i) {
            final satir = servis.loglar[servis.loglar.length - 1 - i];
            // Renk: hata kırmızı, atılan/TTL biten turuncu, diğerleri yeşil
            final renk = satir.contains('HATA')
                ? Colors.redAccent
                : (satir.contains('ATILDI') || satir.contains('TTL BİTTİ'))
                    ? Colors.orangeAccent
                    : Colors.greenAccent;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(satir, style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: renk)),
            );
          },
        ),
      ),
    );
  }
}
