import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/video_project.dart';

/// Persists each [VideoProject] (including its transcript words) as an
/// individual JSON file under `<appDocs>/projects/<id>.json` instead of
/// cramming all projects into a single [SharedPreferences] string.
class ProjectStorageService {
  static const String legacyPrefsKey = 'projects';

  final Future<Directory> Function()? _baseDirProvider;

  ProjectStorageService({Future<Directory> Function()? baseDirProvider})
    : _baseDirProvider = baseDirProvider;

  Future<Directory> _projectsDir() async {
    final base = _baseDirProvider != null
        ? await _baseDirProvider()
        : await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'projects'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Migrates legacy projects stored in [SharedPreferences] into per-project
  /// JSON files, then removes the legacy key so startup stays lightweight.
  Future<void> migrateFromSharedPreferences(SharedPreferences prefs) async {
    final raw = prefs.getString(legacyPrefsKey);
    if (raw == null || raw.isEmpty) return;

    try {
      final list = jsonDecode(raw) as List<dynamic>;
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final project = VideoProject.fromJson(item);
          if (project.id.isNotEmpty) {
            await saveProject(project);
          }
        }
      }
      await prefs.remove(legacyPrefsKey);
    } catch (e) {
      debugPrint('[storage] migration failed: $e');
    }
  }

  Future<List<VideoProject>> loadAllProjects() async {
    final dir = await _projectsDir();
    final projects = <VideoProject>[];
    await for (final entity in dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final raw = await entity.readAsString();
        final json = jsonDecode(raw);
        if (json is Map<String, dynamic>) {
          projects.add(VideoProject.fromJson(json));
        }
      } catch (e) {
        debugPrint('[storage] failed to load ${entity.path}: $e');
      }
    }
    projects.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return projects;
  }

  Future<void> saveProject(VideoProject project) async {
    if (project.id.isEmpty) return;
    final dir = await _projectsDir();
    final safeId = project.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File(p.join(dir.path, '$safeId.json'));
    final tmpFile = File('${file.path}.tmp');
    await tmpFile.writeAsString(jsonEncode(project.toJson()), flush: true);
    if (await file.exists()) await file.delete();
    await tmpFile.rename(file.path);
  }

  Future<void> deleteProject(String projectId) async {
    if (projectId.isEmpty) return;
    final dir = await _projectsDir();
    final safeId = projectId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File(p.join(dir.path, '$safeId.json'));
    if (await file.exists()) {
      await file.delete();
    }
  }
}
