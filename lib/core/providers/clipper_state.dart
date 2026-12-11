import 'dart:io';

import '../models/subtitle_style.dart';
import '../models/video_project.dart';
import '../models/video_segment.dart';
import '../models/video_source.dart';
import '../services/whisper_service.dart';

/// Pipeline steps surfaced to the UI as a checklist while analyzing a video.
enum AnalysisStage { idle, transcribing, gradingLlm, done }

class ClipperState {
  static const Object _unset = Object();

  final VideoSource? currentSource;
  final File? localVideoFile;
  final bool isLoading;
  final String statusMessage;
  final double downloadProgress;
  final AnalysisStage analysisStage;
  final double analysisProgress;
  final List<WhisperWord> transcribedWords;
  final List<VideoSegment> segments;
  final VideoSegment? selectedSegment;
  final SubtitleStyle subtitleStyle;
  final bool isRendering;
  final double renderProgress;
  final String? lastExportedPath;
  final List<String> lastExportedPaths;
  final List<VideoProject> projects;
  final List<String> renderedClipsHistory;
  final String transcribeLang;
  final String whisperModel;
  final double? faceTrackXPercent;
  final String? faceTrackedSegmentId;
  final bool faceTrackingRunning;
  final double faceTrackingProgress;
  final String? faceTrackingWarning;

  ClipperState({
    this.currentSource,
    this.localVideoFile,
    this.isLoading = false,
    this.statusMessage = '',
    this.downloadProgress = 0.0,
    this.analysisStage = AnalysisStage.idle,
    this.analysisProgress = 0.0,
    this.transcribedWords = const [],
    this.segments = const [],
    this.selectedSegment,
    this.subtitleStyle = const SubtitleStyle(),
    this.isRendering = false,
    this.renderProgress = 0.0,
    this.lastExportedPath,
    this.lastExportedPaths = const [],
    this.projects = const [],
    this.renderedClipsHistory = const [],
    this.transcribeLang = 'auto',
    this.whisperModel = 'tiny',
    this.faceTrackXPercent,
    this.faceTrackedSegmentId,
    this.faceTrackingRunning = false,
    this.faceTrackingProgress = 0.0,
    this.faceTrackingWarning,
  });

  ClipperState copyWith({
    VideoSource? currentSource,
    File? localVideoFile,
    bool? isLoading,
    String? statusMessage,
    double? downloadProgress,
    AnalysisStage? analysisStage,
    double? analysisProgress,
    List<WhisperWord>? transcribedWords,
    List<VideoSegment>? segments,
    VideoSegment? selectedSegment,
    SubtitleStyle? subtitleStyle,
    bool? isRendering,
    double? renderProgress,
    Object? lastExportedPath = _unset,
    List<String>? lastExportedPaths,
    List<VideoProject>? projects,
    List<String>? renderedClipsHistory,
    String? transcribeLang,
    String? whisperModel,
    Object? faceTrackXPercent = _unset,
    Object? faceTrackedSegmentId = _unset,
    bool? faceTrackingRunning,
    double? faceTrackingProgress,
    Object? faceTrackingWarning = _unset,
  }) {
    return ClipperState(
      currentSource: currentSource ?? this.currentSource,
      localVideoFile: localVideoFile ?? this.localVideoFile,
      isLoading: isLoading ?? this.isLoading,
      statusMessage: statusMessage ?? this.statusMessage,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      analysisStage: analysisStage ?? this.analysisStage,
      analysisProgress: analysisProgress ?? this.analysisProgress,
      transcribedWords: transcribedWords ?? this.transcribedWords,
      segments: segments ?? this.segments,
      selectedSegment: selectedSegment ?? this.selectedSegment,
      subtitleStyle: subtitleStyle ?? this.subtitleStyle,
      isRendering: isRendering ?? this.isRendering,
      renderProgress: renderProgress ?? this.renderProgress,
      lastExportedPath: identical(lastExportedPath, _unset)
          ? this.lastExportedPath
          : lastExportedPath as String?,
      lastExportedPaths: lastExportedPaths ?? this.lastExportedPaths,
      projects: projects ?? this.projects,
      renderedClipsHistory: renderedClipsHistory ?? this.renderedClipsHistory,
      transcribeLang: transcribeLang ?? this.transcribeLang,
      whisperModel: whisperModel ?? this.whisperModel,
      faceTrackXPercent: identical(faceTrackXPercent, _unset)
          ? this.faceTrackXPercent
          : faceTrackXPercent as double?,
      faceTrackedSegmentId: identical(faceTrackedSegmentId, _unset)
          ? this.faceTrackedSegmentId
          : faceTrackedSegmentId as String?,
      faceTrackingRunning: faceTrackingRunning ?? this.faceTrackingRunning,
      faceTrackingProgress: faceTrackingProgress ?? this.faceTrackingProgress,
      faceTrackingWarning: identical(faceTrackingWarning, _unset)
          ? this.faceTrackingWarning
          : faceTrackingWarning as String?,
    );
  }
}
