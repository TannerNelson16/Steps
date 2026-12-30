import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:step_logger/services/sample_chunker.dart';

void main() {
  group('generateSampleChunks', () {
    test('splits steps into exact integer sum with contiguous varied intervals',
        () {
      final start = DateTime(2026, 12, 29, 10, 0);
      final end = DateTime(2026, 12, 29, 10, 30);

      final chunks = generateSampleChunks(
        metric: HealthMetricType.steps,
        totalValue: 4000,
        startTime: start,
        endTime: end,
        splitIntoChunks: true,
        random: Random(42),
      );

      expect(chunks.length, greaterThan(1));
      expect(chunks.first.startTime, start);
      expect(chunks.last.endTime, end);

      var sum = 0;
      for (var i = 0; i < chunks.length; i++) {
        final chunk = chunks[i];
        expect(chunk.value, greaterThanOrEqualTo(1));
        expect(chunk.value, chunk.value.roundToDouble());
        expect(chunk.startTime.isBefore(chunk.endTime), isTrue);
        if (i > 0) {
          expect(chunk.startTime, chunks[i - 1].endTime);
        }
        sum += chunk.value.round();
      }
      expect(sum, 4000);
      expect(chunks.map((c) => c.value).toSet().length, greaterThan(1));
    });

    test('clamps step chunk count when total steps is smaller than interval count',
        () {
      final start = DateTime(2026, 12, 29, 10, 0);
      final end = DateTime(2026, 12, 29, 11, 0);

      final chunks = generateSampleChunks(
        metric: HealthMetricType.steps,
        totalValue: 3,
        startTime: start,
        endTime: end,
        splitIntoChunks: true,
        random: Random(7),
      );

      expect(chunks.length, 3);
      expect(chunks.every((c) => c.value == 1), isTrue);
    });

    test('splits active energy and distance with exact sum within 0.01', () {
      final start = DateTime(2026, 12, 29, 12, 0);
      final end = DateTime(2026, 12, 29, 12, 45);

      for (final metric in [
        HealthMetricType.activeEnergy,
        HealthMetricType.distance,
      ]) {
        final target = metric == HealthMetricType.activeEnergy ? 275.5 : 3218.69;
        final chunks = generateSampleChunks(
          metric: metric,
          totalValue: target,
          startTime: start,
          endTime: end,
          splitIntoChunks: true,
          random: Random(123),
        );

        expect(chunks.length, greaterThan(1));
        expect(chunks.first.startTime, start);
        expect(chunks.last.endTime, end);

        var sum = 0.0;
        for (var i = 0; i < chunks.length; i++) {
          final chunk = chunks[i];
          expect(chunk.value, greaterThan(0));
          expect(chunk.startTime.isBefore(chunk.endTime), isTrue);
          if (i > 0) {
            expect(chunk.startTime, chunks[i - 1].endTime);
          }
          sum += chunk.value;
        }
        expect((sum - target).abs(), lessThanOrEqualTo(0.01));
      }
    });

    test('returns single exact chunk when splitIntoChunks is false', () {
      final start = DateTime(2026, 12, 29, 8, 0);
      final end = DateTime(2026, 12, 29, 9, 0);

      final chunks = generateSampleChunks(
        metric: HealthMetricType.steps,
        totalValue: 5000,
        startTime: start,
        endTime: end,
        splitIntoChunks: false,
      );

      expect(chunks, hasLength(1));
      expect(chunks.first.value, 5000);
      expect(chunks.first.startTime, start);
      expect(chunks.first.endTime, end);
    });
  });

  group('groupRawSamples', () {
    test('merges contiguous matching samples and separates mismatched groups',
        () {
      final base = DateTime(2026, 12, 29, 9, 0);
      final samples = [
        // Two contiguous device step chunks -> should merge to 1,200 steps.
        RawHealthSample(
          id: 's1',
          metric: HealthMetricType.steps,
          value: 500,
          startTime: base,
          endTime: base.add(const Duration(minutes: 3)),
          wasUserEntered: false,
          hasDevice: true,
        ),
        RawHealthSample(
          id: 's2',
          metric: HealthMetricType.steps,
          value: 700,
          startTime: base.add(const Duration(minutes: 3)),
          endTime: base.add(const Duration(minutes: 6)),
          wasUserEntered: false,
          hasDevice: true,
        ),
        // Same timestamp range but flagged manual -> separate entry.
        RawHealthSample(
          id: 's3',
          metric: HealthMetricType.steps,
          value: 300,
          startTime: base.add(const Duration(minutes: 6)),
          endTime: base.add(const Duration(minutes: 10)),
          wasUserEntered: true,
          hasDevice: false,
        ),
        // Gap > 1.5s from s2 -> separate entry.
        RawHealthSample(
          id: 's4',
          metric: HealthMetricType.steps,
          value: 400,
          startTime: base.add(const Duration(minutes: 20)),
          endTime: base.add(const Duration(minutes: 25)),
          wasUserEntered: false,
          hasDevice: true,
        ),
        // Different metric -> separate entry.
        RawHealthSample(
          id: 'c1',
          metric: HealthMetricType.activeEnergy,
          value: 150.5,
          startTime: base,
          endTime: base.add(const Duration(minutes: 15)),
          wasUserEntered: false,
          hasDevice: true,
        ),
      ];

      final grouped = groupRawSamples(samples, limit: 3);

      expect(grouped, hasLength(3));
      // Sorted newest endTime first: s4 (9:25), c1 (9:15), s3 (9:10).
      expect(grouped[0].sampleIds, ['s4']);
      expect(grouped[0].value, 400);
      expect(grouped[1].sampleIds, ['c1']);
      expect(grouped[1].metric, HealthMetricType.activeEnergy);
      expect(grouped[2].sampleIds, ['s3']);
      expect(grouped[2].wasUserEntered, isTrue);

      final allGrouped = groupRawSamples(samples, limit: 10);
      expect(allGrouped, hasLength(4));
      final merged = allGrouped.last;
      expect(merged.sampleIds, ['s1', 's2']);
      expect(merged.value, 1200);
      expect(merged.startTime, base);
      expect(merged.endTime, base.add(const Duration(minutes: 6)));
    });
  });
}
