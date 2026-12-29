# Afet Mesh

Afet Mesh, internet kesildiğinde yakındaki Android telefonların kısa mesajları ve SOS çağrılarını birbirine aktarmasını sağlayan bir Mobil Programlama dersi projesidir. Bir telefon sunucuya eriştiğinde kendi mesajlarıyla birlikte komşularından aldığı mesajları da yükleyebilir.

| Mobil uygulama | Sunucu | Proje belgeleri |
| --- | --- | --- |
| [Flutter ve Dart](afet_mesh/) | [ASP.NET Core, SQL Server ve web paneli](server/) | [Final raporu](Afet%20Mesh%20-%20Final%20Proje%20Raporu.docx) · [Ekran görüntüleri](docs/ekranlar/) |

## Android emülatöründe deneme

Flutter SDK ve Android SDK kurulu olmalı. Bir Android emülatörü açıp proje kökünden çalıştırın.

```powershell
cd afet_mesh
flutter pub get
flutter run
```

Emülatörde dört sanal telefon otomatik olarak devreye girer. **Ayarlar → Geliştirici** ekranında zincir veya döngülü ağ seçilebilir. Zincir modunda Zeynep'in mesajı dört adımda Ali üzerinden gelir. Fiziksel Android telefonlar için uygulama Nearby Connections kullanır.

## Sunucu ve web paneli

Yerel mesajlaşma deneyi için sunucuyu başlatmak gerekmez. Eşitlemeyi denemek için [sunucu kurulumunu](server/README.md) uygulayın. .NET 10 SDK ve SQL Server gerekir. Geliştirme ayarlarını örnek dosyadan kopyalayın ve ilk yönetici parolasını yerel dosyada belirleyin.

Panel bilgisayarda http://localhost:5080/ adresinde açılır. Android emülatöründe varsayılan sunucu adresi http://10.0.2.2:5080 olarak ayarlanmıştır.

## Testler

Proje kökünden çalıştırın. Sunucu testleri SQL Server üzerinde geçici veritabanları oluşturur.

```powershell
cd afet_mesh
flutter test
flutter analyze
cd ../server
dotnet test
```

## Deney kapsamı

Rapordaki ekran görüntüleri emülatör çalıştırmasından alınmıştır. Toplanma alanları örnek veridir. SOS yayını resmî acil çağrı merkezine bağlanmaz. Sunucu açıkken SOS koordinatları web paneline de aktarılabilir. Denemelerde yapay veriler kullanın.
