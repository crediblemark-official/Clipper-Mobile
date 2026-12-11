import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:clipper_mobile/core/models/video_project.dart';
import 'package:clipper_mobile/core/models/video_segment.dart';
import 'package:clipper_mobile/core/models/video_source.dart';
import 'package:clipper_mobile/core/providers/clipper_provider.dart';
import 'package:clipper_mobile/core/providers/theme_provider.dart';
import 'package:clipper_mobile/core/services/project_storage_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ClipperNotifier state actions', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('clipper_notifier_test_');
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('addManualSegment and updateSegmentTranscript update state', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = ProjectStorageService(baseDirProvider: () async => tempDir);
      final container = ProviderContainer(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          clipperProvider.overrideWith(
            (ref) => ClipperNotifier(ref, storageService: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipperProvider.notifier);
      await notifier.initializationDone;
      final project = VideoProject(
        id: 'p1',
        source: VideoSource(
          id: 'p1',
          title: 'Video 1',
          pathOrUrl: '',
          type: VideoSourceType.local,
          duration: const Duration(minutes: 3),
        ),
        createdAt: DateTime.now(),
        segments: [
          VideoSegment(
            id: 'seg_1',
            title: 'Seg 1',
            startTime: Duration.zero,
            endTime: const Duration(seconds: 30),
            viralScore: 90,
            summary: 'S',
            transcript: 'awal',
          ),
        ],
      );
      notifier.loadProject(project);
      notifier.addManualSegment();

      final afterAdd = container.read(clipperProvider);
      expect(afterAdd.segments.length, equals(2));
      final added = afterAdd.segments.last;
      expect(added.startTime.inSeconds, equals(30));
      expect(added.endTime.inSeconds, equals(60));

      notifier.updateSegmentTranscript(added.id, 'teks baru');
      final afterEdit = container.read(clipperProvider);
      expect(afterEdit.segments.last.transcript, equals('teks baru'));
    });

    test('deleteRenderedClip removes file and updates history', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = ProjectStorageService(baseDirProvider: () async => tempDir);
      final clipFile = File('${tempDir.path}/clip_1.mp4');
      await clipFile.writeAsString('dummy');

      final container = ProviderContainer(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          clipperProvider.overrideWith(
            (ref) => ClipperNotifier(ref, storageService: storage),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(clipperProvider.notifier);
      await notifier.initializationDone;
      notifier.state = notifier.state.copyWith(
        renderedClipsHistory: [clipFile.path],
        lastExportedPaths: [clipFile.path],
        lastExportedPath: clipFile.path,
      );

      await notifier.deleteRenderedClip(clipFile.path);

      final updated = container.read(clipperProvider);
      expect(await clipFile.exists(), isFalse);
      expect(updated.renderedClipsHistory, isEmpty);
      expect(updated.lastExportedPaths, isEmpty);
      expect(updated.lastExportedPath, isNull);
    });
  });
}
