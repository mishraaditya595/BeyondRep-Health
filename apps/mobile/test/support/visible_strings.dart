/// Finds user-visible text in Dart source: string literals that are not
/// comments, imports or statements that only build internal errors.
final _token = RegExp(
  r'''//[^\n]*|/\*[\s\S]*?\*/|\'\'\'[\s\S]*?\'\'\'|"""[\s\S]*?"""|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"''',
);

/// Statements whose strings are never shown to people: internal invariants
/// (`throw ...Error(...)`, `throw ...Exception(...)`), an exception's
/// `toString() =>` and the debug import hook.
final _internal = RegExp(
  r'^(?:(?:if\s*\([^;{}]*\)\s*)?throw\s+(?:const\s+)?[\w.]*(?:Error|Exception)\s*[(.]'
  r'|(?:@override\s+)?String\s+toString\(\)\s*=>'
  r'|debugImportHook\?\.call\()',
);

/// The `file:line: text` hits for [pattern] in the visible strings of
/// [source].
List<String> visibleStringHits(String path, String source, RegExp pattern) {
  // Interpolated code is not text: `${plan.x}` is an identifier.
  final code = source.replaceAllMapped(
    RegExp(r'\$\{[^{}]*\}'),
    (m) => '\n' * '\n'.allMatches(m[0]!).length,
  );
  final hits = <String>[];
  for (final m in _token.allMatches(code)) {
    final raw = m[0]!;
    if (raw.startsWith('//') || raw.startsWith('/*')) continue;
    final triple = raw.startsWith("'''") || raw.startsWith('"""');
    final text = raw
        .substring(triple ? 3 : 1, raw.length - (triple ? 3 : 1))
        .replaceAll(RegExp(r'\$\w+'), '');
    if (!pattern.hasMatch(text)) continue;
    // The statement this literal belongs to: from the previous ; { or }.
    final before = code.substring(0, m.start);
    final cut = [
      before.lastIndexOf(';'),
      before.lastIndexOf('{'),
      before.lastIndexOf('}'),
    ].reduce((a, b) => a > b ? a : b);
    final statement = code.substring(cut + 1, m.start).trimLeft();
    if (statement.startsWith(RegExp(r'(?:import|export|part)\s'))) continue;
    if (_internal.hasMatch(statement)) continue;
    final line = '\n'.allMatches(before).length + 1;
    hits.add('$path:$line: ${text.trim()}');
  }
  return hits;
}
