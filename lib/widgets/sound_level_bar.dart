import 'package:flutter/material.dart';

class SoundLevelBar extends StatelessWidget {
  final double amplitude;

  const SoundLevelBar({super.key, required this.amplitude});

  Color _barColor() {
    if (amplitude < 0.40) return Colors.green;
    if (amplitude < 0.75) return Colors.yellow;
    return Colors.red;
  }

  @override
  Widget build(BuildContext context) {
    final barMaxHeight = MediaQuery.of(context).size.height * 0.60;
    final fillHeight =
        (barMaxHeight * amplitude.clamp(0.0, 1.0)).clamp(4.0, barMaxHeight);
    final micActive = amplitude > 0.01;

    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.only(right: 12.0),
        child: SizedBox(
          width: 12,
          height: barMaxHeight + 20, // extra room for dot above
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              // Mic-active dot: white when audio is live, dim when silent.
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: micActive
                      ? Colors.white
                      : Colors.white.withAlpha(50),
                ),
              ),
              const SizedBox(height: 6),
              // Bar track + fill
              SizedBox(
                width: 12,
                height: barMaxHeight,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    Container(
                      width: 4,
                      height: barMaxHeight,
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(40),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 80),
                      width: 12,
                      height: fillHeight,
                      decoration: BoxDecoration(
                        color: _barColor(),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
