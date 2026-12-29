import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'mesaj.dart';
import 'mesaj_kaydi.dart';
import 'toplanma_alani.dart';

/// Bir cihazın (komşunun) son görülme bilgisi
class CihazKaydi {
  final String ad; // takma ad (endpointId her oturumda değiştiği için anahtar bu)
  final String? sonEndpointId;
  final DateTime ilkGorulme;
  final DateTime sonGorulme;
  final bool bagli;

  CihazKaydi({
    required this.ad,
    this.sonEndpointId,
    required this.ilkGorulme,
    required this.sonGorulme,
    required this.bagli,
  });
}

/// Uygulamanın tek SQLite veritabanı (singleton).
///
/// Kullanım: `await DatabaseHelper.instance.ac();` sonra metotlar.
/// Testlerde [ac] metoduna sqflite_common_ffi fabrikası ve geçici bir dosya
/// yolu verilir; böylece aynı kod bilgisayarda da çalışır.
class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  static const String dosyaAdi = 'afet_mesh.db';

  /// Şemanın güncel sürümü. Şema değişince bunu artırıp [_gocler]'e
  /// yeni bir adım ekleyin; eski telefonlarda onUpgrade sadece eksik adımları çalıştırır.
  static const int surum = 1;

  Database? _db;
  String? _yol;

  Database get _vt {
    final db = _db;
    if (db == null) throw StateError('Veritabanı açılmadı: önce ac() çağırın');
    return db;
  }

  bool get acikMi => _db != null;

  /// Veritabanını açar (zaten açıksa bir şey yapmaz).
  Future<void> ac({String? yol, DatabaseFactory? fabrika}) async {
    yol ??= p.join(await getDatabasesPath(), dosyaAdi);
    if (_db != null && _yol == yol) return;
    await kapat();

    final f = fabrika ?? databaseFactory;
    _db = await f.openDatabase(
      yol,
      options: OpenDatabaseOptions(
        version: surum,
        // İlk kurulum: 0. sürümden güncel sürüme kadar tüm adımlar
        onCreate: (db, yeniSurum) => _gocUygula(db, 0, yeniSurum),
        // Güncelleme: sadece eski sürümden sonraki adımlar
        onUpgrade: _gocUygula,
      ),
    );
    _yol = yol;
  }

  Future<void> kapat() async {
    await _db?.close();
    _db = null;
    _yol = null;
  }

  // ---------------------------------------------------------------------------
  // Şema ve sürüm geçişleri
  // ---------------------------------------------------------------------------

  /// [eski] sürümden [yeni] sürüme kadar olan adımları sırayla uygular.
  static Future<void> _gocUygula(Database db, int eski, int yeni) async {
    for (var s = eski + 1; s <= yeni; s++) {
      final adim = _gocler[s];
      if (adim != null) await adim(db);
    }
  }

  /// Sürüm numarası -> o sürüme geçerken çalışacak SQL'ler.
  /// Örnek: ileride sütun eklemek için `2: (db) async { await db.execute('ALTER TABLE ...'); }`
  static final Map<int, Future<void> Function(Database)> _gocler = {
    1: (db) async {
      // Gelen ve gönderilen bütün mesajlar
      await db.execute('''
        CREATE TABLE mesajlar (
          id          TEXT PRIMARY KEY,        -- mesaj UUID (ağda tekil)
          olay_id     TEXT,                    -- aynı SOS olayının mesajları
          tip         TEXT NOT NULL,           -- SOS | MESAJ | GUVENDEYIM
          gonderen_id TEXT NOT NULL,
          gonderen_ad TEXT NOT NULL,
          icerik      TEXT NOT NULL,
          enlem       REAL,
          boylam      REAL,
          pil         INTEGER,
          zaman       TEXT NOT NULL,           -- yazıldığı an, ISO8601 UTC
          ttl         INTEGER NOT NULL,        -- bize ulaştığındaki ttl
          adim        INTEGER NOT NULL,        -- kaç adımda geldi (benimse 0)
          benden      INTEGER NOT NULL,        -- 1: bu cihazda yazıldı
          uzerinden   TEXT,                    -- hangi komşu üzerinden geldi
          alinma      TEXT NOT NULL,           -- bu cihaza ulaştığı an, ISO8601 UTC
          senkronize  INTEGER NOT NULL DEFAULT 0 -- 1: sunucuya gönderildi
        )
      ''');
      await db.execute('CREATE INDEX ix_mesajlar_alinma ON mesajlar(alinma)');
      await db.execute('CREATE INDEX ix_mesajlar_olay ON mesajlar(olay_id)');

      // Komşu cihazlar ve son görülme zamanları
      await db.execute('''
        CREATE TABLE cihazlar (
          ad               TEXT PRIMARY KEY,   -- takma ad
          son_endpoint_id  TEXT,
          ilk_gorulme      TEXT NOT NULL,
          son_gorulme      TEXT NOT NULL,
          bagli            INTEGER NOT NULL DEFAULT 0
        )
      ''');

      // Toplanma alanları (Aşama 4+'ta doldurulacak)
      await db.execute('''
        CREATE TABLE toplanma_alanlari (
          id        INTEGER PRIMARY KEY AUTOINCREMENT,
          ad        TEXT NOT NULL,
          enlem     REAL NOT NULL,
          boylam    REAL NOT NULL,
          aciklama  TEXT
        )
      ''');
    },
  };

  // ---------------------------------------------------------------------------
  // Mesajlar
  // ---------------------------------------------------------------------------

  /// Mesajı kaydeder. Aynı id zaten varsa eklemez ve false döner.
  Future<bool> mesajKaydet(MesajKaydi k) async {
    final m = k.mesaj;
    // INSERT ile changes() arasına başka bir yazma girmesin diye tek transaction
    return _vt.transaction((txn) async {
      await txn.rawInsert(
        // OR IGNORE: aynı id (PRIMARY KEY) tekrar gelirse sessizce atla
        '''INSERT OR IGNORE INTO mesajlar
           (id, olay_id, tip, gonderen_id, gonderen_ad, icerik, enlem, boylam, pil,
            zaman, ttl, adim, benden, uzerinden, alinma, senkronize)
           VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)''',
        [
          m.id, m.olayId, m.tip.name, m.gonderenId, m.gonderenAd, m.icerik,
          m.enlem, m.boylam, m.pil, m.zaman.toUtc().toIso8601String(), m.ttl,
          k.adim, k.benden ? 1 : 0, k.uzerinden, k.alinma.toUtc().toIso8601String(),
          k.senkronize ? 1 : 0,
        ],
      );
      // Çakışma olduysa (id zaten vardı) etkilenen satır sayısı 0'dır
      final degisen = Sqflite.firstIntValue(await txn.rawQuery('SELECT changes()'));
      return (degisen ?? 0) > 0;
    });
  }

  /// Son [limit] mesaj, eskiden yeniye (ekranda alt alta göstermek için).
  Future<List<MesajKaydi>> sonMesajlar({int limit = 200}) async {
    final satirlar = await _vt.query('mesajlar', orderBy: 'alinma DESC, rowid DESC', limit: limit);
    return satirlar.reversed.map(_satirdanKayit).toList();
  }

  /// Son [limit] mesajın id'leri, ESKİDEN YENİYE sıralı. Router hafızasını
  /// doldururken bu sıra önemli: kapasite aşılırsa en eskisi silinir.
  Future<List<String>> sonMesajIdleri({int limit = 1000}) async {
    final satirlar = await _vt.query('mesajlar',
        columns: ['id'], orderBy: 'alinma DESC, rowid DESC', limit: limit);
    return satirlar.reversed.map((s) => s['id'] as String).toList();
  }

  /// Son [sure] içindeki SOS ve GUVENDEYIM mesajları (aktif SOS listesini
  /// açılışta yeniden kurmak için), eskiden yeniye.
  Future<List<MesajKaydi>> sosMesajlari({Duration sure = const Duration(hours: 24)}) async {
    final sinir = DateTime.now().toUtc().subtract(sure).toIso8601String();
    final satirlar = await _vt.query(
      'mesajlar',
      where: "tip IN ('SOS', 'GUVENDEYIM') AND alinma >= ?",
      whereArgs: [sinir],
      orderBy: 'alinma ASC, rowid ASC',
    );
    return satirlar.map(_satirdanKayit).toList();
  }

  Future<int> mesajSayisi() async =>
      Sqflite.firstIntValue(await _vt.rawQuery('SELECT COUNT(*) FROM mesajlar')) ?? 0;

  // ---------------------------------------------------------------------------
  // Senkronizasyon (Aşama 5)
  // ---------------------------------------------------------------------------

  /// Sunucuya henüz gönderilmemiş mesajlar (benimkiler VE mesh'ten aldıklarım),
  /// eskiden yeniye. [limit] tek istekte gönderilecek en fazla mesaj.
  Future<List<MesajKaydi>> senkronizeEdilmemisler({int limit = 200}) async {
    final satirlar = await _vt.query('mesajlar',
        where: 'senkronize = 0', orderBy: 'alinma ASC, rowid ASC', limit: limit);
    return satirlar.map(_satirdanKayit).toList();
  }

  Future<int> senkronizeEdilmemisSayisi() async =>
      Sqflite.firstIntValue(await _vt.rawQuery('SELECT COUNT(*) FROM mesajlar WHERE senkronize = 0')) ?? 0;

  /// Sunucu kabul etti: bu mesajlar bir daha gönderilmesin
  Future<void> senkronizeIsaretle(List<String> idler) async {
    if (idler.isEmpty) return;
    final soruIsaretleri = List.filled(idler.length, '?').join(',');
    await _vt.rawUpdate('UPDATE mesajlar SET senkronize = 1 WHERE id IN ($soruIsaretleri)', idler);
  }

  // ---------------------------------------------------------------------------
  // Toplanma alanları
  // ---------------------------------------------------------------------------

  /// Sunucudan inen listeyi yazar: eski liste tamamen yenisiyle değişir.
  Future<void> toplanmaAlanlariniYaz(List<ToplanmaAlani> alanlar) async {
    await _vt.transaction((txn) async {
      await txn.delete('toplanma_alanlari');
      for (final a in alanlar) {
        await txn.insert('toplanma_alanlari', a.toMap());
      }
    });
  }

  Future<List<ToplanmaAlani>> toplanmaAlanlari() async {
    final satirlar = await _vt.query('toplanma_alanlari', orderBy: 'id');
    return satirlar.map(ToplanmaAlani.fromMap).toList();
  }

  MesajKaydi _satirdanKayit(Map<String, Object?> s) {
    final mesaj = Mesaj(
      id: s['id'] as String,
      olayId: s['olay_id'] as String?,
      tip: MesajTipi.values.firstWhere((t) => t.name == s['tip'], orElse: () => MesajTipi.MESAJ),
      gonderenId: s['gonderen_id'] as String,
      gonderenAd: s['gonderen_ad'] as String,
      icerik: s['icerik'] as String,
      enlem: (s['enlem'] as num?)?.toDouble(),
      boylam: (s['boylam'] as num?)?.toDouble(),
      pil: s['pil'] as int?,
      zaman: DateTime.parse(s['zaman'] as String),
      ttl: s['ttl'] as int,
    );
    return MesajKaydi(
      mesaj: mesaj,
      benden: s['benden'] == 1,
      uzerinden: s['uzerinden'] as String?,
      alinma: DateTime.parse(s['alinma'] as String).toLocal(),
      senkronize: s['senkronize'] == 1,
    );
  }

  // ---------------------------------------------------------------------------
  // Cihazlar
  // ---------------------------------------------------------------------------

  /// Bir cihaz bağlandı/koptu: yoksa ekle, varsa son görülme ve durumu güncelle.
  Future<void> cihazGoruldu(String ad, {required bool bagli, String? endpointId}) async {
    final simdi = DateTime.now().toUtc().toIso8601String();
    await _vt.rawInsert(
      // UPSERT: ad zaten varsa ilk_gorulme'ye dokunmadan güncelle
      '''INSERT INTO cihazlar (ad, son_endpoint_id, ilk_gorulme, son_gorulme, bagli)
         VALUES (?, ?, ?, ?, ?)
         ON CONFLICT(ad) DO UPDATE SET
           son_endpoint_id = COALESCE(excluded.son_endpoint_id, son_endpoint_id),
           son_gorulme = excluded.son_gorulme,
           bagli = excluded.bagli''',
      [ad, endpointId, simdi, simdi, bagli ? 1 : 0],
    );
  }

  /// Uygulama açılırken / durdurulunca: kimse bağlı değil
  Future<void> tumCihazlarKopuk() async {
    await _vt.update('cihazlar', {'bagli': 0});
  }

  Future<List<CihazKaydi>> cihazlar() async {
    final satirlar = await _vt.query('cihazlar', orderBy: 'son_gorulme DESC');
    return satirlar
        .map((s) => CihazKaydi(
              ad: s['ad'] as String,
              sonEndpointId: s['son_endpoint_id'] as String?,
              ilkGorulme: DateTime.parse(s['ilk_gorulme'] as String),
              sonGorulme: DateTime.parse(s['son_gorulme'] as String),
              bagli: s['bagli'] == 1,
            ))
        .toList();
  }
}
