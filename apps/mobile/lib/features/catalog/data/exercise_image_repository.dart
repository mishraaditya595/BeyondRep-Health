import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../domain/exercise_image_index.dart';

/// True for bytes that start like a WebP file: the ASCII tags `R I F F` and,
/// after a 4-byte size, `W E B P`.
bool looksLikeWebp(Uint8List bytes) {
  if (bytes.length <= 12) return false;
  const riff = [0x52, 0x49, 0x46, 0x46];
  const webp = [0x57, 0x45, 0x42, 0x50];
  for (var i = 0; i < 4; i++) {
    if (bytes[i] != riff[i] || bytes[8 + i] != webp[i]) return false;
  }
  return true;
}

/// Downloads exercise drawings on demand from the public Supabase Storage
/// bucket and keeps them in [cacheDir] (ADR-0025). Never throws: anything that
/// goes wrong is "no image" and the caller shows the fallback tile. Requests
/// carry no credentials.
class ExerciseImageRepository {
  ExerciseImageRepository({
    required this.client,
    required this.cacheDir,
    required this.baseUrl,
    DateTime Function()? now,
    this.isValidImage = looksLikeWebp,
    this.timeout = const Duration(seconds: 8),
    this.maxConcurrent = 4,
  }) : now = now ?? DateTime.now;

  final http.Client client;
  final Directory cacheDir;
  final Uri baseUrl;
  final DateTime Function() now;
  final bool Function(Uint8List) isValidImage;
  final Duration timeout;
  final int maxConcurrent;

  static const _indexMaxAge = Duration(days: 1);
  static const _backoff = Duration(hours: 1);
  static const _bucketPath = 'storage/v1/object/public/exercise-images/v1';

  final _inFlight = <String, Future<List<File>>>{};
  final _failedAt = <String, DateTime>{};
  final _waiting = Queue<Completer<void>>();
  var _running = 0;
  Future<ExerciseImageIndex>? _indexLoad;
  ExerciseImageIndex? _index;
  DateTime? _indexFailedAt;

  /// The cached frames of [exerciseId] (start, then finish), downloading them
  /// first when needed. Empty when there is no drawing or it is unavailable.
  Future<List<File>> frames(String exerciseId) =>
      _inFlight[exerciseId] ??= _load(exerciseId).whenComplete(() {
        // A block body: returning the removed future would make it wait on
        // itself.
        _inFlight.remove(exerciseId);
      });

  /// Warms the cache for [ids] in the background.
  Future<void> prefetch(Iterable<String> ids) async {
    await Future.wait(ids.map(frames));
  }

  Future<List<File>> _load(String exerciseId) async {
    try {
      final failed = _failedAt[exerciseId];
      if (failed != null && now().difference(failed) < _backoff) return [];
      final count = (await _loadIndex()).framesFor(exerciseId);
      if (count == 0) return [];
      final files = <File>[];
      for (var i = 0; i < count; i++) {
        final file = File('${cacheDir.path}/$exerciseId/$i.webp');
        if (!file.existsSync()) {
          final ok = await _download(exerciseId, i, file);
          if (!ok) {
            _failedAt[exerciseId] = now();
            return [];
          }
        }
        files.add(file);
      }
      _failedAt.remove(exerciseId);
      return files;
    } on Object {
      _failedAt[exerciseId] = now();
      return [];
    }
  }

  Future<bool> _download(String exerciseId, int frame, File target) async {
    await _acquire();
    try {
      final response = await client
          .get(_url('$exerciseId/$frame.webp'))
          .timeout(timeout);
      if (response.statusCode != 200 || !isValidImage(response.bodyBytes)) {
        return false;
      }
      target.parent.createSync(recursive: true);
      final temp = File('${target.path}.part');
      temp.writeAsBytesSync(response.bodyBytes, flush: true);
      temp.renameSync(target.path);
      return true;
    } on Object {
      return false;
    } finally {
      _release();
    }
  }

  Uri _url(String tail) {
    final base = baseUrl.toString().replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base/$_bucketPath/$tail');
  }

  Future<ExerciseImageIndex> _loadIndex() {
    if (_indexFresh()) return Future.value(_index ??= _readCachedIndex());
    return _indexLoad ??= _refreshIndex().whenComplete(() {
      _indexLoad = null;
    });
  }

  /// True when the cached index was confirmed less than a day ago.
  bool _indexFresh() {
    final checked = _readMeta()['checkedMs'];
    if (checked is! int) return false;
    final at = DateTime.fromMillisecondsSinceEpoch(checked, isUtc: true);
    return now().difference(at) < _indexMaxAge;
  }

  File get _indexFile => File('${cacheDir.path}/index.json');
  File get _metaFile => File('${cacheDir.path}/index.meta');

  Map<String, Object?> _readMeta() {
    try {
      final data = jsonDecode(_metaFile.readAsStringSync());
      return data is Map ? Map<String, Object?>.from(data) : {};
    } on Object {
      return {};
    }
  }

  ExerciseImageIndex _readCachedIndex() {
    try {
      return ExerciseImageIndex.parse(_indexFile.readAsStringSync());
    } on Object {
      return ExerciseImageIndex.empty;
    }
  }

  Future<ExerciseImageIndex> _refreshIndex() async {
    final cached = _readCachedIndex();
    final failedAt = _indexFailedAt;
    if (failedAt != null && now().difference(failedAt) < _backoff) {
      return _index = cached;
    }
    final etag = _readMeta()['etag'];
    try {
      final response = await client
          .get(
            _url('index.json'),
            headers: {
              if (etag is String && cached != ExerciseImageIndex.empty)
                'If-None-Match': etag,
            },
          )
          .timeout(timeout);
      if (response.statusCode == 304 && cached != ExerciseImageIndex.empty) {
        _writeMeta(etag as String?);
        return _index = cached;
      }
      if (response.statusCode == 200) {
        final parsed = ExerciseImageIndex.parse(response.body);
        if (parsed != ExerciseImageIndex.empty) {
          cacheDir.createSync(recursive: true);
          _indexFile.writeAsStringSync(response.body, flush: true);
          _writeMeta(response.headers['etag']);
          return _index = parsed;
        }
      }
    } on Object {
      // Fall through to the cached index.
    }
    _indexFailedAt = now();
    return _index = cached;
  }

  void _writeMeta(String? etag) {
    try {
      cacheDir.createSync(recursive: true);
      _metaFile.writeAsStringSync(
        jsonEncode({'etag': ?etag, 'checkedMs': now().millisecondsSinceEpoch}),
      );
    } on Object {
      // The cache is best effort.
    }
  }

  Future<void> _acquire() async {
    if (_running < maxConcurrent) {
      _running++;
      return;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    await turn.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    } else {
      _running--;
    }
  }
}
