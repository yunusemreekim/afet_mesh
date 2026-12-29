import 'package:material_ui/material_ui.dart';

import 'data/sync_servisi.dart';
import 'mesh/mesh_service.dart';
import 'screens/ana_ekran.dart';
import 'screens/karsilama_ekrani.dart';
import 'screens/tema.dart';

void main() {
  runApp(const AfetMeshApp());
}

/// Uygulama kökü: servisi oluşturur, hazırlar; ilk açılışta karşılama,
/// sonra ana ekran. Tema sistem ayarına (açık/koyu) uyar.
class AfetMeshApp extends StatefulWidget {
  const AfetMeshApp({super.key});

  @override
  State<AfetMeshApp> createState() => _AfetMeshAppState();
}

class _AfetMeshAppState extends State<AfetMeshApp> {
  final MeshService _servis = MeshService();
  late final SyncServisi _sync = SyncServisi(log: _servis.log);
  late final Future<void> _hazir = _hazirla();

  /// Önce mesh servisi (kimlik, veritabanı), sonra internet senkronizasyonu
  Future<void> _hazirla() async {
    await _servis.hazirla();
    // Sunucudan inen ban listesi değişince mesh'e (benim router'ım ve sahte
    // ağdaki sanal telefonlar) aktarılsın. baslat dosyadaki listeyi yükleyip
    // notifyListeners çağırdığı için internetsiz açılışta da liste geçerli olur.
    _sync.addListener(_banlilariAktar);
    await _sync.baslat(
      klasor: _servis.dosyaKlasoru,
      kimlik: () => (id: _servis.cihazId, ad: _servis.takmaAd),
    );
  }

  void _banlilariAktar() => _servis.banlilariAyarla(_sync.banlilar);

  @override
  void dispose() {
    _sync.removeListener(_banlilariAktar);
    _sync.dispose();
    _servis.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Afet Mesh',
      debugShowCheckedModeBanner: false,
      theme: temaOlustur(Brightness.light),
      darkTheme: temaOlustur(Brightness.dark),
      themeMode: ThemeMode.system,
      home: FutureBuilder<void>(
        future: _hazir,
        builder: (context, durum) {
          if (durum.connectionState != ConnectionState.done) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          // Karşılama bitince (karsilamaTamam değişince) ana ekrana geç
          return ListenableBuilder(
            listenable: _servis,
            builder: (context, _) => _servis.karsilamaTamam
                ? AnaEkran(servis: _servis, sync: _sync)
                : KarsilamaEkrani(servis: _servis),
          );
        },
      ),
    );
  }
}
