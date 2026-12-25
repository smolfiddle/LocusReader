import 'package:flutter_test/flutter_test.dart';
import 'package:locus_reader/core/contracts.dart';

// D15/D73/D90: frozen MethodChannel mapping checks independent of UI state.
void main() {
  test('tier strings map to the three D73 tiers', () {
    expect(tierFromString('DIRECT'), SourceTier.direct);
    expect(tierFromString('PERSISTENT'), SourceTier.persistent);
    expect(tierFromString('CHUNKED'), SourceTier.chunked);
    expect(tierFromString(null), SourceTier.direct);
  });

  test(
    'BookRecord.fromMap carries provider identity metadata only (AC-119)',
    () {
      final book = BookRecord.fromMap(<String, dynamic>{
        LocusMethods.resSessionUuid: 'uuid-1',
        LocusMethods.resHash: 'a' * 64,
        LocusMethods.resTitle: 'Quiet Book',
        LocusMethods.resFormat: 'epub',
        LocusMethods.resProgress: 0.5,
        LocusMethods.resLocator: 'cfi:/6/2',
        'lastUri': 'content://provider/document/1',
        'authority': 'com.android.externalstorage.documents',
        'displayName': 'quiet.epub',
        'lastOpened': 42,
        'providerRoot': 'primary:Books',
      });
      expect(book.authority, 'com.android.externalstorage.documents');
      expect(book.displayName, 'quiet.epub');
      expect(book.providerRoot, 'primary:Books');
      expect(book.progress, 0.5);
    },
  );
}
