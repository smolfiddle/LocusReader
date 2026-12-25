/// D17/D45/D51/D58: claimed types gated in-app; manifest claims are static.
class FormatHandlerOption {
  const FormatHandlerOption({
    required this.label,
    required this.primaryKey,
    required this.keys,
    required this.detail,
  });

  final String label;
  final String primaryKey;
  final List<String> keys;
  final String detail;
}

const List<FormatHandlerOption> kFormatHandlers = <FormatHandlerOption>[
  FormatHandlerOption(
    label: 'EPUB',
    primaryKey: 'epub',
    keys: <String>['epub', 'application/epub+zip'],
    detail: 'Reflowable e-books',
  ),
  FormatHandlerOption(
    label: 'PDF',
    primaryKey: 'pdf',
    keys: <String>['pdf', 'application/pdf'],
    detail: 'Fixed-layout documents',
  ),
  FormatHandlerOption(
    label: 'CBZ',
    primaryKey: 'cbz',
    keys: <String>['cbz', 'application/vnd.comicbook+zip'],
    detail: 'ZIP comics',
  ),
  FormatHandlerOption(
    label: 'CBR',
    primaryKey: 'cbr',
    keys: <String>['cbr', 'application/vnd.comicbook-rar'],
    detail: 'RAR4 / RAR5 comics',
  ),
  FormatHandlerOption(
    label: 'TXT',
    primaryKey: 'txt',
    keys: <String>['txt', 'text/plain'],
    detail: 'Plain text',
  ),
  FormatHandlerOption(
    label: 'HTML',
    primaryKey: 'html',
    keys: <String>['html', 'htm', 'text/html'],
    detail: 'HTML documents',
  ),
  FormatHandlerOption(
    label: 'Markdown',
    primaryKey: 'md',
    keys: <String>['md', 'text/markdown'],
    detail: 'Markdown documents',
  ),
];
