/// `BenchTokens`: a real lerp, value equality, and the theme that carries it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/style/bench_theme.dart';
import 'package:fyp_bench/core/style/bench_tokens.dart';
import 'package:fyp_bench/core/style/context_tokens.dart';

void main() {
  final light = BenchTokens.resolve(Brightness.light);
  final dark = BenchTokens.resolve(Brightness.dark);

  group('lerp', () {
    test('t = 0 is this and t = 1 is the other', () {
      expect(light.lerp(dark, 0), light);
      expect(light.lerp(dark, 1), dark);
    });

    test('colours interpolate rather than snap', () {
      final mid = light.lerp(dark, 0.5).colours.bgCanvas;
      expect(
        mid,
        Color.lerp(light.colours.bgCanvas, dark.colours.bgCanvas, 0.5),
      );
      expect(mid, isNot(light.colours.bgCanvas));
      expect(mid, isNot(dark.colours.bgCanvas));
    });

    test('space, shape and typography interpolate', () {
      final wide = light.copyWith(
        space: const BenchSpace(gapGroup: 32),
        shape: const BenchShape(radiusCard: 24),
        typography: BenchTypography.standard.copyWith(
          bodyMedium: BenchTypography.standard.bodyMedium.copyWith(
            fontSize: 25,
          ),
        ),
      );
      final mid = light.lerp(wide, 0.5);
      expect(mid.space.gapGroup, 24);
      expect(mid.shape.radiusCard, 18);
      expect(mid.typography.bodyMedium.fontSize, 20);
    });

    test('motion switches at the halfway point instead of interpolating', () {
      final reduced = BenchTokens.resolve(Brightness.light, reduceMotion: true);
      expect(light.lerp(reduced, 0.49).motion, BenchMotion.standard);
      expect(light.lerp(reduced, 0.5).motion, BenchMotion.reduced);
    });

    test('a null other returns this', () {
      expect(light.lerp(null, 0.5), light);
    });
  });

  test('equality is by value across every group', () {
    expect(BenchTokens.resolve(Brightness.light), light);
    expect(BenchTokens.resolve(Brightness.light).hashCode, light.hashCode);
    expect(light, isNot(dark));
    expect(
      light.colours.copyWith(textPrimary: dark.colours.textPrimary),
      isNot(light.colours),
    );
  });

  test('reduced motion makes every duration zero', () {
    const m = BenchMotion.reduced;
    for (final d in <Duration>[
      m.press,
      m.short,
      m.medium,
      m.progress,
      m.themeSwitch,
    ]) {
      expect(d, Duration.zero);
    }
  });

  test('the theme carries the tokens and maps the palette', () {
    final theme = BenchTheme.dark;
    expect(theme.extension<BenchTokens>(), dark);
    expect(theme.colorScheme.primary, dark.colours.bgActionPrimary);
    expect(theme.scaffoldBackgroundColor, dark.colours.bgCanvas);
    expect(BenchTheme.light.brightness, Brightness.light);
  });

  testWidgets('context extensions read the ambient tokens', (tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: BenchTheme.dark,
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(captured.tokens, dark);
    expect(captured.colours, dark.colours);
    expect(captured.space, dark.space);
    expect(captured.shape, dark.shape);
    expect(captured.typography, dark.typography);
    expect(captured.motion, BenchMotion.standard);
  });
}
