import 'package:material_ui/material_ui.dart';

/// Büyük kırmızı SOS butonu. Yanlışlıkla basılmasın diye [sure] boyunca
/// basılı tutmak gerekir; dolan çubuk ne kadar kaldığını gösterir.
/// Parmak erken kalkarsa hiçbir şey olmaz.
class SosButonu extends StatefulWidget {
  final VoidCallback onTetiklendi;
  final Duration sure;

  const SosButonu({
    super.key,
    required this.onTetiklendi,
    this.sure = const Duration(seconds: 2),
  });

  @override
  State<SosButonu> createState() => _SosButonuState();
}

class _SosButonuState extends State<SosButonu> with SingleTickerProviderStateMixin {
  late final AnimationController _ilerleme = AnimationController(
    vsync: this,
    duration: widget.sure,
  )..addStatusListener((durum) {
      // Çubuk doldu = 2 sn basılı tutuldu → SOS
      if (durum == AnimationStatus.completed) {
        widget.onTetiklendi();
        _ilerleme.reset();
      }
    });

  void _basildi() => _ilerleme.forward(from: 0);

  // Erken bıraktı: çubuk hızla geri boşalsın
  void _birakildi() {
    if (_ilerleme.isAnimating) _ilerleme.reverse();
  }

  @override
  void dispose() {
    _ilerleme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'SOS, 2 saniye basılı tutun',
      child: GestureDetector(
        onTapDown: (_) => _basildi(),
        onTapUp: (_) => _birakildi(),
        onTapCancel: _birakildi,
        child: AnimatedBuilder(
          animation: _ilerleme,
          builder: (context, _) => ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(height: 64, color: Colors.red.shade700),
                // Soldan sağa dolan koyu kırmızı çubuk
                Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: _ilerleme.value,
                    child: Container(height: 64, color: Colors.red.shade900),
                  ),
                ),
                Text(
                  _ilerleme.value > 0 ? 'Basılı tutun...' : 'SOS  (2 sn basılı tutun)',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
