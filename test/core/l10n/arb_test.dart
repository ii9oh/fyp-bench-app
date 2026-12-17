/// The ARB files: every key in both languages, every template key described,
/// every placeholder typed, Arabic plurals complete, and both locales load.
/// (Arabic's right-to-left layout is checked in the component and app tests,
/// where `GlobalWidgetsLocalizations` is installed.)
///
/// The FYP Bench version of Nuvai's `check_arb` gates 27–31
/// (docs/research/03-real-code.md §8).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyp_bench/core/l10n/l10n.dart';

Map<String, Object?> _read(String name) =>
    jsonDecode(File('lib/core/l10n/$name').readAsStringSync())
        as Map<String, Object?>;

Iterable<String> _messages(Map<String, Object?> arb) =>
    arb.keys.where((k) => !k.startsWith('@'));

void main() {
  final en = _read('app_en.arb');
  final ar = _read('app_ar.arb');

  test('both files carry the same keys', () {
    expect(_messages(ar).toSet(), _messages(en).toSet());
    expect(_messages(en).length, greaterThanOrEqualTo(35));
  });

  test('every template key has a description, every placeholder a type', () {
    for (final key in _messages(en)) {
      expect(en['@$key'], isA<Map<String, Object?>>(), reason: key);
      final meta = en['@$key']! as Map<String, Object?>;
      expect(meta['description'], isA<String>(), reason: key);
      final placeholders = meta['placeholders'];
      if (placeholders == null) continue;
      for (final entry in (placeholders as Map<String, Object?>).entries) {
        final spec = entry.value! as Map<String, Object?>;
        expect(spec['type'], isA<String>(), reason: '$key.${entry.key}');
      }
    }
  });

  test('keys follow <area><Card><Kind><Name> camelCase', () {
    final shape = RegExp(r'^(app|bench|common)[A-Z][A-Za-z]+$');
    for (final key in _messages(en)) {
      expect(shape.hasMatch(key), isTrue, reason: key);
    }
  });

  test('Arabic plurals declare all six categories', () {
    for (final key in _messages(ar)) {
      final message = ar[key]! as String;
      if (!message.contains(', plural,')) continue;
      for (final category in <String>[
        'zero',
        'one',
        'two',
        'few',
        'many',
        'other',
      ]) {
        expect(message, contains('$category{'), reason: '$key: $category');
      }
    }
  });

  test('there are words for every failure kind', () {
    final body = en['commonFailureBody']! as String;
    for (final kind in <String>[
      'engine',
      'io',
      'format',
      'http',
      'device',
      'cancelled',
      'other',
    ]) {
      expect(body, contains('$kind{'), reason: kind);
    }
  });

  testWidgets('both locales load and format their placeholders', (
    tester,
  ) async {
    for (final locale in AppLocalizations.supportedLocales) {
      late AppLocalizations l10n;
      late TextDirection direction;
      await tester.pumpWidget(
        Localizations(
          locale: locale,
          delegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          child: Builder(
            builder: (context) {
              l10n = context.l10n;
              direction = Directionality.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(l10n.benchRunTitle, isNotEmpty);
      expect(l10n.benchPlanValueRequests(2), isNotEmpty);
      expect(l10n.benchRunValueLastItem('x', 18.44, 6.2), contains('18.4'));
      if (locale.languageCode == 'en') {
        expect(direction, TextDirection.ltr);
        expect(l10n.benchPlanValueRequests(1), '1 request');
        expect(l10n.benchPlanValueRequests(30), '30 requests');
      }
    }
  });
}
