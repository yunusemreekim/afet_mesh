# Afet Mesh — Sunucu (ASP.NET Core Web API + EF Core + MSSQL)

## Gerekenler
- .NET SDK 10
- SQL Server (bu bilgisayarda **SQL Server 2025 Express**, örnek adı `.\SQLEXPRESS`)

## Yerel ayarlar
Proje kökünden PowerShell ile sunucu klasörüne geçin. İlk kurulumda örnek dosyayı kopyalayın.

~~~powershell
cd server
if (!(Test-Path AfetMesh.Api/appsettings.Development.json)) {
    Copy-Item AfetMesh.Api/appsettings.Development.example.json AfetMesh.Api/appsettings.Development.json
}
~~~

Oluşan dosyada SQL Server adresini kontrol edin ve **Panel → IlkAdminSifresi** için kendinize özgü güçlü bir parola belirleyin. Bu dosya Git tarafından yok sayılır. Örnek dosyaya gerçek parola yazmayın.

## Çalıştırma
Sunucu klasöründe aşağıdaki komutu çalıştırın.

~~~powershell
dotnet run --project AfetMesh.Api --launch-profile http
~~~
- Açılışta migration'lar kendiliğinden uygulanır: `AfetMesh` veritabanı ve 5 örnek
  toplanma alanı yoksa oluşur.
- Web paneli: http://localhost:5080/
- Swagger: http://localhost:5080/swagger
- Emülatördeki uygulama sunucuya `http://10.0.2.2:5080` ile ulaşır (varsayılan).
- Gerçek telefon: telefon ve bilgisayar aynı Wi-Fi'da olmalı. Uygulamada
  Ayarlar › Sunucu adresi'ne bilgisayarın yerel IP'sini yazın (ör. `http://192.168.1.20:5080`).
  Windows Güvenlik Duvarı ilk çalıştırmada izin sorarsa "Özel ağ" için izin verin.

## Testler
```powershell
cd D:\Projeler\afet_mash\server
dotnet test
```
Testler gerçek SQL Server'da her test sınıfı için geçici bir veritabanı
(`AfetMeshTest_<guid>`) açar ve sonunda siler. Başka bir sunucu için
`AFETMESH_TEST_SQL` ortam değişkenini ayarlayın.

## Migration (şema değişirse)
```powershell
dotnet ef migrations add YeniDegisiklik --project AfetMesh.Api
```
(`dotnet-ef` aracı `dotnet-tools.json` içinde; ilk seferde `dotnet tool restore`.)

## Panel girişi ve roller
Panel (http://localhost:5080/) kullanıcı adı + şifreyle açılır (çerez tabanlı oturum,
`wwwroot/giris.html`). Şifreler `PasswordHasher` ile hash'lenip `PanelKullanicilari`
tablosunda saklanır; ASP.NET Identity kullanılmıyor.

- **İlk admin:** Sunucu açılırken hiç Admin yoksa `admin` hesabı oluşturulur.
  Şifresi `AfetMesh.Api/appsettings.Development.json` → `Panel:IlkAdminSifresi`
  alanından alınır. İlk kurulumdan sonra ayarı değiştirmek mevcut hesabın parolasını değiştirmez.
- **Roller:**
  - `Operator`: haritayı, SOS'ları ve mesajları görür; "Ulaşıldı" ve "İlgileniyorum / Bırak" der.
  - `Admin`: bunlara ek olarak panel hesabı ekler/siler (Hesaplar sekmesi) ve telefon
    kullanıcısını banlar / banını kaldırır (kişi kartında). Kendi hesabını ve son kalan
    admini silemez.
- **Otomatik kaybolma:** Ulaşılan ya da "güvendeyim" diyen SOS'lar kapandıktan,
  normal mesajlar sunucuya gelişlerinden `Panel:GizlemeDakika` (varsayılan 30) dakika sonra
  panelden kalkar. Hiçbir şey silinmez: "Geçmişi göster" (`?gecmis=true`) ile geri gelir.
  Bir operatörün ilgilendiği kişi ("İletişimdeki telefonlar") hiç gizlenmez.
- **Ban:** Banlı kişinin normal mesajları sunucuda kaydedilmez (toplu yükleme
  cevabında `engellendi` sayılır) ve telefonlar `GET /api/banlilar` listesini indirip
  mesh'te de iletmez. Banlı kişinin **SOS'u ve Güvendeyim'i her zaman** kaydedilir ve iletilir
  (Güvendeyim engellenseydi kurtulan kişi SOS'unu kapatamaz, ekip onu boşuna arardı).

Telefonların kullandığı uçlar (aşağıda "açık") giriş istemez. Diğer her `/api/...`
ucu oturum yoksa **401**, yetki yoksa **403** döner (yönlendirme yapmaz).

## Uç noktalar
| Yöntem | Yol | Erişim | Açıklama |
|---|---|---|---|
| POST | /api/kullanicilar | açık | Cihaz kaydı (varsa adı güncellenir) |
| GET | /api/toplanma-alanlari | açık | Toplanma alanları |
| POST | /api/mesajlar/toplu | açık | Toplu mesaj yükleme, idempotent. Cevap: `{yeni, tekrar, gecersiz, engellendi}` |
| GET | /api/banlilar | açık | Banlı gonderenId listesi: `["id1","id2"]` |
| POST | /api/panel/giris | açık | `{"kullaniciAdi":"admin","sifre":"..."}` → oturum çerezi |
| POST | /api/panel/cikis | açık | Oturumu kapatır |
| GET | /api/panel/ben | giriş | Oturumdaki hesap `{id, kullaniciAdi, rol, olusturma}` |
| GET | /api/panel/hesaplar | admin | Panel hesapları |
| POST | /api/panel/hesaplar | admin | `{"kullaniciAdi":"ali","sifre":"en az 6","rol":"Operator"}` |
| DELETE | /api/panel/hesaplar/{id} | admin | Hesap siler (kendisi ve son admin hariç) |
| GET | /api/sos?durum=Bekliyor&gecmis=true | giriş | SOS'lar olay bazında, en güncel konumla (`durum` boşsa hepsi) |
| PUT | /api/sos/{olayId}/durum | giriş | `{"durum":"Ulasildi"}` ya da `"Bekliyor"` |
| GET | /api/mesajlar?tip=MESAJ&gonderenId=...&gecmis=true | giriş | Mesajlar sekmesi (en yeni 500) |
| GET | /api/kisiler/{gonderenId} | giriş | Kişi kartı: son konum, pil, son görülme, mesaj geçmişi, ilgilenen operatör, ban |
| POST | /api/kisiler/{gonderenId}/takip | giriş | "İlgileniyorum" (başkası ilgileniyorsa 409) |
| DELETE | /api/kisiler/{gonderenId}/takip | giriş | "Bırak" (sadece üstlenen operatör ya da admin) |
| GET | /api/takipler | giriş | "İletişimdeki telefonlar" |
| POST | /api/kisiler/{gonderenId}/ban | admin | `{"neden":"..."}` Banla |
| DELETE | /api/kisiler/{gonderenId}/ban | admin | Banı kaldır |
