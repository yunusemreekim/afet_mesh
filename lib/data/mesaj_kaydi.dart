import 'mesaj.dart';

/// Ekrandaki/veritabanındaki bir mesaj satırı: mesajın kendisi + bize nasıl geldiği.
class MesajKaydi {
  final Mesaj mesaj;
  final bool benden; // true ise bu cihazda yazıldı
  final String? uzerinden; // hangi komşu üzerinden geldi (takma ad)
  final DateTime alinma; // bu cihaza ulaştığı / gönderildiği an
  final bool senkronize; // sunucuya gönderildi mi (Aşama 4+)

  MesajKaydi({
    required this.mesaj,
    required this.benden,
    this.uzerinden,
    required this.alinma,
    this.senkronize = false,
  });

  /// Kaç adımda geldi (kendi mesajım için 0)
  int get adim => benden ? 0 : mesaj.adimSayisi;
}
