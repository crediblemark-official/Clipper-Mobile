import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../models/video_source.dart';
import '../models/video_segment.dart';
import '../models/subtitle_style.dart';
import '../models/video_project.dart';
import '../models/transcribed_word.dart';
import '../services/highlight_detector_service.dart';
import '../services/ffmpeg_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/whisper_service.dart';
import '../services/local_llm_service.dart';
import '../services/face_tracking_service.dart';
import '../services/project_storage_service.dart';
import 'clipper_state.dart';
import 'theme_provider.dart';

class ClipperNotifier extends StateNotifier<ClipperState> {
  final Ref _ref;
  final HighlightDetectorService _highlightDetector =
      HighlightDetectorService();
  final FFmpegService _ffmpegService = FFmpegService();
  final WhisperService _whisperService = WhisperService();
  final LocalLlmService _llmService = LocalLlmService();
  final ProjectStorageService _storageService;
  FaceTrackingService? _faceTrackingService;
  late final Future<void> _initFuture;
  bool _cancelRequested = false;

  FaceTrackingService get _faceTracker =>
      _faceTrackingService ??= FaceTrackingService(ffmpegService: _ffmpegService);

  @visibleForTesting
  Future<void> get initializationDone => _initFuture;

  static const _transcribeLangKey = 'transcribe_lang';
  static const _whisperModelKey = 'whisper_model';

  /// Last project list that was written to disk, used to avoid redundant
  /// writes while other fields (progress, status) change constantly.
  List<VideoProject> _lastPersistedProjects = const [];

  ClipperNotifier(
    this._ref, {
    ProjectStorageService? storageService,
    FaceTrackingService? initialFaceTrackingService,
  }) : _storageService = storageService ?? ProjectStorageService(),
       _faceTrackingService = initialFaceTrackingService,
       super(
         ClipperState(
           transcribeLang: _restoreTranscribeLang(_ref.read(prefsProvider)),
           whisperModel: _restoreWhisperModel(_ref.read(prefsProvider)),
         ),
       ) {
    _initFuture = _initProjectsAsync();
  }

  Future<void> _initProjectsAsync() async {
    final prefs = _ref.read(prefsProvider);
    await _storageService.migrateFromSharedPreferences(prefs);
    final projects = await _storageService.loadAllProjects();
    if (!mounted) return;
    final history = <String>[];
    final seen = <String>{};
    for (final project in projects) {
      for (final path in project.exportedClipPaths.reversed) {
        if (seen.add(path) && File(path).existsSync()) {
          history.add(path);
        }
      }
    }
    _lastPersistedProjects = projects;
    state = state.copyWith(
      projects: projects,
      renderedClipsHistory: history,
    );
  }

  @override
  set state(ClipperState value) {
    super.state = value;
    if (!identical(value.projects, _lastPersistedProjects)) {
      final previous = _lastPersistedProjects;
      _lastPersistedProjects = value.projects;
      _syncProjectsToDisk(previous, value.projects);
    }
  }

  static String _restoreTranscribeLang(SharedPreferences prefs) =>
      prefs.getString(_transcribeLangKey) ?? 'auto';

  static String _restoreWhisperModel(SharedPreferences prefs) =>
      prefs.getString(_whisperModelKey) ?? 'tiny';

  Future<void> _syncProjectsToDisk(
    List<VideoProject> previous,
    List<VideoProject> next,
  ) async {
    final nextIds = next.map((p) => p.id).toSet();
    for (final oldProj in previous) {
      if (!nextIds.contains(oldProj.id)) {
        await _storageService.deleteProject(oldProj.id);
      }
    }
    final prevMap = {for (final p in previous) p.id: p};
    for (final proj in next) {
      if (!identical(prevMap[proj.id], proj)) {
        await _storageService.saveProject(proj);
      }
    }
  }

  /// Whisper's language code for transcription (`auto`, `id`, `en`, ...),
  /// persisted across sessions.
  void setTranscribeLang(String lang) {
    _ref.read(prefsProvider).setString(_transcribeLangKey, lang);
    state = state.copyWith(transcribeLang: lang);
  }

  /// Whisper model key (`tiny`|`base`), persisted across sessions.
  void setWhisperModel(String key) {
    _ref.read(prefsProvider).setString(_whisperModelKey, key);
    _whisperService.model = WhisperService.resolveModel(key);
    state = state.copyWith(whisperModel: key);
  }

  /// Pick a local video file from user device
  Future<void> pickLocalVideo() async {
    try {
      final result = await FilePicker.pickFile(
        type: FileType.video,
      );

      if (result != null && result.path != null) {
        final filePath = result.path!;
        final file = File(filePath);

        state = state.copyWith(
          isLoading: true,
          statusMessage: 'Membaca video lokal...',
        );

        final probe = await _ffmpegService.probeVideo(filePath);

        final source = VideoSource(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          title: result.name,
          pathOrUrl: filePath,
          type: VideoSourceType.local,
          duration: probe.duration,
        );

        await _analyzeSource(source, file);
      }
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        analysisStage: AnalysisStage.idle,
        statusMessage: 'Gagal memilih video: $e',
      );
    }
  }



  /// Inserts or updates a [VideoProject] in the library (Pustaka).
  void _upsertProject(
    VideoSource source,
    File? videoFile,
    List<VideoSegment> segments, {
    List<WhisperWord> words = const [],
  }) {
    final existingIndex = state.projects.indexWhere((p) => p.id == source.id);
    final updatedProjects = List<VideoProject>.from(state.projects);
    final persistedWords =
        words
            .map(
              (w) => TranscribedWord(
                word: w.word,
                startSec: w.start.inMilliseconds / 1000.0,
                endSec: w.end.inMilliseconds / 1000.0,
              ),
            )
            .toList();
    if (existingIndex >= 0) {
      updatedProjects[existingIndex] = updatedProjects[existingIndex].copyWith(
        source: source,
        localFile: videoFile,
        segments: segments,
        transcribedWords:
            persistedWords.isNotEmpty
                ? persistedWords
                : updatedProjects[existingIndex].transcribedWords,
      );
    } else {
      final newProject = VideoProject(
        id: source.id,
        source: source,
        localFile: videoFile,
        createdAt: DateTime.now(),
        status: ClippingStatus.unclipped,
        segments: segments,
        transcribedWords: persistedWords,
      );
      updatedProjects.insert(0, newProject);
    }
    state = state.copyWith(projects: updatedProjects);
  }

  /// Runs Local Whisper Transcription & AI Highlight Detection
  Future<void> _analyzeSource(VideoSource source, File videoFile) async {
    state = state.copyWith(
      currentSource: source,
      localVideoFile: videoFile,
      analysisStage: AnalysisStage.transcribing,
      analysisProgress: 0.0,
      statusMessage: 'Menyiapkan transkripsi...',
    );

    var words = <WhisperWord>[];

    if (words.isEmpty) {
      _whisperService.model = WhisperService.resolveModel(state.whisperModel);
      if (!await _whisperService.hasLocalModel()) {
        state = state.copyWith(
          currentSource: null,
          localVideoFile: null,
          isLoading: false,
          analysisStage: AnalysisStage.idle,
          statusMessage:
              'Model Whisper belum diunduh. Buka Pengaturan → Model AI untuk mengunduh.',
        );
        return;
      }

      state = state.copyWith(
        analysisStage: AnalysisStage.transcribing,
        analysisProgress: 0.0,
        statusMessage: 'Mengekstrak audio 16kHz dari video...',
      );

      final audioFile = await _whisperService.extractAudioForWhisper(
        videoFile.path,
        onProgress: (p) {
          final audioProgress = p * 0.15;
          state = state.copyWith(
            analysisStage: AnalysisStage.transcribing,
            analysisProgress: audioProgress,
            statusMessage:
                'Mengekstrak audio dari video (${(audioProgress * 100).toInt()}%)...',
          );
        },
      );

      state = state.copyWith(
        analysisStage: AnalysisStage.transcribing,
        analysisProgress: 0.15,
        statusMessage: 'Transkripsi Whisper AI (15%)...',
      );

      try {
        words = await _whisperService.transcribeLocalAudio(
          audioFile,
          lang: state.transcribeLang,
          onProgress: (p) {
            final scaledProgress = 0.15 + (p * 0.85);
            state = state.copyWith(
              analysisStage: AnalysisStage.transcribing,
              analysisProgress: scaledProgress,
              statusMessage:
                  'Transkripsi Whisper AI (${(scaledProgress * 100).toInt()}%)...',
            );
          },
        );
      } finally {
        await _whisperService.cleanupTempAudioFile(audioFile);
      }
    }

    state = state.copyWith(
      transcribedWords: words,
      analysisStage: AnalysisStage.gradingLlm,
      analysisProgress: 0.0,
      statusMessage: 'Menganalisis segmen terbaik dengan AI...',
    );

    final finalSegments = await _extractSegments(
      source,
      words,
      statusPrefix: 'Menganalisis segmen klip',
    );

    _upsertProject(source, videoFile, finalSegments, words: words);

    state = state.copyWith(
      isLoading: false,
      statusMessage:
          'Selesai menganalisis! ${finalSegments.length} segmen klip terdeteksi (maks 1 menit/klip).',
      analysisStage: AnalysisStage.done,
      analysisProgress: 1.0,
      segments: finalSegments,
      selectedSegment: finalSegments.isNotEmpty ? finalSegments.first : null,
    );
  }

  /// Re-runs highlight detection with local LLM on the cached transcript.
  Future<void> reanalyzeSegments() async {
    final source = state.currentSource;
    final file = state.localVideoFile;
    if (source == null || file == null) return;

    final words = state.transcribedWords;

    state = state.copyWith(
      isLoading: true,
      analysisStage: AnalysisStage.gradingLlm,
      analysisProgress: 0.0,
      statusMessage: 'Menganalisis ulang segmen...',
    );

    try {
      if (words.isEmpty) {
        await _analyzeSource(source, file);
        return;
      }

      final finalSegments = await _extractSegments(
        source,
        words,
        statusPrefix: 'Menganalisis ulang segmen',
      );

      state = state.copyWith(
        isLoading: false,
        statusMessage:
            'Selesai analisis ulang! ${finalSegments.length} segmen klip.',
        analysisStage: AnalysisStage.done,
        analysisProgress: 1.0,
        segments: finalSegments,
        selectedSegment: finalSegments.isNotEmpty
            ? finalSegments.first
            : state.selectedSegment,
        projects: _syncCurrentProjectSegments(finalSegments),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        statusMessage: 'Gagal menganalisis ulang: $e',
      );
    }
  }

  /// Direct LLM highlight detection from Whisper transcript, with deterministic
  /// fallback when the local LLM is not downloaded yet.
  Future<List<VideoSegment>> _extractSegments(
    VideoSource source,
    List<WhisperWord> words, {
    required String statusPrefix,
  }) async {
    final hasLlm = await _llmService.isModelDownloaded();

    if (hasLlm && words.isNotEmpty) {
      state = state.copyWith(
        analysisStage: AnalysisStage.gradingLlm,
        analysisProgress: 0.0,
        statusMessage: 'Menganalisis segmen percakapan dengan LLM lokal (Qwen 3)...',
      );

      var llmSegments = <VideoSegment>[];
      try {
        llmSegments = await _llmService.detectSegments(
          videoTitle: source.title,
          videoDuration: source.duration,
          words: words,
          onProgress: (p) {
            state = state.copyWith(
              analysisStage: AnalysisStage.gradingLlm,
              analysisProgress: p,
              statusMessage:
                  'Menganalisis segmen dengan LLM lokal (${(p * 100).toInt()}%)...',
            );
          },
        );
      } finally {
        await _llmService.unloadModel();
      }

      if (llmSegments.isNotEmpty) {
        final minExpected = source.duration.inSeconds >= 120
            ? (source.duration.inSeconds / 180).ceil().clamp(2, 10)
            : 1;
        if (llmSegments.length >= minExpected) {
          return llmSegments;
        }
        // If the local LLM only returned 1 (or too few) segments for a long
        // video, keep them and fill remaining non-overlapping time slots so
        // a 10-minute video still produces multiple shorts across the timeline.
        final fallbackSegments = await _highlightDetector.detectHighlights(
          source,
          transcribedWords: words,
        );
        return _llmService.deduplicateSegments([
          ...llmSegments,
          ...fallbackSegments,
        ]);
      }
    }

    state = state.copyWith(
      statusMessage: hasLlm
          ? '$statusPrefix — Selesai segmentasi.'
          : '$statusPrefix — LLM belum diunduh, memakai segmentasi standar.',
    );

    return _highlightDetector.detectHighlights(
      source,
      transcribedWords: words,
    );
  }

  void deleteProject(String projectId) {
    final isCurrentActive = state.currentSource?.id == projectId;
    final updatedList = state.projects.where((p) => p.id != projectId).toList();
    state = state.copyWith(
      projects: updatedList,
      currentSource: isCurrentActive ? null : state.currentSource,
      localVideoFile: isCurrentActive ? null : state.localVideoFile,
      segments: isCurrentActive ? const [] : state.segments,
      selectedSegment: isCurrentActive ? null : state.selectedSegment,
      transcribedWords: isCurrentActive ? const [] : state.transcribedWords,
      lastExportedPath: isCurrentActive ? null : state.lastExportedPath,
      analysisStage: isCurrentActive ? AnalysisStage.idle : state.analysisStage,
      analysisProgress: isCurrentActive ? 0.0 : state.analysisProgress,
    );
  }

  void loadProject(VideoProject project) {
    state = ClipperState(
      currentSource: project.source,
      localVideoFile: project.localFile,
      segments: project.segments,
      selectedSegment: project.segments.isNotEmpty
          ? project.segments.first
          : null,
      // Restore the persisted transcript so face tracking can still voice-gate
      // the speaker without re-running Whisper.
      transcribedWords: project.transcribedWords
          .map(
            (w) => WhisperWord(
              word: w.word,
              start: Duration(milliseconds: (w.startSec * 1000).round()),
              end: Duration(milliseconds: (w.endSec * 1000).round()),
            ),
          )
          .toList(),
      lastExportedPath: null,
      subtitleStyle: state.subtitleStyle,
      transcribeLang: state.transcribeLang,
      whisperModel: state.whisperModel,
      faceTrackingWarning: null,
      faceTrackedSegmentId: null,
      faceTrackXPercent: project.segments.isNotEmpty
          ? project.segments.first.cropXPercent
          : null,
      projects: state.projects,
      renderedClipsHistory: state.renderedClipsHistory,
    );
  }

  void selectSegment(VideoSegment segment) {
    state = state.copyWith(
      selectedSegment: segment,
      faceTrackingWarning: null,
      faceTrackXPercent: segment.cropXPercent,
      faceTrackedSegmentId:
          segment.faceKeyframes.isNotEmpty ? segment.id : null,
    );
  }

  /// Runs face tracking on [segment] (extract sample frames + ML Kit lip-motion
  /// detection) and stores the talking speaker's X-center for the preview.
  ///
  /// Idempotent: skips when the segment was already analysed successfully and
  /// coalesces concurrent calls for the same segment. Returns the updated
  /// segment (or the original when analysis failed) so callers like the render
  /// path can use the fresh keyframes.
  Future<VideoSegment?> runFaceTracking(VideoSegment segment) async {
    final file = state.localVideoFile;
    if (file == null) return null;
    if (state.faceTrackedSegmentId == segment.id) {
      return state.segments.firstWhere(
        (s) => s.id == segment.id,
        orElse: () => segment,
      );
    }
    if (state.faceTrackingRunning) return null;

    state = state.copyWith(
      faceTrackingRunning: true,
      faceTrackingProgress: 0.0,
      faceTrackingWarning: null,
    );
    try {
      final result = await _faceTracker.analyzeSegment(
        inputPath: file.path,
        segment: segment,
        onProgress: (processed, total) {
          final progress = total > 0 ? processed / total : 0.0;
          state = state.copyWith(faceTrackingProgress: progress);
        },
        // Voice-gate: Whisper's word timestamps tell us WHEN someone is
        // actually speaking (an open mouth is not proof of talking), so the
        // crop only locks to a talker while speech is present and releases the
        // hold once the speaker falls silent.
        voicedWindows: state.transcribedWords
            .map((w) => (
                  start: w.start.inMilliseconds / 1000.0,
                  end: w.end.inMilliseconds / 1000.0,
                ))
            .toList(),
      );
      final x = result.speakerX;
      final keyframes = result.keyframes;
      debugPrint(
        '[face-detect] runFaceTracking("${segment.title}") → '
        '${x == null ? "null (tidak terdeteksi)" : x.toStringAsFixed(3)}, '
        '${keyframes.length} keyframes',
      );

      final updatedSegments = result.isSuccessful
          ? _upsertFaceTrackedSegment(state.segments, segment, x, keyframes)
          : state.segments;

      final updatedSelected =
          result.isSuccessful && state.selectedSegment?.id == segment.id
          ? state.selectedSegment!.copyWith(
              cropXPercent: x ?? state.selectedSegment!.cropXPercent,
              faceKeyframes: keyframes.isNotEmpty
                  ? keyframes
                  : state.selectedSegment!.faceKeyframes,
            )
          : state.selectedSegment;

      state = state.copyWith(
        faceTrackXPercent: x,
        faceTrackedSegmentId: segment.id,
        faceTrackingRunning: false,
        faceTrackingProgress: 1.0,
        segments: updatedSegments,
        selectedSegment: updatedSelected,
        projects: _syncCurrentProjectSegments(updatedSegments),
        faceTrackingWarning: result.isSuccessful
            ? null
            : (result.failureReason ?? 'Wajah tidak terdeteksi'),
      );
      return updatedSelected;
    } catch (e) {
      debugPrint('[face-detect] error runFaceTracking: $e');
      state = state.copyWith(
        faceTrackedSegmentId: segment.id,
        faceTrackingRunning: false,
        faceTrackingWarning: 'Error: $e',
      );
      return null;
    }
  }

  /// Forces face tracking to re-run even if the segment was already analysed.
  Future<VideoSegment?> rerunFaceTracking(VideoSegment segment) async {
    state = state.copyWith(faceTrackedSegmentId: null);
    return runFaceTracking(segment);
  }

  void deleteSegment(String segmentId) {
    final updatedList = state.segments.where((s) => s.id != segmentId).toList();
    state = state.copyWith(
      segments: updatedList,
      selectedSegment: state.selectedSegment?.id == segmentId
          ? (updatedList.isNotEmpty ? updatedList.first : null)
          : state.selectedSegment,
      projects: _syncCurrentProjectSegments(updatedList),
    );
  }

  void updateSegment(VideoSegment updatedSegment) {
    final updatedList = state.segments.map((seg) {
      return seg.id == updatedSegment.id ? updatedSegment : seg;
    }).toList();

    state = state.copyWith(
      segments: updatedList,
      selectedSegment: state.selectedSegment?.id == updatedSegment.id
          ? updatedSegment
          : state.selectedSegment,
      projects: _syncCurrentProjectSegments(updatedList),
    );
  }

  /// Inserts (or updates) the analysed segment inside [segments] so keyframes
  /// survive state changes (e.g. the default segment that is created on the fly
  /// in the workspace) and are persisted with the project.
  List<VideoSegment> _upsertFaceTrackedSegment(
    List<VideoSegment> segments,
    VideoSegment segment,
    double? x,
    List<FaceKeyframe> keyframes,
  ) {
    for (final s in segments) {
      if (s.id == segment.id) {
        return segments.map((s) {
          if (s.id == segment.id) {
            return s.copyWith(
              cropXPercent: x ?? s.cropXPercent,
              faceKeyframes: keyframes.isNotEmpty ? keyframes : s.faceKeyframes,
            );
          }
          return s;
        }).toList();
      }
    }
    return [
      ...segments,
      segment.copyWith(
        cropXPercent: x ?? segment.cropXPercent,
        faceKeyframes: keyframes.isNotEmpty ? keyframes : segment.faceKeyframes,
      ),
    ];
  }

  /// Keeps the currently active project's stored segments in sync with edits.
  List<VideoProject> _syncCurrentProjectSegments(List<VideoSegment> segments) {
    final currentId = state.currentSource?.id;
    if (currentId == null) return state.projects;
    return state.projects.map((proj) {
      if (proj.id == currentId) return proj.copyWith(segments: segments);
      return proj;
    }).toList();
  }

  void updateSubtitleStyle(SubtitleStyle style) {
    state = state.copyWith(subtitleStyle: style);
  }

  /// Requests cancellation of an ongoing batch render or multi-stage job.
  void cancelActiveJob() {
    _cancelRequested = true;
    state = state.copyWith(statusMessage: 'Membatalkan proses...');
  }

  /// Adds a new manual segment (30s default, clamped to video duration).
  void addManualSegment() {
    final source = state.currentSource;
    if (source == null) return;

    final totalSec = source.duration.inSeconds;
    if (totalSec <= 0) return;

    final lastEndSec = state.segments.isNotEmpty
        ? state.segments.last.endTime.inSeconds
        : 0;
    final startSec = lastEndSec + 10 <= totalSec ? lastEndSec : 0;
    final endSec = (startSec + 30).clamp(1, totalSec);
    final segId = 'seg_manual_${DateTime.now().millisecondsSinceEpoch}';

    final wordsInRange = state.transcribedWords
        .where((w) {
          final s = w.start.inSeconds;
          return s >= startSec && s <= endSec;
        })
        .map((w) => w.word)
        .join(' ')
        .trim();

    final newSeg = VideoSegment(
      id: segId,
      title: 'Klip Manual #${state.segments.length + 1}',
      startTime: Duration(seconds: startSec),
      endTime: Duration(seconds: endSec),
      viralScore: 90.0,
      summary: 'Klip manual yang dibuat dari Workspace Editor.',
      transcript: wordsInRange.isNotEmpty
          ? wordsInRange
          : 'Teks subtitle manual.',
    );

    final updatedList = [...state.segments, newSeg];
    state = state.copyWith(
      segments: updatedList,
      selectedSegment: newSeg,
      projects: _syncCurrentProjectSegments(updatedList),
    );
  }

  /// Updates the transcript text for a segment (used by the subtitle editor).
  void updateSegmentTranscript(String segmentId, String newTranscript) {
    final target = state.segments.where((s) => s.id == segmentId).firstOrNull;
    if (target == null) return;
    updateSegment(target.copyWith(transcript: newTranscript.trim()));
  }

  /// Deletes a rendered clip from disk, history, and any referencing project.
  Future<void> deleteRenderedClip(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}

    final updatedHistory = state.renderedClipsHistory
        .where((p) => p != path)
        .toList();
    final updatedLastBatch = state.lastExportedPaths
        .where((p) => p != path)
        .toList();
    final updatedProjects = state.projects.map((proj) {
      if (!proj.exportedClipPaths.contains(path)) return proj;
      final remaining = proj.exportedClipPaths.where((p) => p != path).toList();
      return proj.copyWith(
        exportedClipPaths: remaining,
        renderedClipsCount: remaining.length,
        status: remaining.isEmpty
            ? ClippingStatus.unclipped
            : ClippingStatus.clipped,
      );
    }).toList();

    state = state.copyWith(
      renderedClipsHistory: updatedHistory,
      lastExportedPaths: updatedLastBatch,
      lastExportedPath: state.lastExportedPath == path
          ? (updatedLastBatch.isNotEmpty ? updatedLastBatch.first : null)
          : state.lastExportedPath,
      projects: updatedProjects,
    );
  }

  /// Renders selected segment to Short format
  Future<bool> renderSelectedSegment() async {
    VideoSegment? segment = state.selectedSegment;

    if (segment == null && state.segments.isNotEmpty) {
      segment = state.segments.first;
    }

    if (segment == null && state.currentSource != null) {
      segment = VideoSegment(
        id: 'seg_default',
        title: 'Segmen Utama Video',
        startTime: Duration.zero,
        endTime: state.currentSource!.duration,
        viralScore: 95.0,
        summary: 'Klip pembuka utama video dengan analisis percakapan AI.',
        transcript: 'Poin utama percakapan dari awal hingga akhir video.',
        cropXPercent: 0.5,
      );
    }

    final videoFile = state.localVideoFile;

    if (segment == null || videoFile == null) return false;

    _cancelRequested = false;
    state = state.copyWith(
      selectedSegment: segment,
      isRendering: true,
      renderProgress: 0.1,
      lastExportedPath: null,
      lastExportedPaths: const [],
      statusMessage: 'Mulai merender video Shorts...',
    );

    final outputPath = await _renderSegmentToFile(
      segment,
      videoFile,
      onProgress: (p) => state = state.copyWith(renderProgress: p),
    );

    if (outputPath == null) {
      state = state.copyWith(
        isRendering: false,
        statusMessage: state.statusMessage.startsWith('Error')
            ? state.statusMessage
            : 'Gagal merender video.',
      );
      return false;
    }

    _recordRenderedClips([outputPath]);
    state = state.copyWith(
      isRendering: false,
      renderProgress: 1.0,
      lastExportedPath: outputPath,
      lastExportedPaths: [outputPath],
      statusMessage: 'Video berhasil diekspor!',
    );
    return true;
  }

  /// Renders every detected segment into its own Short clip.
  Future<List<String>> renderAllSegments() async {
    final videoFile = state.localVideoFile;
    final segments = state.segments;
    if (videoFile == null || segments.isEmpty) return const [];

    _cancelRequested = false;
    state = state.copyWith(
      isRendering: true,
      renderProgress: 0.0,
      lastExportedPath: null,
      lastExportedPaths: const [],
      statusMessage: 'Mulai merender ${segments.length} segmen...',
    );

    final renderedPaths = <String>[];
    for (var i = 0; i < segments.length; i++) {
      if (_cancelRequested) break;
      state = state.copyWith(
        statusMessage: 'Merender segmen ${i + 1}/${segments.length}...',
        selectedSegment: segments[i],
      );
      final path = await _renderSegmentToFile(
        segments[i],
        videoFile,
        onProgress: (p) {
          state = state.copyWith(renderProgress: (i + p) / segments.length);
        },
      );
      if (path != null) renderedPaths.add(path);
    }

    if (renderedPaths.isNotEmpty) {
      _recordRenderedClips(renderedPaths);
    }
    state = state.copyWith(
      isRendering: false,
      renderProgress: 1.0,
      lastExportedPath: renderedPaths.isNotEmpty ? renderedPaths.first : null,
      lastExportedPaths: renderedPaths,
      statusMessage: _cancelRequested
          ? 'Render dibatalkan (${renderedPaths.length} klip selesai).'
          : renderedPaths.isNotEmpty
          ? 'Berhasil render ${renderedPaths.length} dari ${segments.length} segmen!'
          : 'Gagal merender semua segmen.',
    );
    return renderedPaths;
  }

  /// Renders a single segment into a permanent MP4 under app documents
  /// (`exported_clips/`) and returns its path, or `null` on failure.
  Future<String?> _renderSegmentToFile(
    VideoSegment segment,
    File videoFile, {
    Function(double progress)? onProgress,
  }) async {
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final exportDir = Directory('${docsDir.path}/exported_clips');
      if (!await exportDir.exists()) {
        await exportDir.create(recursive: true);
      }
      final outputPath =
          '${exportDir.path}/short_${segment.id}_${DateTime.now().millisecondsSinceEpoch}.mp4';

      var renderSegment = segment;
      if (segment.faceKeyframes.isEmpty) {
        final tracked = await runFaceTracking(segment);
        if (tracked != null) renderSegment = tracked;
      }

      final success = await _ffmpegService.executeRender(
        inputPath: videoFile.path,
        outputPath: outputPath,
        segment: renderSegment,
        subtitleStyle: state.subtitleStyle,
        transcribedWords: state.transcribedWords,
        onProgress: onProgress,
      );

      final outputFile = File(outputPath);
      if (success &&
          await outputFile.exists() &&
          (await outputFile.length()) > 1024) {
        return outputPath;
      }
      return null;
    } catch (e) {
      state = state.copyWith(statusMessage: 'Error saat merender: $e');
      return null;
    }
  }

  /// Updates the active project (status/count/paths) and prepends the
  /// rendered clip paths to the history.
  void _recordRenderedClips(List<String> outputPaths) {
    final currentId = state.currentSource?.id;
    final updatedProjects = state.projects.map((proj) {
      if (proj.id == currentId) {
        return proj.copyWith(
          status: ClippingStatus.clipped,
          renderedClipsCount: proj.renderedClipsCount + outputPaths.length,
          exportedClipPaths: [...proj.exportedClipPaths, ...outputPaths],
        );
      }
      return proj;
    }).toList();

    state = state.copyWith(
      projects: updatedProjects,
      renderedClipsHistory: [...outputPaths, ...state.renderedClipsHistory],
    );
  }

  @override
  void dispose() {
    _faceTrackingService?.dispose();
    super.dispose();
  }
}

final clipperProvider = StateNotifierProvider<ClipperNotifier, ClipperState>((
  ref,
) {
  return ClipperNotifier(ref);
});
