import 'package:beyondrep/core/design/dot_number.dart';
import 'package:flutter_test/flutter_test.dart';

/// The dot-matrix number showing [value] (it has no Text to find).
Finder dotNumber(String value) =>
    find.byWidgetPredicate((w) => w is NsDotNumber && w.value == value);
