import 'package:material_ui/material_ui.dart';

import '../mesh/mesh_service.dart';
import 'gelistirici_ekrani.dart';
import 'tema.dart';

/// Kullanıcı ayarları: ad, ağ. Teknik her şey "Geliştirici"de.
class AyarlarEkrani extends StatelessWidget {
  final MeshService servis;
  final Future<void> Function() onAgBaslat;
  final Future<void> Function(bool sahte) onTransportDegistir;

  const AyarlarEkrani({
    super.key,
    required this.servis,
    required this.onAgBaslat,
    required this.onTransportDegistir,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: ListenableBuilder(
        listenable: servis,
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
