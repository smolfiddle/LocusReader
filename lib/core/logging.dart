import 'dart:collection';

import 'contracts.dart';
import 'errors.dart';

/// D44/D27: local-only diagnostic ring buffer; nothing is transmitted.
class LocusDiagnosticLog {
  LocusDiagnosticLog({this.maxEntries = 200});

  final int maxEntries;
  final Queue<String> _entries = Queue<String>();

  List<String> get entries => List<String>.unmodifiable(_entries);

  void info(String message) => _add('INFO', message);

  void warning(String message) => _add('WARN', message);

  void failure(Object error, {String? context}) {
    final prefix = context == null ? '' : '$context: ';
    final detail = switch (error) {
      LocusBridgeException() => '${error.code} ${error.message}',
      LocusUiError() => '${error.code} ${error.message}',
      _ => error.toString(),
    };
    _add('ERROR', '$prefix$detail');
  }

  void _add(String level, String message) {
    final stamp = DateTime.now().toIso8601String();
    _entries.addLast('$stamp | $level | $message');
    while (_entries.length > maxEntries) {
      _entries.removeFirst();
    }
  }

  List<String> merge(List<String> platformLines) => [
    ...platformLines,
    ..._entries,
  ];
}
