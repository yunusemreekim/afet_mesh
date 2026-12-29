# Aşama 6 — Panel girişi, hesaplar, mesajlar sekmesi, takip ve ban

Bu dosya Yunus'la netleştirilen kararları içerir. CLAUDE.md'deki kurallar geçerli
(okunabilir kod, önemli yerlere Türkçe yorum, gereksiz soyutlama ve paket yok,
Flutter'da setState/ChangeNotifier, sonunda `flutter analyze` temiz).

## Kararlar

1. **Panel girişi:** Kullanıcı adı + şifre. Cookie tabanlı oturum
   (`AddAuthentication().AddCookie()`); ASP.NET Identity KULLANMA, şifre için
   `PasswordHasher<PanelKullanicisi>` yeterli. Giriş sayfası `wwwroot/giris.html`.
   `/api/...` isteklerinde oturum yoksa yönlendirme değil **401**, yetki yoksa **403** dönsün
   (cookie seçeneklerinde `Events.OnRedirectToLogin/OnRedirectToAccessDenied`).
2. **İlk admin:** Açılışta hiç Admin yoksa `admin` kullanıcısı oluşturulur; şifre
   `appsettings.Development.json` → `Panel:IlkAdminSifresi`. README'ye yaz.
3. **Roller:** `Admin` ve `Operator`.
   - Operatör: haritayı ve mesajları görür, "Ulaşıldı" der, "İlgileniyorum" der.
   - Admin: bunlara ek olarak panel hesabı ekler/siler, telefon kullanıcısı banlar/ban kaldırır.
   - Admin kendini ve son kalan admini silemez.
4. **Telefonların uç noktaları açık kalır** (telefonlar giriş yapmaz):
   `POST /api/kullanicilar`, `POST /api/mesajlar/toplu`, `GET /api/toplanma-alanlari`,
   yeni `GET /api/banlilar`. Diğer her şey (mevcut `/api/sos` dahil) giriş ister.
   Statik dosyalar açık; index.html açılışta `/api/panel/ben`'e sorar, 401 ise giris.html'e gider.
5. **Mesajlar sekmesi** (harita/SOS sekmesinin yanında): tüm mesajlar (MESAJ, SOS,
   GUVENDEYIM); tipe ve kişiye göre filtre. Gönderenin adına tıklayınca **kişi kartı** açılır:
   son bilinen konumu (haritada), pil, son görülme, mesaj geçmişi, **ilgilenen operatör**,
   "İlgileniyorum / Bırak" ve (sadece admin) "Banla / Banı kaldır" + ban nedeni.
6. **Takip ("İlgileniyorum") kişi bazında** (gonderenId). Panelde iki bölüm:
   **"İletişimdeki telefonlar"** (bir operatörün üstlendiği kişiler, üstte, operatör adıyla)
   ve **"Genel"**. Takip edilen kişi hiçbir zaman otomatik gizlenmez.
7. **Otomatik kaybolma:** "Ulaşıldı" ya da "Güvende" olan SOS'lar ve normal mesajlar
   **30 dakika** sonra ekrandan kalkar (`Panel:GizlemeDakika`, varsayılan 30).
   Hiçbir şey silinmez; panelde "Geçmişi göster" ile geri gelir. Ulaşıldı zamanı için
   Mesajlar tablosuna `DurumZamani` (nullable) ekle; `DurumGuncelleAsync` bunu da set etsin.
   Güvende zamanı = GUVENDEYIM mesajının `Zaman`'ı.
8. **Ban (sunucu + telefonlar):**
   - Sunucu: banlı gönderenin **SOS dışındaki** mesajlarını kaydetmez. Toplu yükleme cevabına
     `engellendi` sayısı ekle (telefon bunları da "gönderildi" işaretlemeli, yoksa sonsuza dek
     tekrar dener — telefon zaten 2xx'te paketin tamamını işaretliyor). **Banlı kişinin SOS'u
     her zaman kaydedilir ve panelde görünür.**
   - Ban `Kullanicilar` tablosunda: `Banli`, `BanZamani`, `BanNedeni`, `BanlayanId`.
     Banlanan kişi hiç internete çıkmamış olabilir (Kullanicilar'da satırı yok) → banlarken
     satırı oluştur, adı en son mesajından al.
   - `GET /api/banlilar` → banlı gonderenId listesi (açık uç).
   - Telefon: SyncServisi her senkronda listeyi indirir, `banlilar.json` olarak
     `api_adresi.txt`'nin yanına yazar (internetsizken de geçerli), `Set<String> banlilar`
     olarak tutar. **Eski sunucu 404 dönerse senkron başarısız SAYILMAZ** (mevcut testlerdeki
     MockClient bilinmeyen yola 404 dönüyor; testler kırılmamalı).
   - `FloodingRouter`: `Set<String> banlilar` alanı + yeni `Karar.engellendi`. Sıra:
     kendiMesajim → tekrar kontrolü → banlı ve tip != SOS ise id'yi "görüldü" kaydet ve
     `engellendi` dön (gösterme, kaydetme, iletme). SOS normal akışta devam eder.
   - Yeni enum değeri için `mesh_service.dart` ve `fake_transport.dart`'taki `switch`'lere
     dal ekle (log: "BANLI GÖNDEREN, ATILDI"). `main.dart`'ta
     `_sync.addListener(...)` ile listeyi MeshService'e (ve sahte ağdaki router'lara) aktar.

## Veritabanı

Tek yeni migration: `PanelKullanicilari` (Id, KullaniciAdi unique, SifreHash, Rol, Olusturma),
`Takipler` (GonderenId PK, PanelKullaniciId, Baslangic), `Kullanicilar`'a ban sütunları,
`Mesajlar`'a `DurumZamani`. Migration'ı elle yazma:
```powershell
cd D:\Projeler\afet_mash\server
dotnet tool restore
dotnet ef migrations add PanelGirisBanTakip --project AfetMesh.Api
```

## Test YAZMA / ÇALIŞTIRMA (Yunus'un isteği)

- Yeni test yazma, mevcut testleri düzeltme, `dotnet test` / `flutter test` çalıştırma.
  Emülatörde uçtan uca deneme ve ekran görüntüsü alma da yok; Yunus kendisi deneyecek.
- Mevcut xUnit SOS testleri girişsiz `/api/sos` çağırdığı için 401 alıp kırılacak; bu
  biliniyor, dokunma (raporda tek satırla belirt).
- Sadece şunlar temiz olsun: `dotnet build` (server klasöründe) ve `flutter analyze`.
  Migration `dotnet ef migrations add` ile oluşturulsun.

## Teslim

README'yi güncelle (admin girişi, ilk şifre, hesap ekleme). Raporda: değişen dosyalar,
ilk admin bilgisi ve Yunus'un elle denemesi için kısa bir kontrol listesi
(admin girişi, operatör ekleme, İlgileniyorum, Mesajlar sekmesi/kişi kartı, 30 dk gizleme,
banlı kişinin MESAJ'ının mesh'te iletilmemesi ama SOS'unun geçmesi).


## Sonradan yapılan düzeltme

Banlı kişinin GUVENDEYIM mesajı da SOS gibi engellenmez (sunucu `BandanMuaf`,
telefon `FloodingRouter` 4. adım). Yoksa kurtulan banlı kişi SOS'unu kapatamaz.
