import 'package:material_ui/material_ui.dart';

import '../data/sync_servisi.dart';
import '../mesh/mesh_service.dart';
import 'bicim.dart';
import 'gelistirici_ekrani.dart';
import 'tema.dart';
import 'yenileyici.dart';

/// Kullanıcı ayarları: ad, ağ. Teknik her şey "Geliştirici"de.
class AyarlarEkrani extends StatelessWidget {
  final MeshService servis;
  final SyncServisi sync;
  final Future<void> Function() onAgBaslat;
  final Future<void> Function(bool sahte) onTransportDegistir;

  const AyarlarEkrani({
    super.key,
    required this.servis,
    required this.sync,
    required this.onAgBaslat,
    required this.onTransportDegistir,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: ListenableBuilder(
        listenable: Listenable.merge([servis, sync]),
        builder: (context, _) => ListView(
          children: [
            const _Bolum('Profil'),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Adın'),
              subtitle: Text('${servis.takmaAd}  ·  mesajlarda bu ad görünür'),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _adDegistir(context),
            ),
            const _Bolum('Ağ'),
            SwitchListTile(
              secondary: Icon(
                Icons.cell_tower,
                color: servis.calisiyor ? AnlamRenkleri.guvende : AnlamRenkleri.pasif(context),
              ),
              title: const Text('Yakındaki telefonlarla bağlan'),
              subtitle: Text(servis.calisiyor
                  ? (servis.baglilar.isEmpty ? 'Açık · kimse yok, aranıyor…' : 'Açık · ${servis.baglilar.length} cihaz bağlı')
                  : 'Kapalı · SOS ve mesajlar gönderilemez'),
              value: servis.calisiyor,
              onChanged: (acik) => acik ? onAgBaslat() : servis.durdur(),
            ),
            const _Bolum('Sunucu (internet varken)'),
            _SenkronSatiri(sync: sync),
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Sunucu adresi'),
              subtitle: Text(sync.adres),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _adresDegistir(context),
            ),
            const _Bolum('Diğer'),
            ListTile(
              leading: const Icon(Icons.code),
              title: const Text('Geliştirici'),
              subtitle: const Text('Test modu, sahte ağ, izinli cihazlar, log'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => GelistiriciEkrani(servis: servis, onTransportDegistir: onTransportDegistir),
              )),
            ),
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Afet Mesh'),
              subtitle: Text('İnternet yokken yakındaki telefonlar üzerinden haberleşme'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _adDegistir(BuildContext context) async {
    final kutu = TextEditingController(text: servis.takmaAd);
    final yeni = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Adın'),
        content: TextField(
          controller: kutu,
          autofocus: true,
          maxLength: 24,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'Örn. Ayşe Y.'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(context, kutu.text), child: const Text('Kaydet')),
        ],
      ),
    );
    kutu.dispose();
    if (yeni != null) await servis.takmaAdDegistir(yeni);
  }

  Future<void> _adresDegistir(BuildContext context) async {
    final kutu = TextEditingController(text: sync.adres);
    final yeni = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sunucu adresi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: kutu,
              autofocus: true,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(hintText: SyncServisi.varsayilanAdres),
              onSubmitted: (v) => Navigator.pop(context, v),
            ),
            const SizedBox(height: 12),
            const Text('Emülatör: http://10.0.2.2:5080\n'
                "Gerçek telefon: bilgisayarın yerel IP'si, ör. http://192.168.1.20:5080"),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, SyncServisi.varsayilanAdres),
            child: const Text('Varsayılan'),
          ),
          FilledButton(onPressed: () => Navigator.pop(context, kutu.text), child: const Text('Kaydet')),
        ],
      ),
    );
    kutu.dispose();
    if (yeni != null) await sync.adresDegistir(yeni);
  }
}

/// "Son senkronizasyon: 2 dk önce · 14 mesaj gönderildi" + elle senkronize et
class _SenkronSatiri extends StatelessWidget {
  final SyncServisi sync;
  const _SenkronSatiri({required this.sync});

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).textTheme;
    final pasif = AnlamRenkleri.pasif(context);
    return ZamanlaYenile(
      aralik: const Duration(seconds: 10),
      builder: (context) {
        final son = sync.sonSenkron;
        final ustSatir = son == null
            ? 'Henüz senkronize edilmedi'
            : 'Son senkronizasyon: ${Bicim.gecenSure(son)} · ${sync.gonderilenMesaj} mesaj gönderildi';
        final altSatir = [
          if (sync.bekleyenMesaj > 0) 'Gönderilmeyi bekleyen: ${sync.bekleyenMesaj} mesaj',
          if (sync.sonHata != null) 'Son deneme: ${sync.sonHata}',
        ].join('\n');

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.cloud_sync_outlined, color: son == null ? pasif : AnlamRenkleri.guvende),
                  const SizedBox(width: 16),
                  Expanded(child: Text(ustSatir, style: yazi.bodyLarge)),
                ],
              ),
              if (altSatir.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 40, top: 4),
                  child: Text(altSatir, style: yazi.bodyMedium?.copyWith(color: pasif)),
                ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 40),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: sync.calisiyor ? null : () => _simdiSenkronizeEt(context),
                  icon: sync.calisiyor
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.sync),
                  label: const Text('Şimdi senkronize et'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _simdiSenkronizeEt(BuildContext context) async {
    final mesajci = ScaffoldMessenger.of(context);
    final sonuc = await sync.senkronizeEt(elle: true);
    final metin = switch (sonuc) {
      SyncSonucu.basarili => 'Senkronize edildi.',
      SyncSonucu.internetYok => 'İnternet bağlantısı yok.',
      SyncSonucu.sunucuyaUlasilamadi => 'Sunucuya ulaşılamadı (${sync.adres}).',
      SyncSonucu.zatenCalisiyor => 'Zaten senkronize ediliyor…',
    };
    mesajci
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(metin)));
  }
}

class _Bolum extends StatelessWidget {
  final String ad;
  const _Bolum(this.ad);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        ad,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}
