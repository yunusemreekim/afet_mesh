import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/sync_servisi.dart';
import '../mesh/mesh_service.dart';
import '../services/izin_servisi.dart';
import 'ayarlar_ekrani.dart';
import 'mesajlar_ekrani.dart';
import 'sos_ekrani.dart';
import 'tema.dart';
import 'yakindakiler_ekrani.dart';

/// Uygulamanın iskeleti: alt gezinme çubuğunda SOS / Mesajlar / Yakındakiler,
/// sağ üstte ayarlar. İzin kontrolü ve ağın otomatik başlatılması burada.
class AnaEkran extends StatefulWidget {
  final MeshService servis;
  final SyncServisi sync;
  const AnaEkran({super.key, required this.servis, required this.sync});

  @override
  State<AnaEkran> createState() => _AnaEkranState();
}

class _AnaEkranState extends State<AnaEkran> with WidgetsBindingObserver {
  int _sekme = 0;
  IzinSonucu? _izinler;

  MeshService get _servis => widget.servis;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // İlk kare çizildikten sonra başlat: baslat() hemen log yazıp
    // notifyListeners çağırıyor; bunu çizim sırasında yapmak Flutter'da hata.
    WidgetsBinding.instance.addPostFrameCallback((_) => _agiHazirla());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Açılışta ağı kendiliğinden başlat (panikte "Başlat"a basmak gerekmesin)
  Future<void> _agiHazirla() async {
    if (_servis.transport.izinGerektirir) {
      await _izinleriKontrolEt(iste: true);
      if (!(_izinler?.izinlerTamam ?? false)) return; // uyarı kartı gösterilir
    }
    await _servis.baslat();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Ayarlardan izin verip dönünce: durumu oku, izinler tamamsa ağı başlat
    if (state == AppLifecycleState.resumed && _servis.transport.izinGerektirir) {
      _izinleriKontrolEt(iste: false).then((_) {
        if ((_izinler?.izinlerTamam ?? false) && !_servis.calisiyor) _servis.baslat();
      });
    }
  }

  Future<void> _izinleriKontrolEt({required bool iste}) async {
    try {
      final sonuc = await IzinServisi.kontrolEt(iste: iste);
      if (!mounted) return;
      setState(() => _izinler = sonuc);
      if (iste) {
        _servis.log('Android API ${sonuc.sdkInt}, eksik izin: '
            '${sonuc.reddedilenler.isEmpty ? 'yok' : sonuc.reddedilenler.join(', ')}, '
            'GPS: ${sonuc.konumServisiAcik ? 'açık' : 'KAPALI'}, '
            'Bluetooth: ${sonuc.bluetoothAcik ? 'açık' : 'KAPALI'}');
      }
    } catch (e) {
      _servis.log('HATA izin kontrolü: $e');
    }
  }

  /// SOS ekranındaki uyarı kartı için kısa eksik listesi (sahte modda boş)
  List<String> get _eksikler {
    final izin = _izinler;
    if (izin == null || _servis.sahteMod) return const [];
    return [
      ...izin.reddedilenler.map((s) => s.split(' (').first),
      if (!izin.konumServisiAcik) 'Konum (GPS) kapalı',
      if (!izin.bluetoothAcik) 'Bluetooth kapalı',
    ];
  }

  /// Ağı elle başlat (Ayarlar ya da "Ağ kapalı" satırı)
  Future<void> agBaslat() async {
    if (_servis.transport.izinGerektirir) {
      await _izinleriKontrolEt(iste: true);
      if (!(_izinler?.izinlerTamam ?? false)) {
        _uyar('Önce eksik izinleri verin.');
        return;
      }
    }
    if (!await _servis.baslat()) _uyar('Ağ başlatılamadı. Ayarlar › Geliştirici › Log');
  }

  /// Geliştirici ayarı: gerçek Nearby <-> sahte ağ
  Future<void> transportDegistir(bool sahte) async {
    if (!sahte) {
      await _izinleriKontrolEt(iste: true);
      // İzinler eksikse Nearby'yi otomatik başlatma (hata verir)
      if (!(_izinler?.izinlerTamam ?? false)) await _servis.durdur();
    }
    await _servis.transportSec(sahte: sahte);
  }

  void _uyar(String metin) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(metin)));
  }

  void _ayarlariAc() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AyarlarEkrani(
        servis: _servis,
        sync: widget.sync,
        onAgBaslat: agBaslat,
        onTransportDegistir: transportDegistir,
      ),
    ));
  }

  static const _basliklar = ['SOS', 'Mesajlar', 'Yakındakiler'];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      // Mesh durumu ya da senkronizasyon (toplanma alanları) değişince yeniden çiz
      listenable: Listenable.merge([_servis, widget.sync]),
      builder: (context, _) {
        // SOS aktifken SOS sekmesinde üst çubuk da kırmızı olsun
        final kirmizi = _servis.sosAktif && _sekme == 0;
        final aktifSos = _servis.sosListesi.where((s) => !s.guvende).length;

        return Scaffold(
          appBar: AppBar(
            title: Text(_basliklar[_sekme], style: const TextStyle(fontWeight: FontWeight.w700)),
            backgroundColor: kirmizi ? AnlamRenkleri.sosKoyu : null,
            foregroundColor: kirmizi ? Colors.white : null,
            actions: [
              IconButton(
                tooltip: 'Ayarlar',
                iconSize: 28,
                onPressed: _ayarlariAc,
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
            bottom: _servis.sahteMod ? const _TestModuBandi() : null,
          ),
          // IndexedStack: sekme değişince ekranlar (ör. yazılan mesaj) kaybolmaz
          body: IndexedStack(
            index: _sekme,
            sizing: StackFit.expand, // her ekran tam genişlik/yükseklik (ortalama kaymasın)
            children: [
              SosEkrani(
                sosAktif: _servis.sosAktif,
                sonSosYayini: _servis.sonSosYayini,
                sonSosKonumlu: _servis.sonSosKonumlu,
                sonSosPil: _servis.sonSosPil,
                agCalisiyor: _servis.calisiyor,
                bagliSayisi: _servis.baglilar.length,
                eksikIzinler: _eksikler,
                onSos: _servis.sosBaslat,
                onGuvendeyim: _servis.guvendeyim,
                onAgBaslat: agBaslat,
                onIzinDuzelt: openAppSettings,
              ),
              MesajlarEkrani(
                mesajlar: _servis.mesajlar,
                bagliSayisi: _servis.baglilar.length,
                onGonder: _servis.mesajGonder,
              ),
              YakindakilerEkrani(
                sosler: _servis.sosListesi,
                benimKonumum: _servis.benimKonumum,
                baglilar: _servis.baglilar.values.toList(),
                gecmisCihazlar: _servis.cihazKayitlari,
                toplanmaAlanlari: widget.sync.toplanmaAlanlari,
              ),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _sekme,
            onDestinationSelected: (i) => setState(() => _sekme = i),
            destinations: [
              NavigationDestination(
                icon: Icon(Icons.sos, color: _servis.sosAktif ? AnlamRenkleri.sos : null),
                label: 'SOS',
              ),
              const NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline),
                selectedIcon: Icon(Icons.chat_bubble),
                label: 'Mesajlar',
              ),
              NavigationDestination(
                // Kırmızı rozet = yardım bekleyen kişi sayısı
                icon: Badge(
                  isLabelVisible: aktifSos > 0,
                  backgroundColor: AnlamRenkleri.sos,
                  label: Text('$aktifSos'),
                  child: const Icon(Icons.people_alt_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: aktifSos > 0,
                  backgroundColor: AnlamRenkleri.sos,
                  label: Text('$aktifSos'),
                  child: const Icon(Icons.people_alt),
                ),
                label: 'Yakındakiler',
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Sahte moddayken üst çubuğun altındaki ince turuncu bant
class _TestModuBandi extends StatelessWidget implements PreferredSizeWidget {
  const _TestModuBandi();

  @override
  Size get preferredSize => const Size.fromHeight(26);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      width: double.infinity,
      color: AnlamRenkleri.uyari,
      alignment: Alignment.center,
      child: const Text(
        'TEST MODU · sahte cihazlar',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, letterSpacing: 0.5),
      ),
    );
  }
}
