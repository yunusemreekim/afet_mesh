import 'package:material_ui/material_ui.dart';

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
  late final Future<void> _hazir = _servis.hazirla();

  @override
  void dispose() {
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
                ? AnaEkran(servis: _servis)
                : KarsilamaEkrani(servis: _servis),
          );
        },
      ),
    );
  }
}
