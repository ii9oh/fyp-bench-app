/// The house rules the analyzer cannot see, as greps over `lib/`.
///
/// The FYP Bench stand-in for Nuvai-CRM-App's `tools/lib/src/house_rules.dart`
/// (docs/research/03-real-code.md §10), cut down to the rules docs/DESIGN.md
/// §9 names: no raw colours, text styles or duration literals outside
/// `lib/core/style`; directional layout only; no `print`; package imports
/// only; every file opens with a `///` library doc and `library;`. One `test`
/// per rule, so a failure names the rule.
///
/// **Opt-out**, as in Nuvai: a line comment `// house:allow <rule-id> — why`
/// on the offending line or the line above it. Behavioural timings (the
/// 500 ms sampler, the 2 s device refresh) are the expected users of
/// `raw-duration`'s opt-out; a `Duration(seconds: plan.idleBaselineS)` built
/// from data is not a literal and does not need one.
///
/// A guard nobody has watched fail is a guard nobody should trust, so each
/// rule is also run against a planted violation and a clean line.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

class _Rule {
  const _Rule({
    required this.id,
    required this.title,
    required this.fix,
    required this.pattern,
    required this.planted,
    required this.clean,
    this.scope = _everywhere,
  });

  final String id;
  final String title;
  final String fix;
  final RegExp pattern;
  final bool Function(String path) scope;

  /// A line that must fire, in a path the rule applies to.
  final (String, String) planted;

  /// A line that must not fire, in the same path.
  final (String, String) clean;
}

bool _everywhere(String path) => true;
bool _outsideStyle(String path) => !path.startsWith('lib/core/style/');
bool _outsideComponents(String path) =>
    !path.startsWith('lib/core/components/');
bool _inFeatures(String path) => path.startsWith('lib/features/');
bool _inFeatureViews(String path) =>
    path.startsWith('lib/features/') && path.contains('/view/');

final List<_Rule> _rules = <_Rule>[
  _Rule(
    id: 'raw-colour',
    title: 'no raw colours outside lib/core/style',
    fix: 'Read a semantic colour: context.colours.<token>.',
    pattern: RegExp(r'\bColor\(0x|\bColors\.'),
    scope: _outsideStyle,
    planted: ('lib/features/x.dart', 'color: Colors.red,'),
    clean: ('lib/features/x.dart', 'color: context.colours.textDanger,'),
  ),
  _Rule(
    id: 'raw-text-style',
    title: 'no TextStyle(...) outside lib/core/style',
    fix: 'Use DefaultText.<slot> or context.typography.<slot>.',
    pattern: RegExp(r'\bTextStyle\('),
    scope: _outsideStyle,
    planted: ('lib/core/components/x.dart', 'style: TextStyle(fontSize: 3),'),
    clean: ('lib/core/components/x.dart', 'style: type.label.copyWith(),'),
  ),
  _Rule(
    id: 'raw-duration',
    title: 'no Duration literals outside lib/core/style',
    fix:
        'Use context.motion.<token> for animation; for a behavioural timing '
        'add `// house:allow raw-duration — <why>`.',
    pattern: RegExp(
      r'\bDuration\(\s*(days|hours|minutes|seconds|milliseconds|microseconds)'
      r'\s*:\s*\d',
    ),
    scope: _outsideStyle,
    planted: ('lib/core/x.dart', 'const d = Duration(milliseconds: 500);'),
    clean: ('lib/core/x.dart', 'final d = Duration(seconds: job.cooldownS);'),
  ),
  _Rule(
    id: 'physical-insets',
    title: 'no non-directional EdgeInsets',
    fix: 'Use EdgeInsetsDirectional (start/end), from context.space tokens.',
    pattern: RegExp(r'\bEdgeInsets\.(?!zero\b)|\bEdgeInsets\('),
    planted: ('lib/x.dart', 'padding: EdgeInsets.only(left: 8),'),
    clean: ('lib/x.dart', 'padding: EdgeInsetsDirectional.only(start: s),'),
  ),
  _Rule(
    id: 'physical-alignment',
    title: 'no non-directional alignment or radius',
    fix:
        'Use AlignmentDirectional, TextAlign.start/end, '
        'BorderRadiusDirectional, PositionedDirectional.',
    pattern: RegExp(
      r'\bAlignment\.|\bTextAlign\.(left|right)\b|'
      r'\bBorderRadius\.(only|horizontal)\(|\bPositioned\([^)]*\b(left|right):',
    ),
    planted: ('lib/x.dart', 'alignment: Alignment.centerLeft,'),
    clean: ('lib/x.dart', 'alignment: AlignmentDirectional.centerStart,'),
  ),
  _Rule(
    id: 'print',
    title: 'no print()',
    fix: "Use dart:developer log(..., name: 'fyp_bench').",
    pattern: RegExp(r'(?<![\w.])print\('),
    planted: ('lib/x.dart', "print('hello');"),
    clean: ('lib/x.dart', "log('hello', name: 'fyp_bench');"),
  ),
  _Rule(
    id: 'relative-import',
    title: 'package imports only',
    fix: "Import 'package:fyp_bench/...'.",
    pattern: RegExp(r"^\s*(import|export)\s+'(?!package:|dart:)"),
    planted: ('lib/x.dart', "import '../core/x.dart';"),
    clean: ('lib/x.dart', "import 'package:fyp_bench/core/x.dart';"),
  ),
  _Rule(
    id: 'progress-outside-components',
    title: 'progress indicators only inside lib/core/components',
    fix: 'Use DefaultProgressBar or DefaultLoader.',
    pattern: RegExp(r'\b(CircularProgressIndicator|LinearProgressIndicator)\('),
    scope: _outsideComponents,
    planted: ('lib/features/x.dart', 'child: CircularProgressIndicator(),'),
    clean: ('lib/features/x.dart', 'child: DefaultLoader.inControl(),'),
  ),
  _Rule(
    id: 'is-loading-flag',
    title: 'no bool isLoading',
    fix: 'Model the read as ModelAsync<T>.',
    pattern: RegExp(r'\bbool\s+(get\s+)?isLoading\b'),
    planted: ('lib/x.dart', 'final bool isLoading;'),
    clean: ('lib/x.dart', 'final ModelAsync<ModelPlan> plan;'),
  ),
  _Rule(
    id: 'bare-text',
    title: 'features use DefaultText, never a bare Text',
    fix: 'Use DefaultText.<slot>(text: ...).',
    pattern: RegExp(r'(?<![\w.])Text(\.rich)?\('),
    scope: _inFeatures,
    planted: ('lib/features/x.dart', 'child: Text(l10n.benchRunTitle),'),
    clean: ('lib/features/x.dart', 'DefaultText.bodyMedium(text: value),'),
  ),
  _Rule(
    id: 'raw-scaffold',
    title: 'features use DefaultScaffold, never a raw Scaffold',
    fix: 'Use DefaultScaffold.scrolling or DefaultScaffold.body.',
    pattern: RegExp(r'(?<![\w.])Scaffold\('),
    scope: _inFeatures,
    planted: ('lib/features/x.dart', 'return Scaffold(body: body);'),
    clean: ('lib/features/x.dart', 'return DefaultScaffold.body('),
  ),
  _Rule(
    id: 'view-imports-repo',
    title: 'views read state, never a repository',
    fix:
        'Expose what the view needs from a notifier or provider in state/; '
        'move pure helpers to a helper_* or model file.',
    pattern: RegExp(r"^\s*import\s+'package:fyp_bench/features/[^']*/repo/"),
    scope: _inFeatureViews,
    planted: (
      'lib/features/bench/view/x.dart',
      "import 'package:fyp_bench/features/bench/repo/repo_bench.dart';",
    ),
    clean: (
      'lib/features/bench/view/x.dart',
      "import 'package:fyp_bench/features/bench/state/notifier_results.dart';",
    ),
  ),
  _Rule(
    id: 'user-visible-literal',
    title: 'no literal strings handed to view widgets',
    fix: 'Add the string to lib/core/l10n/app_en.arb and app_ar.arb.',
    pattern: RegExp(
      r'\b(text|label|title|headline|body|message|hint|description)'
      r"\s*:\s*'",
    ),
    scope: _inFeatureViews,
    planted: ('lib/features/bench/view/x.dart', "label: 'Start',"),
    clean: (
      'lib/features/bench/view/x.dart',
      'label: l10n.benchRunActionStart,',
    ),
  ),
];

String _allowMarker(String id) => 'house:allow $id';

bool _isComment(String line) => line.trimLeft().startsWith('//');

/// Offences of [rule] in a file at [path] with [lines].
List<String> _offences(_Rule rule, String path, List<String> lines) {
  if (!rule.scope(path)) return const <String>[];
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (_isComment(line)) continue;
    // Drop a trailing line comment before matching, unless the line holds a
    // string (which may contain `//`, as a URL does).
    final code = line.contains(' //') && !line.contains("'")
        ? line.substring(0, line.indexOf(' //'))
        : line;
    if (!rule.pattern.hasMatch(code)) continue;
    final allowed =
        line.contains(_allowMarker(rule.id)) ||
        (i > 0 && lines[i - 1].contains(_allowMarker(rule.id)));
    if (!allowed) out.add('$path:${i + 1}: ${line.trim()}');
  }
  return out;
}

/// Whether [lines] open with a `///` library doc followed by `library;`.
bool _hasLibraryHeader(List<String> lines) {
  final first = lines.indexWhere((l) => l.trim().isNotEmpty);
  if (first < 0 || !lines[first].startsWith('///')) return false;
  for (final line in lines.skip(first)) {
    final t = line.trim();
    if (t.startsWith('///') || t.isEmpty) continue;
    return t == 'library;';
  }
  return false;
}

void main() {
  final files =
      Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .where((f) => !f.path.contains('/l10n/gen/'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  final sources = <String, List<String>>{
    for (final f in files) f.path: f.readAsLinesSync(),
  };

  test('the scan finds the code it is meant to guard', () {
    // Anti-vacuity: a folder rename must not turn every rule below green.
    expect(sources.keys, contains('lib/main.dart'));
    expect(sources.keys, contains('lib/core/style/bench_tokens.dart'));
    expect(sources.length, greaterThan(15));
  });

  group('every rule fires on a planted violation and not on clean code', () {
    for (final rule in _rules) {
      test(rule.id, () {
        final (plantedPath, plantedLine) = rule.planted;
        final (cleanPath, cleanLine) = rule.clean;
        expect(
          _offences(rule, plantedPath, <String>[plantedLine]),
          hasLength(1),
          reason: 'planted: $plantedLine',
        );
        expect(
          _offences(rule, cleanPath, <String>[cleanLine]),
          isEmpty,
          reason: 'clean: $cleanLine',
        );
        expect(
          _offences(rule, plantedPath, <String>[
            '// ${_allowMarker(rule.id)} — planted for the opt-out test',
            plantedLine,
          ]),
          isEmpty,
          reason: 'the opt-out comment on the line above is honoured',
        );
      });
    }
  });

  for (final rule in _rules) {
    test('${rule.id}: ${rule.title}', () {
      final offences = <String>[
        for (final entry in sources.entries)
          ..._offences(rule, entry.key, entry.value),
      ];
      expect(offences, isEmpty, reason: '${rule.fix}\n${offences.join('\n')}');
    });
  }

  test('library-header: every file opens with a /// doc and library;', () {
    expect(_hasLibraryHeader(<String>['/// Doc.', 'library;']), isTrue);
    expect(_hasLibraryHeader(<String>["import 'x';"]), isFalse);
    final missing = <String>[
      for (final entry in sources.entries)
        if (!_hasLibraryHeader(entry.value)) entry.key,
    ];
    expect(
      missing,
      isEmpty,
      reason: 'Start the file with a /// library doc, then `library;`.',
    );
  });
}
