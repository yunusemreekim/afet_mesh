import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tema.dart';

/// Büyük, yuvarlak SOS butonu. Yanlışlıkla basılmasın diye [sure] boyunca
/// basılı tutmak gerekir; çevresindeki halka dolarak ne kadar kaldığını
/// gösterir. Parmak erken kalkarsa halka boşalır, hiçbir şey olmaz.
class SosButonu extends StatefulWidget {
  final VoidCallback onTetiklendi;
  final Duration sure;
  final double cap; // çap (dp)

  const SosButonu({
    super.key,
    required this.onTetiklendi,
    this.sure = const Duration(seconds: 2),
    this.cap = 240,
  });

  @override
  State<SosButonu> createState() => _SosButonuState();
}

class _SosButonuState extends State<SosButonu> with SingleTickerProviderStateMixin {
  late final AnimationController _ilerleme = AnimationController(
    vsync: this,
    duration: widget.sure,
  )..addStatusListener((durum) {
      // Halka doldu = 2 sn basılı tutuldu → SOS
      if (durum == AnimationStatus.completed) {
        HapticFeedback.heavyImpact(); // titreşimle "oldu" hissi
        widget.onTetiklendi();
        _ilerleme.reset();
      }
    });

  void _basildi() {
    HapticFeedback.selectionClick();
    _ilerleme.forward(from: 0);
  }

  // Erken bıraktı: halka hızla geri boşalsın
  void _birakildi() {
    if (_ilerleme.isAnimating && _ilerleme.status == AnimationStatus.forward) {
      _ilerleme.animateBack(0, duration: const Duration(milliseconds: 250));
    }
  }

  @override
  void dispose() {
    _ilerleme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cap = widget.cap;
    return Semantics(
      button: true,
      label: 'SOS. Yardım çağırmak için 2 saniye basılı tutun',
      // Listener: ham dokunma olayları. GestureDetector'ın aksine 100 ms
      // gecikmesi yok ve titreyen parmağın küçük kaymasında iptal olmaz.
      child: Listener(
        onPointerDown: (_) => _basildi(),
        onPointerUp: (_) => _birakildi(),
        onPointerCancel: (_) => _birakildi(),
        child: AnimatedBuilder(
          animation: _ilerleme,
          builder: (context, _) {
            final basili = _ilerleme.value > 0;
            return SizedBox(
              width: cap + 28,
              height: cap + 28,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Dolan halka
                  SizedBox(
                    width: cap + 24,
                    height: cap + 24,
                    child: CircularProgressIndicator(
                      value: _ilerleme.value,
                      strokeWidth: 12,
                      strokeCap: StrokeCap.round,
                      color: AnlamRenkleri.sosKoyu,
                      backgroundColor: AnlamRenkleri.sos.withValues(alpha: 0.18),
                    ),
                  ),
                  // Buton (basılıyken hafifçe küçülür)
                  AnimatedScale(
                    scale: basili ? 0.96 : 1,
                    duration: const Duration(milliseconds: 120),
                    child: Container(
                      width: cap,
                      height: cap,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AnlamRenkleri.sos,
                        boxShadow: [
                          BoxShadow(
                            color: AnlamRenkleri.sos.withValues(alpha: 0.35),
                            blurRadius: 24,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'SOS',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 64,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 4,
                            ),
                          ),
                          Text(
                            basili ? 'Bırakmayın…' : 'Basılı tutun',
                            style: const TextStyle(color: Colors.white, fontSize: 18),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
