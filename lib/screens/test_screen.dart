import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../mesh/mesh_service.dart';
import '../services/izin_servisi.dart';

/// Aşama 1 test ekranı: durum, bağlı cihazlar, mesajlar ve log.
class TestScreen extends StatefulWidget {
  const TestScreen({super.key});

  @override
  State<TestScreen> createState() => _TestScreenState();
}

class _TestScreenState extends State<TestScreen> with WidgetsBindingObserver {
  final MeshService _servis = MeshService();
  final TextEditingController _mesajKutusu = TextEditingController();

  IzinSonucu? _izinler;

  @override
  void initState() {
    super.initState();
    // Ayarlardan geri dönüldüğünde izin/GPS/Bluetooth durumunu yenilemek için
    WidgetsBinding.instance.addObserver(this);
    _hazirla();
  }

  /// Açılışta: takma adı yükle, emülatör mü bak, gerçek moddaysak izinleri iste.
  Future<void> _hazirla() async {
    await _servis.hazirla();
    if (_servis.transport.izinGerektirir) {
      await _izinleriKontrolEt(iste: true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Uygulamaya geri dönünce sadece durumu oku (tekrar izin penceresi açma)
    if (state == AppLifecycleState.resumed && _servis.transport.izinGerektirir) {
      _izinleriKontrolEt(iste: false);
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

  /// "Başlat" butonu: önce izinleri kontrol et, sonra yayın + aramayı başlat.
  Future<void> _baslat() async {
    // Sahte transport radyo kullanmaz, izin kontrolüne gerek yok
    if (!_servis.transport.izinGerektirir) {
      await _servis.baslat();
      return;
    }
    await _izinleriKontrolEt(iste: true);
    final izin = _izinler;
    if (izin == null || !izin.izinlerTamam) {
      _uyar('Eksik izinler var, önce izin verin.');
      return;
    }
    if (!izin.konumServisiAcik || !izin.bluetoothAcik) {
      // Yine de deniyoruz ama büyük ihtimalle cihaz bulunamaz
      _uyar('Konum (GPS) ve Bluetooth açık olmalı!');
    }
    final ok = await _servis.baslat();
    if (!ok) _uyar('Başlatılamadı, log alanına bakın.');
  }

  /// Ayarlardaki anahtar: gerçek Nearby <-> sahte cihazlar
  Future<void> _transportDegistir(bool sahte) async {
    // Gerçek moda geçerken izinler hazır olsun (çalışıyorsa hemen yeniden başlar)
    if (!sahte) {
      await _izinleriKontrolEt(iste: true);
      // İzinler eksikse Nearby'yi otomatik başlatma (hata verir); önce durdur,
      // kullanıcı izin verip kendisi Başlat'a bassın.
      if (!(_izinler?.izinlerTamam ?? false)) await _servis.durdur();
    }
    await _servis.transportSec(sahte: sahte);
  }

  /// Ayarlar paneli (alttan açılır)
  void _ayarlariAc() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: _servis,
        builder: (context, _) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text('Ayarlar', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              SwitchListTile(
                title: const Text('Sahte cihazlar (test modu)'),
                subtitle: Text(_servis.emulatorMu
                    ? 'Emülatör algılandı, otomatik açıldı'
                    : 'Gerçek telefonda kapalı tutun (Nearby kullanılır)'),
                value: _servis.sahteMod,
                onChanged: _transportDegistir,
              ),
              ListTile(
                dense: true,
                title: Text('Bağlantı katmanı: ${_servis.transport.ad}'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _gonder() async {
    final metin = _mesajKutusu.text;
    if (metin.trim().isEmpty) return;
    final ok = await _servis.mesajGonder(metin);
    if (ok) {
      _mesajKutusu.clear();
    } else if (_servis.baglilar.isEmpty) {
      _uyar('Bağlı cihaz yok.');
    }
  }

  /// Log'u panoya kopyalar (hata ayıklarken yapıştırmak için).
  Future<void> _loguKopyala() async {
    await Clipboard.setData(ClipboardData(text: _servis.loglar.join('\n')));
    _uyar('Log panoya kopyalandı (${_servis.loglar.length} satır)');
  }

  void _uyar(String metin) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(metin)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _servis.dispose();
    _mesajKutusu.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Arayüz
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Afet Mesh – Bağlantı Testi'),
        actions: [
          IconButton(
            tooltip: 'Ayarlar',
            icon: const Icon(Icons.settings),
            onPressed: _ayarlariAc,
          ),
        ],
      ),
      // Servis her değiştiğinde (notifyListeners) ekran yeniden çizilir
      body: ListenableBuilder(
        listenable: _servis,
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ustBilgi(),
                if (_servis.sahteMod) _sahteModBandi(),
                _izinUyarilari(),
                const SizedBox(height: 4),
                _bagliCihazlar(),
                const SizedBox(height: 4),
                _mesajGirisi(),
                const SizedBox(height: 4),
                Expanded(flex: 3, child: _mesajListesi()),
                const SizedBox(height: 4),
                Expanded(flex: 2, child: _logAlani()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Üst kısım: takma ad, durum ve Başlat/Durdur butonları
  Widget _ustBilgi() {
    final renk = !_servis.calisiyor
        ? Colors.grey
        : (_servis.baglilar.isEmpty ? Colors.orange : Colors.green);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _servis.takmaAd.isEmpty ? '...' : _servis.takmaAd,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  Row(
                    children: [
                      Icon(Icons.circle, size: 12, color: renk),
                      const SizedBox(width: 6),
                      Text(_servis.durumMetni),
                    ],
                  ),
                ],
              ),
            ),
            _servis.calisiyor
                ? FilledButton.tonal(onPressed: _servis.durdur, child: const Text('Durdur'))
                : FilledButton(onPressed: _baslat, child: const Text('Başlat')),
          ],
        ),
      ),
    );
  }

  /// Sahte moddayken gerçek bağlantıyla karıştırılmasın diye turuncu bant
  Widget _sahteModBandi() {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.orange.shade100,
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Text(
        'TEST MODU: sahte cihazlar kullanılıyor (gerçek bağlantı yok)',
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }

  /// Reddedilen izinler ve kapalı GPS/Bluetooth için kırmızı uyarı kutusu
  Widget _izinUyarilari() {
    final izin = _izinler;
    // Sahte modda izinler önemsiz, uyarı gösterme
    if (izin == null || _servis.sahteMod) return const SizedBox.shrink();

    final satirlar = <String>[
      for (final ad in izin.reddedilenler) 'İzin verilmedi: $ad',
      if (!izin.konumServisiAcik) 'Konum servisi (GPS) kapalı – açın',
      if (!izin.bluetoothAcik) 'Bluetooth kapalı – açın',
    ];
    if (satirlar.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        border: Border.all(color: Colors.red),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final s in satirlar)
            Text('⚠ $s', style: TextStyle(color: Colors.red.shade900)),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => _izinleriKontrolEt(iste: true),
                child: const Text('Tekrar iste'),
              ),
              TextButton(
                onPressed: openAppSettings,
                child: const Text('Uygulama ayarları'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Bağlı cihazların listesi (takma adlarıyla)
  Widget _bagliCihazlar() {
    if (_servis.baglilar.isEmpty) {
      return const Text('Bağlı cihaz yok', style: TextStyle(color: Colors.grey));
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final e in _servis.baglilar.entries)
          Chip(
            avatar: const Icon(Icons.phone_android, size: 18),
            label: Text(e.value),
            visualDensity: VisualDensity.compact,
          ),
      ],
    );
  }

  /// Metin kutusu + Gönder butonu
  Widget _mesajGirisi() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _mesajKutusu,
            decoration: const InputDecoration(
              hintText: 'Mesaj yaz...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _gonder(),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _gonder, child: const Text('Gönder')),
      ],
    );
  }

  /// Gelen/giden mesajlar: en yenisi en altta
  Widget _mesajListesi() {
    final mesajlar = _servis.mesajlar;
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.black12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: mesajlar.isEmpty
          ? const Center(child: Text('Henüz mesaj yok', style: TextStyle(color: Colors.grey)))
          : ListView.builder(
              // reverse: yeni mesaj gelince liste kendiliğinden en altta kalır
              reverse: true,
              padding: const EdgeInsets.all(6),
              itemCount: mesajlar.length,
              itemBuilder: (context, i) {
                final m = mesajlar[mesajlar.length - 1 - i];
                return Align(
                  alignment: m.benden ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: m.benden ? Colors.green.shade100 : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${m.benden ? 'Ben' : m.gonderen} · ${saatMetni(m.zaman)}',
                          style: const TextStyle(fontSize: 11, color: Colors.black54),
                        ),
                        Text(m.metin),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }

  /// Kaydırılabilir log alanı + kopyala/temizle butonları
  Widget _logAlani() {
    final loglar = _servis.loglar;
    return Container(
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Log', style: TextStyle(color: Colors.white70)),
              ),
              IconButton(
                tooltip: 'Panoya kopyala',
                icon: const Icon(Icons.copy, color: Colors.white70, size: 20),
                onPressed: _loguKopyala,
              ),
              IconButton(
                tooltip: 'Temizle',
                icon: const Icon(Icons.delete_outline, color: Colors.white70, size: 20),
                onPressed: _servis.loglariTemizle,
              ),
            ],
          ),
          Expanded(
            child: ListView.builder(
              reverse: true, // en yeni satır en altta görünür
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              itemCount: loglar.length,
              itemBuilder: (context, i) {
                final satir = loglar[loglar.length - 1 - i];
                final hata = satir.contains('HATA');
                return Text(
                  satir,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: hata ? Colors.redAccent : Colors.greenAccent,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
