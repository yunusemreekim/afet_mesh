import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'mesh_transport.dart';

/// Emülatörde test için sahte bağlantı katmanı.
///
/// - 3 sahte cihaz "bulunur" ve birkaç saniye içinde bağlanır.
/// - Gönderilen mesajı, o cihazdan gelmiş gibi geri yansıtır (yankı).
/// - Arada rastgele bir cihaz kopar, bir süre sonra geri bağlanır.
/// Hiçbir radyo/izin kullanmaz.
class FakeTransport extends MeshTransport {
  // Sahte cihazlar: endpointId -> takma ad
  static const Map<String, String> sahteCihazlar = {
    'sahte-1': 'Sahte-Ali',
    'sahte-2': 'Sahte-Ayşe',
    'sahte-3': 'Sahte-Mehmet',
  };

  /// Rastgele bağlanma/kopma kontrolünün aralığı (testte uzatılabilir)
  final Duration kaosAraligi;

  FakeTransport({this.kaosAraligi = const Duration(seconds: 5)});

  final Random _rastgele = Random();

  bool _calisiyor = false;

  /// Şu an bağlı sahte cihazların id'leri
  final Set<String> _baglilar = {};

  /// Bekleyen tüm zamanlayıcılar (durdurunca hepsi iptal edilir)
  final List<Timer> _zamanlayicilar = [];

  /// Belirli aralıklarla rastgele bağlanma/kopma üreten zamanlayıcı
  Timer? _kaosZamanlayici;

  @override
  String get ad => 'Sahte';

  @override
  bool get izinGerektirir => false;

  @override
  Future<bool> baslat(String takmaAd) async {
    if (_calisiyor) return true;
    _calisiyor = true;
    _log('[SAHTE] Başladı, ${sahteCihazlar.length} sahte cihaz aranıyor');

    // Her sahte cihaz 1-4 sn içinde bulunup bağlansın
    for (final id in sahteCihazlar.keys) {
      _sonra(Duration(milliseconds: 1000 + _rastgele.nextInt(3000)), () => _baglan(id));
    }

    // Her [kaosAraligi]'nda bir (varsayılan 5 sn), %30 ihtimalle rastgele bir
    // cihazın durumunu değiştir: bağlıysa kopar, kopuksa bağla
    _kaosZamanlayici = Timer.periodic(kaosAraligi, (_) {
      if (_rastgele.nextDouble() > 0.3) return;
      final ids = sahteCihazlar.keys.toList();
      final id = ids[_rastgele.nextInt(ids.length)];
      if (_baglilar.contains(id)) {
        _kopar(id);
      } else {
        _baglan(id);
      }
    });
    return true;
  }

  @override
  Future<void> durdur() async {
    if (!_calisiyor) return; // zaten durmuş
    _calisiyor = false;
    _kaosZamanlayici?.cancel();
    _kaosZamanlayici = null;
    for (final t in _zamanlayicilar) {
      t.cancel();
    }
    _zamanlayicilar.clear();
    _baglilar.clear();
    _log('[SAHTE] Durdu');
  }

  /// Gönderilen mesajı 0.5-1.5 sn sonra aynı cihazdan geliyormuş gibi geri yolla.
  @override
  Future<void> gonder(String id, Uint8List veri) async {
    if (!_baglilar.contains(id)) {
      throw StateError('Sahte cihaz bağlı değil: $id');
    }
    // Gerçek akışı taklit etmek için metni çözüp tekrar UTF-8 byte'a çeviriyoruz,
    // böylece üst katmandaki UTF-8 çözme kodu da test edilmiş olur.
    final metin = utf8.decode(veri);
    final yanit = Uint8List.fromList(utf8.encode('Yankı: $metin'));

    _sonra(Duration(milliseconds: 500 + _rastgele.nextInt(1000)), () {
      // Bu arada kopmuşsa yankı gelmez (gerçekteki gibi)
      if (_baglilar.contains(id)) onVeriGeldi?.call(id, yanit);
    });
  }

  // ---------------------------------------------------------------------------
  // Yardımcılar
  // ---------------------------------------------------------------------------

  void _baglan(String id) {
    if (!_calisiyor || _baglilar.contains(id)) return;
    final ad = sahteCihazlar[id]!;
    _log('[SAHTE] Bulundu: $ad');
    _log('[SAHTE] Bağlantı isteği: $ad');
    _baglilar.add(id);
    _log('BAĞLANDI: $ad');
    onBaglandi?.call(id, ad);
  }

  void _kopar(String id) {
    if (!_baglilar.remove(id)) return;
    _log('KOPTU: ${sahteCihazlar[id]}');
    onKoptu?.call(id);
    // 3-8 sn sonra geri gelsin
    _sonra(Duration(milliseconds: 3000 + _rastgele.nextInt(5000)), () => _baglan(id));
  }

  /// İptal edilebilir gecikmeli işlem
  void _sonra(Duration sure, void Function() islem) {
    late final Timer t;
    t = Timer(sure, () {
      _zamanlayicilar.remove(t);
      if (_calisiyor) islem();
    });
    _zamanlayicilar.add(t);
  }

  void _log(String metin) => onLog?.call(metin);
}
