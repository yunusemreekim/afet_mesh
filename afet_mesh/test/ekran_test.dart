import 'package:afet_mesh/data/konum.dart';
import 'package:afet_mesh/data/mesaj.dart';
import 'package:afet_mesh/data/mesaj_kaydi.dart';
import 'package:afet_mesh/data/sos_durumu.dart';
import 'package:afet_mesh/data/toplanma_alani.dart';
import 'package:afet_mesh/screens/bicim.dart';
import 'package:afet_mesh/screens/mesajlar_ekrani.dart';
import 'package:afet_mesh/screens/sos_butonu.dart';
import 'package:afet_mesh/screens/tema.dart';
import 'package:afet_mesh/screens/yakindakiler_ekrani.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Ekranı temalı bir MaterialApp içine koyar
Widget sarmala(Widget ekran) => MaterialApp(
      theme: temaOlustur(Brightness.light),
      home: Scaffold(body: ekran),
    );

MesajKaydi mesaj(String icerik, {required bool benden}) => MesajKaydi(
      mesaj: Mesaj.yeni(
        tip: MesajTipi.MESAJ,
        gonderenId: benden ? 'ben' : 'ayse',
        gonderenAd: benden ? 'Ben' : 'Ayşe',
        icerik: icerik,
      ).copyWith(ttl: 7),
      benden: benden,
      uzerinden: benden ? null : 'Ali',
      alinma: DateTime.now(),
    );

void main() {
  group('SOS butonu', () {
    testWidgets('2 saniyeden önce bırakılırsa tetiklenmez', (tester) async {
      var sayac = 0;
      await tester.pumpWidget(sarmala(Center(child: SosButonu(onTetiklendi: () => sayac++))));

      final parmak = await tester.startGesture(tester.getCenter(find.byType(SosButonu)));
      await tester.pump(); // animasyon bu karede başlar (t = 0)
      await tester.pump(const Duration(milliseconds: 1500));
      expect(sayac, 0, reason: '1,5 sn basılı: henüz tetiklenmemeli');

      await parmak.up(); // erken bıraktı
      await tester.pump(const Duration(seconds: 3));
      expect(sayac, 0, reason: 'bırakıldıktan sonra da tetiklenmemeli');
    });

    testWidgets('2 saniye basılı tutulunca bir kez tetiklenir', (tester) async {
      var sayac = 0;
      await tester.pumpWidget(sarmala(Center(child: SosButonu(onTetiklendi: () => sayac++))));

      final parmak = await tester.startGesture(tester.getCenter(find.byType(SosButonu)));
      await tester.pump(); // animasyon bu karede başlar (t = 0)
      await tester.pump(const Duration(milliseconds: 1900));
      expect(sayac, 0);
      await tester.pump(const Duration(milliseconds: 200)); // toplam 2,1 sn
      expect(sayac, 1);
      await parmak.up();
      await tester.pump(const Duration(seconds: 1));
      expect(sayac, 1);
    });
  });

  group('Mesajlar ekranı', () {
    testWidgets('kendi mesajım sağda, diğerleri solda; adım bilgisi görünür', (tester) async {
      await tester.pumpWidget(sarmala(MesajlarEkrani(
        mesajlar: [mesaj('Onun mesajı', benden: false), mesaj('Benim mesajım', benden: true)],
        bagliSayisi: 1,
        onGonder: (_) async => true,
      )));

      final genislik = tester.getSize(find.byType(MesajlarEkrani)).width;
      expect(tester.getCenter(find.text('Benim mesajım')).dx, greaterThan(genislik / 2));
      expect(tester.getCenter(find.text('Onun mesajı')).dx, lessThan(genislik / 2));
      expect(find.textContaining('4 adım · Ali üzerinden'), findsOneWidget);
    });

    testWidgets('aynı olayın SOS tekrarları tek olay kartı olarak görünür', (tester) async {
      MesajKaydi sos(int dk) => MesajKaydi(
            mesaj: Mesaj(
              id: 'sos-$dk',
              olayId: 'olay-1',
              tip: MesajTipi.SOS,
              gonderenId: 'mehmet',
              gonderenAd: 'Mehmet',
              icerik: 'SOS',
              zaman: DateTime.utc(2026, 12, 6, 12, dk),
              ttl: 8,
            ),
            benden: false,
            alinma: DateTime.now(),
          );
      await tester.pumpWidget(sarmala(MesajlarEkrani(
        mesajlar: [sos(0), sos(1), sos(2)],
        bagliSayisi: 1,
        onGonder: (_) async => true,
      )));
      expect(find.text('Mehmet SOS gönderdi'), findsOneWidget);
    });

    testWidgets('gönderince kutu temizlenir', (tester) async {
      String? giden;
      await tester.pumpWidget(sarmala(MesajlarEkrani(
        mesajlar: const [],
        bagliSayisi: 1,
        onGonder: (m) async {
          giden = m;
          return true;
        },
      )));
      await tester.enterText(find.byType(TextField), 'Çığ düştü');
      await tester.tap(find.byTooltip('Gönder'));
      await tester.pump();
      expect(giden, 'Çığ düştü');
      expect(find.text('Çığ düştü'), findsNothing);
    });
  });

  group('Yakındakiler ekranı', () {
    testWidgets('liste boşsa "Yakında yardım bekleyen kimse yok."', (tester) async {
      await tester.pumpWidget(sarmala(const YakindakilerEkrani(
        sosler: [],
        benimKonumum: null,
        baglilar: [],
        gecmisCihazlar: [],
      )));
      expect(find.text('Yakında yardım bekleyen kimse yok.'), findsOneWidget);
    });

    testWidgets('SOS kartında uzaklık ve yön görünür', (tester) async {
      const ben = Konum(41.0, 29.0);
      final dogu500 = ben.kaydir(500, 90);
      final sos = SosDurumu(
        olayId: 'o',
        gonderenId: 'm',
        gonderenAd: 'Mehmet',
        konum: dogu500,
        pil: 54,
        sonGuncelleme: DateTime.now().toUtc().subtract(const Duration(minutes: 2)),
        adim: 3,
        guvende: false,
        tekrarSayisi: 2,
      );
      await tester.pumpWidget(sarmala(YakindakilerEkrani(
        sosler: [sos],
        benimKonumum: ben,
        baglilar: const ['Ali'],
        gecmisCihazlar: const [],
      )));
      expect(find.text('Mehmet'), findsOneWidget);
      expect(find.text(Bicim.mesafe(ben.mesafe(dogu500))), findsOneWidget); // ~500 m
      expect(find.text('D'), findsOneWidget); // doğu
      expect(find.textContaining('pil %54 · 2 dk önce · 3 adım'), findsOneWidget);
      expect(find.text('Yakında yardım bekleyen kimse yok.'), findsNothing);
    });

    testWidgets('5 dk\'dır haber gelmeyen SOS "Sinyal kesildi" olarak kalır (silinmez)', (tester) async {
      final sos = SosDurumu(
        olayId: 'o',
        gonderenId: 'm',
        gonderenAd: 'Mehmet',
        konum: null,
        pil: 40,
        sonGuncelleme: DateTime.now().toUtc().subtract(const Duration(minutes: 7)),
        adim: 2,
        guvende: false,
        tekrarSayisi: 5,
      );
      expect(sos.sinyalKesildi(), isTrue);
      await tester.pumpWidget(sarmala(YakindakilerEkrani(
        sosler: [sos],
        benimKonumum: null,
        baglilar: const [],
        gecmisCihazlar: const [],
      )));
      expect(find.text('Mehmet'), findsOneWidget);
      expect(find.text('Sinyal kesildi · son konum 7 dk önce'), findsOneWidget);
    });

    testWidgets('en yakın 3 toplanma alanı uzaklıkla görünür', (tester) async {
      const ben = Konum(41.0, 29.0);
      ToplanmaAlani alan(int id, double metre) {
        final k = ben.kaydir(metre, 0);
        return ToplanmaAlani(id: id, ad: 'Alan $id (örnek)', enlem: k.enlem, boylam: k.boylam);
      }

      await tester.pumpWidget(sarmala(YakindakilerEkrani(
        sosler: const [],
        benimKonumum: ben,
        baglilar: const [],
        gecmisCihazlar: const [],
        toplanmaAlanlari: [alan(1, 3000), alan(2, 300), alan(3, 9000), alan(4, 1200)],
      )));
      expect(find.text('Alan 2 (örnek)'), findsOneWidget);
      expect(find.text('Alan 4 (örnek)'), findsOneWidget);
      expect(find.text('Alan 1 (örnek)'), findsOneWidget);
      expect(find.text('Alan 3 (örnek)'), findsNothing); // 4. sırada: gösterilmez
      expect(find.text(Bicim.mesafe(ben.mesafe(alan(2, 300).konum))), findsOneWidget);
    });
  });

  group('Biçim', () {
    test('yön adları', () {
      expect(Bicim.yonAdi(0), 'K');
      expect(Bicim.yonAdi(44), 'KD');
      expect(Bicim.yonAdi(90), 'D');
      expect(Bicim.yonAdi(200), 'G');
      expect(Bicim.yonAdi(350), 'K');
    });

    test('yön hesabı: kuzeydeki nokta ~0°, batıdaki ~270°', () {
      const ben = Konum(41.0, 29.0);
      expect(Bicim.yonDerece(ben, ben.kaydir(300, 0)), closeTo(0, 1));
      expect(Bicim.yonDerece(ben, ben.kaydir(300, 270)), closeTo(270, 1));
    });

    test('mesafe ve geçen süre', () {
      expect(Bicim.mesafe(540), '540 m');
      expect(Bicim.mesafe(1234), '1,2 km');
      final simdi = DateTime(2026, 1, 1, 12);
      expect(Bicim.gecenSure(simdi.subtract(const Duration(seconds: 12)), simdi: simdi), '12 sn önce');
      expect(Bicim.gecenSure(simdi.subtract(const Duration(minutes: 2)), simdi: simdi), '2 dk önce');
    });
  });
}
