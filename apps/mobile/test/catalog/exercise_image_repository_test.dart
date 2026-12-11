import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:beyondrep/features/catalog/data/exercise_image_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Uint8List webp([int tail = 0]) => Uint8List.fromList([
  ...ascii.encode('RIFF'),
  0,
  0,
  0,
  0,
  ...ascii.encode('WEBP'),
  tail,
]);

const id = 'builtin.v1.face-pull';
const indexJson = '{"version":1,"frames":{"$id":2}}';

void main() {
  late Directory dir;
  late List<http.Request> requests;
  late DateTime clock;
  late Map<String, http.Response Function(http.Request)> routes;

  ExerciseImageRepository build({http.Client? client}) =>
      ExerciseImageRepository(
        client:
            client ??
            MockClient((request) async {
              requests.add(request);
              final handler = routes[request.url.path.split('/v1/').last];
              return handler == null
                  ? http.Response('', 404)
                  : handler(request);
            }),
        cacheDir: dir,
        baseUrl: Uri.parse('https://example.invalid'),
        now: () => clock,
      );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ex_images');
    addTearDown(() => dir.deleteSync(recursive: true));
    requests = [];
    clock = DateTime.utc(2026, 12, 11, 8);
    routes = {
      'index.json': (_) =>
          http.Response(indexJson, 200, headers: {'etag': '"e1"'}),
      '$id/0.webp': (_) => http.Response.bytes(webp(0), 200),
      '$id/1.webp': (_) => http.Response.bytes(webp(1), 200),
    };
  });

  test('downloads both frames, then serves them from disk', () async {
    final repo = build();
    final first = await repo.frames(id);
    expect(first, hasLength(2));
    expect(first.first.readAsBytesSync(), webp(0));
    final before = requests.length;
    final second = await build().frames(id);
    expect(second.map((f) => f.path), first.map((f) => f.path));
    expect(requests.length, before, reason: 'a warm cache makes no request');
  });

  test('requests carry no credentials and use the public path', () async {
    await build().frames(id);
    for (final r in requests) {
      expect(
        r.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
      );
      expect(
        r.url.path,
        startsWith('/storage/v1/object/public/exercise-images/v1/'),
      );
    }
  });

  test('two callers for one exercise download it once', () async {
    final repo = build();
    final results = await Future.wait([repo.frames(id), repo.frames(id)]);
    expect(results.first, hasLength(2));
    expect(requests.where((r) => r.url.path.endsWith('0.webp')), hasLength(1));
  });

  test('an unlisted exercise gives no frames and no image request', () async {
    final frames = await build().frames('builtin.v1.unknown');
    expect(frames, isEmpty);
    expect(requests.where((r) => r.url.path.endsWith('.webp')), isEmpty);
  });

  test('offline gives no frames and does not throw', () async {
    final repo = build(
      client: MockClient((_) async => throw const SocketException('offline')),
    );
    expect(await repo.frames(id), isEmpty);
  });

  test('a failed exercise is not retried for an hour', () async {
    routes['$id/1.webp'] = (_) => http.Response('', 404);
    final repo = build();
    expect(await repo.frames(id), isEmpty);
    final count = requests.length;
    expect(await repo.frames(id), isEmpty);
    expect(requests.length, count, reason: 'backed off');
    clock = clock.add(const Duration(minutes: 61));
    routes['$id/1.webp'] = (_) => http.Response.bytes(webp(1), 200);
    expect(await repo.frames(id), hasLength(2));
  });

  test('corrupt bytes are never cached', () async {
    routes['$id/0.webp'] = (_) => http.Response.bytes([1, 2, 3], 200);
    final repo = build();
    expect(await repo.frames(id), isEmpty);
    clock = clock.add(const Duration(hours: 2));
    routes['$id/0.webp'] = (_) => http.Response.bytes(webp(0), 200);
    expect(await repo.frames(id), hasLength(2));
  });

  test(
    'the index is reused for a day, then revalidated with its ETag',
    () async {
      final repo = build();
      await repo.frames(id);
      expect(
        requests.where((r) => r.url.path.endsWith('index.json')),
        hasLength(1),
      );
      clock = clock.add(const Duration(hours: 25));
      routes['index.json'] = (r) => r.headers['if-none-match'] == '"e1"'
          ? http.Response('', 304)
          : http.Response(indexJson, 200);
      expect(await build().frames(id), hasLength(2));
      final index = requests
          .where((r) => r.url.path.endsWith('index.json'))
          .toList();
      expect(index, hasLength(2));
      expect(index.last.headers['if-none-match'], '"e1"');
    },
  );

  test('a failing index refresh keeps using the cached index', () async {
    await build().frames(id);
    clock = clock.add(const Duration(hours: 25));
    routes['index.json'] = (_) => http.Response('', 500);
    expect(await build().frames(id), hasLength(2));
  });

  test('prefetch downloads in the background without throwing', () async {
    final repo = build();
    await repo.prefetch([id, 'builtin.v1.unknown']);
    expect(await repo.frames(id), hasLength(2));
  });

  test('at most four downloads run at once', () async {
    final ids = [for (var i = 0; i < 8; i++) 'builtin.v1.e$i'];
    routes['index.json'] = (_) => http.Response(
      jsonEncode({
        'version': 1,
        'frames': {for (final e in ids) e: 1},
      }),
      200,
    );
    var running = 0;
    var peak = 0;
    final repo = build(
      client: MockClient((request) async {
        if (request.url.path.endsWith('index.json')) {
          return routes['index.json']!(request);
        }
        running++;
        if (running > peak) peak = running;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        running--;
        return http.Response.bytes(webp(), 200);
      }),
    );
    await repo.prefetch(ids);
    expect(peak, lessThanOrEqualTo(4));
    expect(peak, greaterThan(1));
  });
}
