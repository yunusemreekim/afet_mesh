import 'package:material_ui/material_ui.dart';

/// Renk SADECE anlam taşır: kırmızı = SOS, yeşil = güvende, gri = pasif.
/// Geri kalan her şey nötr (gri-mavi) temadan gelir.
class AnlamRenkleri {
  // Beyaz yazıyla yüksek kontrastlı tonlar (WCAG AA üstü)
  static const Color sos = Color(0xFFC62828);
  static const Color sosKoyu = Color(0xFF8E0000); // SOS ekranı arka planı / halka
  static const Color guvende = Color(0xFF2E7D32);
  static const Color uyari = Color(0xFFE65100); // TEST MODU bandı ve "sinyal kesildi"

  /// Pasif (güvende olmuş SOS, bağlı olmayan cihaz): temaya göre gri
  static Color pasif(BuildContext context) => Theme.of(context).colorScheme.onSurfaceVariant;

  /// Açık temada açık kırmızı, koyu temada koyu kırmızı zemin (olay kartları)
  static Color sosZemin(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF4A1414) : const Color(0xFFFFEBEE);

  /// "Sinyal kesildi" kartı için turuncu zemin
  static Color uyariZemin(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF4A2A10) : const Color(0xFFFFF3E0);

  static Color guvendeZemin(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF16351A) : const Color(0xFFE8F5E9);
}

/// Açık ve koyu tema. Büyük yazı, büyük dokunma alanları.
ThemeData temaOlustur(Brightness parlaklik) {
  final renkler = ColorScheme.fromSeed(
    seedColor: Colors.blueGrey,
    brightness: parlaklik,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: renkler,
    // Dokunma alanları en az 48dp
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    listTileTheme: const ListTileThemeData(minVerticalPadding: 12),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 56),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      height: 72,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
