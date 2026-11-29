import 'dart:io';

import 'package:beyondrep/features/health/data/health_export_entities.dart';
import 'package:beyondrep/features/health/data/health_export_repository.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter_test/flutter_test.dart';

import '../workouts/fixtures/objectbox_pre_activity.g.dart' as pre_activity;

const _account = '11111111-1111-4111-8111-111111111111';

void main() {
  test('an old enabled settings row reopens with the distance ask unused', () {
    final dir = Directory.systemTemp.createTempSync('beyondrep-distflag-');
    try {
      final old = Store(pre_activity.getObjectBoxModel(), directory: dir.path);
      old.box<HealthExportSettingEntity>().put(
        HealthExportSettingEntity(ownerAccountId: _account, enabledAtMs: 1234),
      );
      old.close();

      final upgraded = Store(getObjectBoxModel(), directory: dir.path);
      try {
        final repo = ObjectBoxHealthExportRepository(upgraded);
        expect(repo.isEnabled(_account), isTrue);
        expect(repo.distanceAccessAsked(_account), isFalse);
        repo.markDistanceAccessAsked(_account);
        expect(repo.distanceAccessAsked(_account), isTrue);
        expect(repo.isEnabled(_account), isTrue);
        expect(
          upgraded.box<HealthExportSettingEntity>().getAll().single.enabledAtMs,
          1234,
        );
      } finally {
        upgraded.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
