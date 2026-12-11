import 'package:flutter_test/flutter_test.dart';
import 'package:clipper_mobile/core/models/video_segment.dart';
import 'package:clipper_mobile/core/services/local_llm_service.dart';

void main() {
  group('LocalLlmService chunking & deduplication', () {
    final service = LocalLlmService();

    test('chunkTranscriptLines splits long transcripts within char budget', () {
      final lines = List.generate(
        60,
        (i) => '[00:${(i % 60).toString().padLeft(2, '0')} - 00:59] '
            'Ini adalah kalimat percakapan yang cukup panjang nomor $i.',
      ).join('\n');

      final chunks = service.chunkTranscriptLines(
        lines,
        maxCharsPerChunk: 500,
      );

      expect(chunks.length, greaterThan(1));
      for (final chunk in chunks) {
        expect(chunk.length, lessThanOrEqualTo(500));
      }
    });

    test('deduplicateSegments keeps higher-scored overlapping segment', () {
      final segA = VideoSegment(
        id: 'seg_1',
        title: 'Low Score',
        startTime: const Duration(seconds: 10),
        endTime: const Duration(seconds: 40),
        viralScore: 82.0,
        summary: 'A',
        transcript: 'A',
      );
      final segB = VideoSegment(
        id: 'seg_2',
        title: 'High Score',
        startTime: const Duration(seconds: 15),
        endTime: const Duration(seconds: 45),
        viralScore: 95.0,
        summary: 'B',
        transcript: 'B',
      );
      final segC = VideoSegment(
        id: 'seg_3',
        title: 'Distinct',
        startTime: const Duration(seconds: 60),
        endTime: const Duration(seconds: 90),
        viralScore: 88.0,
        summary: 'C',
        transcript: 'C',
      );

      final merged = service.deduplicateSegments([segA, segB, segC]);

      expect(merged.length, equals(2));
      expect(merged[0].title, equals('High Score'));
      expect(merged[0].id, equals('seg_1'));
      expect(merged[1].title, equals('Distinct'));
      expect(merged[1].id, equals('seg_2'));
    });
  });
}
