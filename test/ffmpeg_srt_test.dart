import 'package:flutter_test/flutter_test.dart';
import 'package:clipper_mobile/core/models/subtitle_style.dart';
import 'package:clipper_mobile/core/models/video_segment.dart';
import 'package:clipper_mobile/core/services/ffmpeg_service.dart';
import 'package:clipper_mobile/core/services/whisper_service.dart';

void main() {
  group('FFmpegService.buildSrtContent', () {
    final service = FFmpegService();
    final segment = VideoSegment(
      id: 'seg_1',
      title: 'Test Clip',
      startTime: const Duration(seconds: 10),
      endTime: const Duration(seconds: 30),
      viralScore: 90.0,
      summary: 'Summary',
      transcript: 'halo dunia ini tes',
    );

    test('uses real WhisperWord timestamps relative to segment start', () {
      final words = [
        // Before segment start: should be ignored
        WhisperWord(
          word: 'sebelum',
          start: const Duration(seconds: 2),
          end: const Duration(seconds: 4),
        ),
        // Inside segment: 12.0s -> 15.5s (relative: 2.0s -> 5.5s)
        WhisperWord(
          word: 'halo',
          start: const Duration(seconds: 12),
          end: const Duration(seconds: 13),
        ),
        WhisperWord(
          word: 'dunia',
          start: const Duration(seconds: 13),
          end: const Duration(milliseconds: 15500),
        ),
        // After segment end: should be ignored
        WhisperWord(
          word: 'sesudah',
          start: const Duration(seconds: 35),
          end: const Duration(seconds: 36),
        ),
      ];

      final srt = service.buildSrtContent(
        segment,
        const SubtitleStyle(isUppercase: false),
        transcribedWords: words,
      );

      expect(srt, contains('00:00:02,000 --> 00:00:05,500'));
      expect(srt, contains('halo dunia'));
      expect(srt, isNot(contains('sebelum')));
      expect(srt, isNot(contains('sesudah')));
    });

    test('falls back to uniform transcript timing when words are empty', () {
      final srt = service.buildSrtContent(
        segment,
        const SubtitleStyle(isUppercase: true),
      );

      expect(srt, contains('00:00:00,000 --> 00:00:20,000'));
      expect(srt, contains('HALO DUNIA INI TES'));
    });
  });
}
