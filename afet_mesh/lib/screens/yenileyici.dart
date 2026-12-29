import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Belirli aralıklarla kendini yeniden çizen sarmalayıcı.
/// "12 sn önce", "2 dk önce" gibi zamana bağlı metinler için.
class ZamanlaYenile extends StatefulWidget {
  final Duration aralik;
  final WidgetBuilder builder;

  const ZamanlaYenile({super.key, this.aralik = const Duration(seconds: 1), required this.builder});

  @override
  State<ZamanlaYenile> createState() => _ZamanlaYenileState();
}

class _ZamanlaYenileState extends State<ZamanlaYenile> {
  Timer? _zamanlayici;

  @override
  void initState() {
    super.initState();
    _zamanlayici = Timer.periodic(widget.aralik, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _zamanlayici?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
