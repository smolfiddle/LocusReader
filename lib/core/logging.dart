import 'dart:collection';

import 'contracts.dart';
import 'errors.dart';

/// D44/D222/§3.14.9: local-only diagnostic ring buffer; nothing is transmitted.
/// Only fixed codes and bounded numeric or category fields are recorded (S4-02).
class LocusDiagnosticLog {
  LocusDiagnosticLog({this.maxEntries = 200});

  final int maxEntries;
  final Queue<String> _entries = Queue<String>();
  static final RegExp _codeRe = RegExp(r'\b[A-Z][A-Z0-9_]{1,31}\b');
  static final RegExp _fieldRe = RegExp(
    r'\b(count|index|size|bytes|code|ms|tier)=(\d{1,9})\b',
  );

  List<String> get entries => List<String>.unmodifiable(_entries);

  void warning(String message) => _add('WARN', message);

  void failure(Object error, {String? context}) {
    final code = switch (error) {
      LocusBridgeException() => error.code,
      LocusUiError() => error.code,
      _ => 'OPERATION_FAILED',
    };
    _add('ERROR', '$context $code');
  }

  void _add(String level, String message) {
    final codes = _codeRe
        .allMatches(message)
        .map((m) => m.group(0)!)
        .take(3)
        .join(' ');
    final fields = _fieldRe
        .allMatches(message)
        .map((m) => '${m.group(1)}=${m.group(2)}')
        .take(3)
        .join(' ');
    final payload = <String>[
      if (codes.isNotEmpty) codes,
      if (fields.isNotEmpty) fields,
    ].join(' ');
    final stamp = DateTime.now().toIso8601String();
    _entries.addLast('$stamp | $level | $payload');
    while (_entries.length > maxEntries) {
      _entries.removeFirst();
    }
  }

  List<String> merge(List<String> platformLines) => [
    ...platformLines,
    ..._entries,
  ];
}
