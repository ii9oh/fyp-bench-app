/// The DefaultX components, each pumped in English and Arabic under the real
/// theme: they render, they lay out in the locale's direction, and their
/// interactive states behave.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/components/default_button.dart';
import 'package:fyp_bench/core/components/default_card.dart';
import 'package:fyp_bench/core/components/default_code_block.dart';
import 'package:fyp_bench/core/components/default_confirm_dialog.dart';
import 'package:fyp_bench/core/components/default_fact_row.dart';
import 'package:fyp_bench/core/components/default_progress_bar.dart';
import 'package:fyp_bench/core/components/default_scaffold.dart';
import 'package:fyp_bench/core/components/default_status_chip.dart';
import 'package:fyp_bench/core/components/default_switch_tile.dart';
import 'package:fyp_bench/core/components/default_text.dart';
import 'package:fyp_bench/core/components/default_text_field.dart';
import 'package:fyp_bench/core/components/states/default_loader.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';
import 'package:fyp_bench/core/style/bench_tokens.dart';

import '../../helpers/pump_app.dart';

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first));

void main() {
  for (final locale in localesUnderTest) {
    group('in ${locale.languageCode}', () {
      testWidgets('a card lays out in the locale direction', (tester) async {
        await tester.pumpComponent(
          const DefaultCard.titled(
            title: 'T',
            trailing: DefaultStatusChip.success(label: 'S'),
            child: DefaultText.bodyMedium(text: 'B'),
          ),
          locale: locale,
        );
        final l10n = _l10n(tester);
        expect(l10n.localeName, locale.languageCode);
        expect(
          Directionality.of(tester.element(find.text('B'))),
          directionOf(locale),
        );
        // The title sits at the start edge, the chip at the end edge.
        final title = tester.getCenter(find.text('T')).dx;
        final chip = tester.getCenter(find.text('S')).dx;
        expect(
          directionOf(locale) == TextDirection.ltr
              ? title < chip
              : title > chip,
          isTrue,
        );
      });

      testWidgets('a primary button presses; a null callback disables it', (
        tester,
      ) async {
        var presses = 0;
        await tester.pumpComponent(
          Column(
            children: <Widget>[
              DefaultButton.primary(label: 'Go', onPressed: () => presses++),
              const DefaultButton.secondary(label: 'Off', onPressed: null),
            ],
          ),
          locale: locale,
        );
        await tester.tap(find.text('Go'));
        await tester.tap(find.text('Off'), warnIfMissed: false);
        expect(presses, 1);
      });

      testWidgets('a busy button shows the loader and ignores presses', (
        tester,
      ) async {
        var presses = 0;
        await tester.pumpComponent(
          DefaultButton.destructive(
            label: 'Stop',
            onPressed: () => presses++,
            isBusy: true,
          ),
          locale: locale,
        );
        expect(find.byType(DefaultLoader), findsOneWidget);
        await tester.tap(find.byType(DefaultButton));
        expect(presses, 0);
        // The label keeps its space so the button does not change width.
        expect(find.text('Stop', skipOffstage: false), findsOneWidget);
      });

      testWidgets('a switch tile toggles from anywhere on the row', (
        tester,
      ) async {
        var value = false;
        await tester.pumpComponent(
          StatefulBuilder(
            builder: (context, setState) => DefaultSwitchTile(
              label: 'Test mode',
              description: 'Hint',
              value: value,
              onChanged: (v) => setState(() => value = v),
            ),
          ),
          locale: locale,
        );
        await tester.tap(find.text('Test mode'));
        await tester.pump();
        expect(value, isTrue);
        await tester.tap(find.byType(Switch));
        await tester.pump();
        expect(value, isFalse);
      });

      testWidgets('a url field is left-to-right whatever the locale', (
        tester,
      ) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await tester.pumpComponent(
          DefaultTextField.url(label: 'Receiver', controller: controller),
          locale: locale,
        );
        await tester.enterText(find.byType(TextField), 'http://m:8765/upload');
        expect(controller.text, 'http://m:8765/upload');
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.textDirection, TextDirection.ltr);
        expect(field.keyboardType, TextInputType.url);
      });

      testWidgets('progress bars render with their semantics', (tester) async {
        await tester.pumpComponent(
          const Column(
            children: <Widget>[
              DefaultProgressBar.determinate(
                value: 0.25,
                semanticsLabel: 'Run',
              ),
              DefaultProgressBar.indeterminate(semanticsLabel: 'Loading'),
            ],
          ),
          locale: locale,
        );
        // The indeterminate bar animates forever, so pump a bounded time.
        await tester.pump(const Duration(seconds: 1));
        final bars = tester
            .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .toList();
        expect(bars.first.value, 0.25);
        expect(bars.last.value, isNull);
        expect(find.bySemanticsLabel('Run'), findsOneWidget);
      });

      testWidgets('a fact row shows label, value and indicator', (
        tester,
      ) async {
        await tester.pumpComponent(
          const DefaultFactRow.indicated(
            label: 'Thermal',
            value: 'Nominal',
            indicator: Color(0xFF2E8A55),
          ),
          locale: locale,
        );
        expect(find.text('Thermal'), findsOneWidget);
        expect(find.text('Nominal'), findsOneWidget);
        final label = tester.getCenter(find.text('Thermal')).dx;
        final value = tester.getCenter(find.text('Nominal')).dx;
        expect(
          directionOf(locale) == TextDirection.ltr
              ? label < value
              : label > value,
          isTrue,
        );
      });

      testWidgets('a code block copies its text', (tester) async {
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied =
                  (call.arguments as Map<Object?, Object?>)['text'] as String?;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        var callbacks = 0;
        await tester.pumpComponent(
          DefaultCodeBlock(
            code: 'scripts/app_pull.sh android',
            copyLabel: 'Copy',
            copiedLabel: 'Copied',
            onCopied: () => callbacks++,
          ),
          locale: locale,
        );
        await tester.tap(find.text('Copy'));
        await tester.pump();
        expect(copied, 'scripts/app_pull.sh android');
        expect(find.text('Copied'), findsOneWidget);
        expect(callbacks, 1);
      });

      testWidgets(
        'a confirm dialog resolves true on confirm, false on cancel',
        (
          tester,
        ) async {
          await tester.pumpComponent(const SizedBox.shrink(), locale: locale);
          final context = tester.element(find.byType(ListView));
          const dialog = DefaultConfirmDialog.destructive(
            title: 'Stop?',
            body: 'Body',
            confirmLabel: 'Stop run',
            cancelLabel: 'Keep running',
          );

          final yes = dialog.show(context);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Stop run'));
          await tester.pumpAndSettle();
          expect(await yes, isTrue);

          final no = dialog.show(context);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Keep running'));
          await tester.pumpAndSettle();
          expect(await no, isFalse);
        },
      );

      testWidgets('a scrolling scaffold shows its title and children', (
        tester,
      ) async {
        await tester.pumpApp(
          const DefaultScaffold.scrolling(
            title: 'FYP Bench',
            children: <Widget>[
              DefaultText.bodyMedium(text: 'one'),
              DefaultText.bodyMedium(text: 'two'),
            ],
          ),
          locale: locale,
        );
        expect(find.text('FYP Bench'), findsOneWidget);
        expect(find.text('one'), findsOneWidget);
        expect(find.text('two'), findsOneWidget);
      });
    });
  }

  testWidgets('text colours come from the tokens, in both themes', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      await tester.pumpComponent(
        const DefaultText.caption(text: 'c', colour: TextColour.textDanger),
        brightness: brightness,
      );
      // The theme animates between brightnesses; let it finish.
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(find.text('c'));
      expect(
        text.style?.color,
        BenchColours.resolve(brightness).textDanger,
      );
    }
  });

  testWidgets('every chip tone renders its label', (tester) async {
    await tester.pumpComponent(
      const Wrap(
        children: <Widget>[
          DefaultStatusChip.neutral(label: 'pending'),
          DefaultStatusChip.accent(label: 'running'),
          DefaultStatusChip.success(label: 'done'),
          DefaultStatusChip.caution(label: 'skipped'),
          DefaultStatusChip.danger(label: 'failed', icon: Icons.error_outline),
        ],
      ),
    );
    for (final label in <String>[
      'pending',
      'running',
      'done',
      'skipped',
      'failed',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });
}
