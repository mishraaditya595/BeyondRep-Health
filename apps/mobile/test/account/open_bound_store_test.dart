import 'dart:io';

import 'package:beyondrep/core/storage/account_store.dart';
import 'package:flutter_test/flutter_test.dart';

const _account = '33333333-3333-4333-8333-333333333333';

void main() {
  test(
    'a failed store-open migration closes the store so a retry opens',
    () async {
      final base = Directory.systemTemp.createTempSync('beyondrep-open-');
      addTearDown(() => base.deleteSync(recursive: true));

      await expectLater(
        openBoundAccountStore(
          _account,
          projectHost: 'example.test',
          baseDirectory: base,
          migrate: (_) => throw StateError('migration failed'),
        ),
        throwsStateError,
      );

      final store = await openBoundAccountStore(
        _account,
        projectHost: 'example.test',
        baseDirectory: base,
      );
      store.close();
    },
  );
}
