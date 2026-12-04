import 'package:beyondrep/features/widgets/application/widget_destination.dart';
import 'package:beyondrep/features/watch/widgets/live_watch_workout_card.dart';
import 'package:flutter_test/flutter_test.dart';

const _plan = '3f2a9c1e-8b7d-4e6f-9a0b-1c2d3e4f5a6b';
const _foreignPlan = '9c1e3f2a-7d8b-4a0b-8e6f-5a6b1c2d3e4f';

String _route(
  String link, {
  String? next = _plan,
  bool phone = false,
  bool watch = false,
}) => widgetRouteFor(
  link,
  nextPlanUuid: next,
  hasPhoneSession: phone,
  hasWatchSession: watch,
);

void main() {
  group('allowlisted destinations', () {
    test('today opens /today', () {
      expect(_route('beyondrep://open/today'), '/today');
    });

    test('train opens /train', () {
      expect(_route('beyondrep://open/train'), '/train');
    });

    test('workout/next with the next plan id opens /today', () {
      expect(_route('beyondrep://open/workout/next?id=$_plan'), '/today');
    });

    test('workout/next with no query opens /train', () {
      expect(_route('beyondrep://open/workout/next'), '/train');
    });

    test('workout/next with no next plan opens /train', () {
      expect(
        _route('beyondrep://open/workout/next?id=$_plan', next: null),
        '/train',
      );
    });

    test('workout/active with a phone session opens the phone workout', () {
      expect(
        _route('beyondrep://open/workout/active', phone: true),
        '/train/workout',
      );
    });

    test('workout/active with only a watch session opens the watch mirror', () {
      expect(
        _route('beyondrep://open/workout/active', watch: true),
        liveWatchWorkoutRoute,
      );
    });

    test('workout/active prefers the phone session when both are live', () {
      expect(
        _route('beyondrep://open/workout/active', phone: true, watch: true),
        '/train/workout',
      );
    });

    test('workout/active with no session opens /train', () {
      expect(_route('beyondrep://open/workout/active'), '/train');
    });

    test('progress opens /progress', () {
      expect(_route('beyondrep://open/progress'), '/progress');
    });

    test('recovery opens /progress', () {
      expect(_route('beyondrep://open/recovery'), '/progress');
    });

    test('health opens /health', () {
      expect(_route('beyondrep://open/health'), '/health');
    });

    test('health/energy opens /health/readiness', () {
      expect(_route('beyondrep://open/health/energy'), '/health/readiness');
    });

    test('health sub-pages open their own route', () {
      expect(_route('beyondrep://open/health/sleep'), '/health/sleep');
      expect(_route('beyondrep://open/health/heart'), '/health/heart');
      expect(_route('beyondrep://open/health/activity'), '/health/activity');
      expect(_route('beyondrep://open/health/body'), '/health/body');
    });
  });

  group('fallback to /today', () {
    test('foreign plan id goes to train', () {
      expect(
        _route('beyondrep://open/workout/next?id=$_foreignPlan'),
        '/train',
      );
    });

    test('extra query key goes to today', () {
      expect(_route('beyondrep://open/workout/next?id=$_plan&x=1'), '/today');
    });

    test('dot segments go to today', () {
      expect(_route('beyondrep://open/../health'), '/today');
      expect(_route('beyondrep://open/./health'), '/today');
      expect(_route('beyondrep://open/%2e%2e/health'), '/today');
    });

    test('uppercase host goes to today', () {
      expect(_route('beyondrep://OPEN/health'), '/today');
    });

    test('uppercase scheme goes to today', () {
      expect(_route('BEYONDREP://open/health'), '/today');
    });

    test('https scheme goes to today', () {
      expect(_route('https://open/health'), '/today');
    });

    test('other host goes to today', () {
      expect(_route('beyondrep://close/health'), '/today');
    });

    test('query on today goes to today', () {
      expect(_route('beyondrep://open/today?id=$_plan'), '/today');
      expect(_route('beyondrep://open/today?x=1'), '/today');
    });

    test('health/energy with an id goes to today', () {
      expect(_route('beyondrep://open/health/energy?id=$_plan'), '/today');
    });

    test('query on train goes to today', () {
      expect(_route('beyondrep://open/train?id=$_plan'), '/today');
    });

    test('malformed uuid goes to today', () {
      expect(_route('beyondrep://open/workout/next?id=not-a-uuid'), '/today');
      expect(_route('beyondrep://open/workout/next?id='), '/today');
      expect(
        _route(
          'beyondrep://open/workout/next?id=%33f2a9c1e-8b7d-4e6f-9a0b-1c2d3e4f5a6b',
        ),
        '/today',
      );
    });

    test('uuid in the wrong case does not match the next plan', () {
      expect(
        _route('beyondrep://open/workout/next?id=${_plan.toUpperCase()}'),
        '/train',
      );
    });

    test('extra path segments go to today', () {
      expect(_route('beyondrep://open/health/energy/extra'), '/today');
      expect(_route('beyondrep://open/today/'), '/today');
      expect(_route('beyondrep://open//today'), '/today');
    });

    test('unknown destination goes to today', () {
      expect(_route('beyondrep://open/settings'), '/today');
      expect(_route('beyondrep://open/'), '/today');
      expect(_route('beyondrep://open'), '/today');
    });

    test('user info, port and fragment go to today', () {
      expect(_route('beyondrep://user@open/health'), '/today');
      expect(_route('beyondrep://open:80/health'), '/today');
      expect(_route('beyondrep://open/health#x'), '/today');
    });

    test('empty and leading-space links go to today', () {
      expect(_route(''), '/today');
      expect(_route(' beyondrep://open/train'), '/today');
    });
  });

  // Keep in sync with Links.ALL_STATIC in
  // android/app/src/main/kotlin/in/beyondrep/app/widgets/Links.kt.
  group('Android widget links', () {
    const links = [
      'beyondrep://open/today',
      'beyondrep://open/train',
      'beyondrep://open/workout/active',
      'beyondrep://open/progress',
      'beyondrep://open/recovery',
      'beyondrep://open/health',
      'beyondrep://open/health/energy',
      'beyondrep://open/health/sleep',
      'beyondrep://open/health/heart',
      'beyondrep://open/health/activity',
      'beyondrep://open/health/body',
      'beyondrep://open/workout/next?id=$_plan',
    ];

    for (final link in links) {
      test('$link is a recognised destination', () {
        final route = widgetRouteFor(
          link,
          nextPlanUuid: null,
          hasPhoneSession: false,
          hasWatchSession: false,
        );
        if (link == 'beyondrep://open/today') {
          expect(route, '/today');
        } else {
          expect(route, isNot('/today'));
        }
      });
    }
  });
}
