import 'dart:async';

import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/core/units/weight_unit_setting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('defaults to kilograms', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(weightUnitProvider), LoadUnit.kg);
    await settle();
    expect(container.read(weightUnitProvider), LoadUnit.kg);
  });

  test('persists pounds and reloads pounds', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    addTearDown(first.dispose);
    await first.read(weightUnitProvider.notifier).choose(LoadUnit.lb);
    expect(first.read(weightUnitProvider), LoadUnit.lb);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('weight_unit'), 'lb');

    final second = ProviderContainer();
    addTearDown(second.dispose);
    expect(second.read(weightUnitProvider), LoadUnit.kg);
    await settle();
    expect(second.read(weightUnitProvider), LoadUnit.lb);
  });

  test('an unknown saved value keeps kilograms', () async {
    SharedPreferences.setMockInitialValues({'weight_unit': 'stone'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(weightUnitProvider);
    await settle();
    expect(container.read(weightUnitProvider), LoadUnit.kg);
  });

  test('unknown is not a choice', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      () =>
          container.read(weightUnitProvider.notifier).choose(LoadUnit.unknown),
      throwsArgumentError,
    );
  });

  test('a choice made before the saved value loads wins', () async {
    SharedPreferences.setMockInitialValues({'weight_unit': 'kg'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(weightUnitProvider);
    unawaited(container.read(weightUnitProvider.notifier).choose(LoadUnit.lb));
    await settle();
    await settle();
    expect(container.read(weightUnitProvider), LoadUnit.lb);
  });
}
