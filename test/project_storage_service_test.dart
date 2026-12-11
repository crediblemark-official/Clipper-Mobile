import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:clipper_mobile/core/models/video_project.dart';
import 'package:clipper_mobile/core/models/video_source.dart';
import 'package:clipper_mobile/core/services/project_storage_service.dart';

void main() {
  group('ProjectStorageService', () {
    late Directory tempDir;
    late ProjectStorageService storage;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('clipper_storage_test_');
      storage = ProjectStorageService(baseDirProvider: () async => tempDir);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('save, load, and delete project', () async {
      final project = VideoProject(
        id: 'proj_1',
        source: VideoSource(
          id: 'proj_1',
          title: 'Demo Video',
          pathOrUrl: '/tmp/demo.mp4',
          type: VideoSourceType.local,
          duration: const Duration(minutes: 5),
        ),
        createdAt: DateTime(2026, 12, 11),
      );

      await storage.saveProject(project);
      final loaded = await storage.loadAllProjects();
      expect(loaded.length, equals(1));
      expect(loaded.first.id, equals('proj_1'));
      expect(loaded.first.source.title, equals('Demo Video'));

      await storage.deleteProject('proj_1');
      final afterDelete = await storage.loadAllProjects();
      expect(afterDelete, isEmpty);
    });

    test('migrates legacy projects from SharedPreferences and removes key', () async {
      final legacyProject = VideoProject(
        id: 'legacy_1',
        source: VideoSource(
          id: 'legacy_1',
          title: 'Legacy Video',
          pathOrUrl: '/tmp/legacy.mp4',
          type: VideoSourceType.local,
          duration: const Duration(minutes: 2),
        ),
        createdAt: DateTime(2026, 12, 10),
      );

      SharedPreferences.setMockInitialValues({
        ProjectStorageService.legacyPrefsKey: jsonEncode([legacyProject.toJson()]),
      });
      final prefs = await SharedPreferences.getInstance();

      await storage.migrateFromSharedPreferences(prefs);

      expect(prefs.getString(ProjectStorageService.legacyPrefsKey), isNull);
      final loaded = await storage.loadAllProjects();
      expect(loaded.length, equals(1));
      expect(loaded.first.id, equals('legacy_1'));
    });
  });
}
