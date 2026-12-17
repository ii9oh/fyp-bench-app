/// Typed reads from decoded JSON for the hand-written models, plus the deep
/// equality their `==` needs for maps and lists.
///
/// Every reader throws a [FormatException] whose message is a stable
/// reference such as `ModelPlan.jobs[2].file`; a model's private `_parse`
/// lets it escape and its public `fromJson` turns it into a
/// `Failure(ModelFailure(kind: FailureKind.format, reference: ...))`. The
/// value itself is never put in the message: a plan carries the receiver
/// token.
///
/// Plain Dart: no Flutter import, so the models can be used in an isolate.
library;

/// [json] as a JSON object, or a [FormatException] naming [ref].
///
/// A `MethodChannel` map arrives as `Map<Object?, Object?>`; one with string
/// keys is accepted and copied.
Map<String, Object?> jsonObject(Object? json, String ref) {
  if (json is Map<String, Object?>) return json;
  if (json is Map && json.keys.every((k) => k is String)) {
    return <String, Object?>{
      for (final entry in json.entries) entry.key as String: entry.value,
    };
  }
  throw FormatException(ref);
}

/// The string at [key]; empty strings are refused unless [allowEmpty].
String jsonString(
  Map<String, Object?> json,
  String key,
  String ref, {
  bool allowEmpty = false,
}) {
  final value = json[key];
  if (value is! String || (!allowEmpty && value.isEmpty)) {
    throw FormatException('$ref.$key');
  }
  return value;
}

/// The string at [key], or null when absent or null.
String? jsonStringOrNull(Map<String, Object?> json, String key, String ref) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw FormatException('$ref.$key');
  return value;
}

/// An integer, accepting a JSON number with no fractional part.
int? asInt(Object? value) => switch (value) {
  final int i => i,
  final double d when d.isFinite && d == d.truncateToDouble() => d.toInt(),
  _ => null,
};

/// The integer at [key].
int jsonInt(Map<String, Object?> json, String key, String ref) {
  final value = asInt(json[key]);
  if (value == null) throw FormatException('$ref.$key');
  return value;
}

/// The integer at [key], or null when absent or null.
int? jsonIntOrNull(Map<String, Object?> json, String key, String ref) {
  final raw = json[key];
  if (raw == null) return null;
  final value = asInt(raw);
  if (value == null) throw FormatException('$ref.$key');
  return value;
}

/// The number at [key].
num jsonNum(Map<String, Object?> json, String key, String ref) {
  final value = json[key];
  if (value is! num) throw FormatException('$ref.$key');
  return value;
}

/// The number at [key] as a double, or null when absent or null.
double? jsonDoubleOrNull(Map<String, Object?> json, String key, String ref) {
  final value = json[key];
  if (value == null) return null;
  if (value is! num) throw FormatException('$ref.$key');
  return value.toDouble();
}

/// The boolean at [key], or null when absent or null.
bool? jsonBoolOrNull(Map<String, Object?> json, String key, String ref) {
  final value = json[key];
  if (value == null) return null;
  if (value is! bool) throw FormatException('$ref.$key');
  return value;
}

/// The object at [key]; an absent or null key is an empty object when
/// [orEmpty].
Map<String, Object?> jsonMap(
  Map<String, Object?> json,
  String key,
  String ref, {
  bool orEmpty = false,
}) {
  final value = json[key];
  if (value == null && orEmpty) return const <String, Object?>{};
  return jsonObject(value, '$ref.$key');
}

/// The list at [key].
List<Object?> jsonList(Map<String, Object?> json, String key, String ref) {
  final value = json[key];
  if (value is! List) throw FormatException('$ref.$key');
  return value.cast<Object?>();
}

/// The list of strings at [key].
List<String> jsonStringList(
  Map<String, Object?> json,
  String key,
  String ref,
) {
  final list = jsonList(json, key, ref);
  return <String>[
    for (var i = 0; i < list.length; i++)
      if (list[i] case final String s)
        s
      else
        throw FormatException('$ref.$key[$i]'),
  ];
}

/// Structural equality over decoded JSON: maps by key, lists by position,
/// everything else by `==`.
bool jsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key)) return false;
      if (!jsonEquals(entry.value, b[entry.key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// A hash consistent with [jsonEquals].
int jsonHash(Object? value) => switch (value) {
  final Map<Object?, Object?> m => Object.hashAllUnordered(
    m.entries.map((e) => Object.hash(e.key, jsonHash(e.value))),
  ),
  final List<Object?> l => Object.hashAll(l.map(jsonHash)),
  _ => value.hashCode,
};

/// A deep, mutable copy of decoded JSON, so a merge never writes into the
/// value it was read from.
Object? jsonCopy(Object? value) => switch (value) {
  final Map<Object?, Object?> m => <String, Object?>{
    for (final e in m.entries) '${e.key}': jsonCopy(e.value),
  },
  final List<Object?> l => <Object?>[for (final v in l) jsonCopy(v)],
  _ => value,
};

/// [value] rounded to [digits] decimals, like Python's `round(x, digits)`
/// for the values the rows carry.
double roundTo(double value, int digits) {
  final text = value.toStringAsFixed(digits);
  return double.parse(text);
}
