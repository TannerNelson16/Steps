import 'dart:math';

const double metersPerMile = 1609.344;
const double metersPerKilometer = 1000.0;

enum HealthMetricType {
  steps,
  activeEnergy,
  distance;

  String get wireKey {
    switch (this) {
      case HealthMetricType.steps:
        return 'steps';
      case HealthMetricType.activeEnergy:
        return 'activeEnergy';
      case HealthMetricType.distance:
        return 'distance';
    }
  }

  String get label {
    switch (this) {
      case HealthMetricType.steps:
        return 'Steps';
      case HealthMetricType.activeEnergy:
        return 'Active Energy';
      case HealthMetricType.distance:
        return 'Distance';
    }
  }

  String get shortLabel {
    switch (this) {
      case HealthMetricType.steps:
        return 'Steps';
      case HealthMetricType.activeEnergy:
        return 'Calories';
      case HealthMetricType.distance:
        return 'Distance';
    }
  }

  double get defaultDailyGoalCanonical {
    switch (this) {
      case HealthMetricType.steps:
        return 10000.0;
      case HealthMetricType.activeEnergy:
        return 500.0;
      case HealthMetricType.distance:
        return 5.0 * metersPerMile;
    }
  }

  static HealthMetricType fromWireKey(String key) {
    switch (key) {
      case 'steps':
        return HealthMetricType.steps;
      case 'activeEnergy':
        return HealthMetricType.activeEnergy;
      case 'distance':
        return HealthMetricType.distance;
      default:
        throw ArgumentError.value(key, 'key', 'Unknown health metric wire key.');
    }
  }
}

class HealthSampleChunk {
  const HealthSampleChunk({
    required this.value,
    required this.startTime,
    required this.endTime,
  });

  final double value;
  final DateTime startTime;
  final DateTime endTime;

  Map<String, Object> toMap() {
    return {
      'value': value,
      'startMillis': startTime.millisecondsSinceEpoch,
      'endMillis': endTime.millisecondsSinceEpoch,
    };
  }
}

class RawHealthSample {
  const RawHealthSample({
    required this.id,
    required this.metric,
    required this.value,
    required this.startTime,
    required this.endTime,
    required this.wasUserEntered,
    required this.hasDevice,
  });

  final String id;
  final HealthMetricType metric;
  final double value;
  final DateTime startTime;
  final DateTime endTime;
  final bool wasUserEntered;
  final bool hasDevice;

  factory RawHealthSample.fromMap(Map<Object?, Object?> map) {
    final startMillis = (map['startMillis'] as num?)?.toInt() ?? 0;
    final endMillis = (map['endMillis'] as num?)?.toInt() ?? 0;
    final metricKey = map['metric']?.toString() ?? 'steps';
    return RawHealthSample(
      id: map['id']?.toString() ?? '',
      metric: HealthMetricType.fromWireKey(metricKey),
      value: (map['value'] as num?)?.toDouble() ?? 0.0,
      startTime: DateTime.fromMillisecondsSinceEpoch(startMillis),
      endTime: DateTime.fromMillisecondsSinceEpoch(endMillis),
      wasUserEntered: map['wasUserEntered'] == true,
      hasDevice: map['hasDevice'] == true,
    );
  }
}

class HealthEntry {
  const HealthEntry({
    required this.sampleIds,
    required this.metric,
    required this.value,
    required this.startTime,
    required this.endTime,
    required this.wasUserEntered,
    required this.hasDevice,
  });

  final List<String> sampleIds;
  final HealthMetricType metric;
  final double value;
  final DateTime startTime;
  final DateTime endTime;
  final bool wasUserEntered;
  final bool hasDevice;

  int get chunkCount => sampleIds.length;
}

class DailyHealthTotals {
  const DailyHealthTotals({
    this.steps = 0,
    this.activeEnergyKcal = 0.0,
    this.distanceMeters = 0.0,
  });

  final int steps;
  final double activeEnergyKcal;
  final double distanceMeters;

  double valueFor(HealthMetricType metric) {
    switch (metric) {
      case HealthMetricType.steps:
        return steps.toDouble();
      case HealthMetricType.activeEnergy:
        return activeEnergyKcal;
      case HealthMetricType.distance:
        return distanceMeters;
    }
  }
}

double _round2(double value) => double.parse(value.toStringAsFixed(2));

int estimateChunkCount(
  Duration duration, {
  HealthMetricType? metric,
  double? totalValue,
}) {
  if (duration.inMinutes <= 5) {
    return 1;
  }

  final int targetMinutes;
  if (duration.inMinutes <= 15) {
    targetMinutes = 2;
  } else if (duration.inMinutes <= 45) {
    targetMinutes = 3;
  } else {
    targetMinutes = 4;
  }

  var count = (duration.inSeconds / (targetMinutes * 60)).round().clamp(2, 24);
  final maxByDuration = max(1, duration.inSeconds ~/ 10);
  count = min(count, maxByDuration);

  if (metric == HealthMetricType.steps && totalValue != null) {
    count = min(count, totalValue.round().clamp(1, 24));
  }

  return max(1, count);
}

List<HealthSampleChunk> generateSampleChunks({
  required HealthMetricType metric,
  required double totalValue,
  required DateTime startTime,
  required DateTime endTime,
  required bool splitIntoChunks,
  Random? random,
}) {
  if (totalValue <= 0 || !totalValue.isFinite) {
    throw ArgumentError.value(
      totalValue,
      'totalValue',
      'Total value must be a finite number greater than 0.',
    );
  }
  if (!startTime.isBefore(endTime)) {
    throw ArgumentError('startTime must be before endTime.');
  }

  final roundedTotal = metric == HealthMetricType.steps
      ? totalValue.roundToDouble()
      : _round2(totalValue);

  if (roundedTotal <= 0) {
    throw ArgumentError.value(
      totalValue,
      'totalValue',
      'Total value is too small to create a valid HealthKit sample.',
    );
  }

  final chunkCount = splitIntoChunks
      ? estimateChunkCount(
          endTime.difference(startTime),
          metric: metric,
          totalValue: roundedTotal,
        )
      : 1;

  if (chunkCount <= 1) {
    return [
      HealthSampleChunk(
        value: roundedTotal,
        startTime: startTime,
        endTime: endTime,
      ),
    ];
  }

  final rng = random ?? Random();
  final totalMillis =
      endTime.millisecondsSinceEpoch - startTime.millisecondsSinceEpoch;
  final durationSlices = _buildDurationSlices(totalMillis, chunkCount, rng);
  final activityWeights = <double>[];
  var weightSum = 0.0;

  for (var i = 0; i < chunkCount; i++) {
    final edgeFactor =
        (chunkCount >= 3 && (i == 0 || i == chunkCount - 1)) ? 0.85 : 1.0;
    final weight =
        durationSlices[i].toDouble() * (0.8 + rng.nextDouble() * 0.4) * edgeFactor;
    activityWeights.add(weight);
    weightSum += weight;
  }

  final values = metric == HealthMetricType.steps
      ? _distributeIntegerSteps(
          roundedTotal.round(),
          activityWeights,
          weightSum,
        )
      : _distributeDecimalValues(
          roundedTotal,
          activityWeights,
          weightSum,
        );

  if (values.length == 1) {
    return [
      HealthSampleChunk(
        value: values.first,
        startTime: startTime,
        endTime: endTime,
      ),
    ];
  }

  final chunks = <HealthSampleChunk>[];
  var currentMillis = startTime.millisecondsSinceEpoch;
  for (var i = 0; i < chunkCount; i++) {
    final chunkStart = DateTime.fromMillisecondsSinceEpoch(currentMillis);
    final chunkEnd = i == chunkCount - 1
        ? endTime
        : DateTime.fromMillisecondsSinceEpoch(currentMillis + durationSlices[i]);
    currentMillis = chunkEnd.millisecondsSinceEpoch;
    chunks.add(
      HealthSampleChunk(
        value: values[i],
        startTime: chunkStart,
        endTime: chunkEnd,
      ),
    );
  }
  return chunks;
}

List<int> _buildDurationSlices(int totalMillis, int count, Random rng) {
  const minSliceMillis = 1000;
  final weights = List<double>.generate(
    count,
    (_) => 0.8 + rng.nextDouble() * 0.4,
    growable: false,
  );
  final weightSum = weights.fold<double>(0.0, (sum, w) => sum + w);

  final slices = List<int>.generate(
    count,
    (i) => max(minSliceMillis, (totalMillis * weights[i] / weightSum).floor()),
    growable: false,
  );

  var delta = totalMillis - slices.fold<int>(0, (sum, s) => sum + s);
  var index = 0;
  while (delta != 0) {
    final i = index % count;
    index++;
    if (delta > 0) {
      slices[i] += 1;
      delta -= 1;
    } else if (slices[i] > minSliceMillis) {
      slices[i] -= 1;
      delta += 1;
    }
  }
  return slices;
}

List<double> _distributeIntegerSteps(
  int targetSteps,
  List<double> weights,
  double weightSum,
) {
  final count = weights.length;
  final allocations = List<int>.generate(
    count,
    (i) => max(1, (targetSteps * weights[i] / weightSum).floor()),
    growable: false,
  );

  var delta = targetSteps - allocations.fold<int>(0, (sum, v) => sum + v);
  var index = 0;
  while (delta != 0) {
    final i = index % count;
    index++;
    if (delta > 0) {
      allocations[i] += 1;
      delta -= 1;
    } else if (allocations[i] > 1) {
      allocations[i] -= 1;
      delta += 1;
    }
  }

  return allocations.map((v) => v.toDouble()).toList(growable: false);
}

List<double> _distributeDecimalValues(
  double targetTotal,
  List<double> weights,
  double weightSum,
) {
  final count = weights.length;
  final allocations = <double>[];
  var runningSum = 0.0;

  for (var i = 0; i < count - 1; i++) {
    final share = max(0.01, _round2(targetTotal * weights[i] / weightSum));
    allocations.add(share);
    runningSum = _round2(runningSum + share);
  }

  final remainder = _round2(targetTotal - runningSum);
  if (remainder > 0) {
    allocations.add(remainder);
    return allocations;
  }

  final evenShare = ((targetTotal / count) * 100).floor() / 100.0;
  if (evenShare >= 0.01) {
    final evenAllocations = List<double>.filled(count - 1, evenShare);
    final evenRemainder = _round2(targetTotal - _round2(evenShare * (count - 1)));
    if (evenRemainder > 0) {
      return [...evenAllocations, evenRemainder];
    }
  }

  return [targetTotal];
}

List<HealthEntry> groupRawSamples(
  List<RawHealthSample> rawSamples, {
  int limit = 15,
}) {
  if (rawSamples.isEmpty) {
    return const [];
  }

  final partitions = <String, List<RawHealthSample>>{};
  for (final sample in rawSamples) {
    final key =
        '${sample.metric.wireKey}|${sample.wasUserEntered}|${sample.hasDevice}';
    partitions.putIfAbsent(key, () => []).add(sample);
  }

  final entries = <HealthEntry>[];
  for (final partition in partitions.values) {
    partition.sort((a, b) {
      final startCompare = a.startTime.compareTo(b.startTime);
      if (startCompare != 0) return startCompare;
      return a.endTime.compareTo(b.endTime);
    });

    final currentIds = <String>[partition.first.id];
    var currentValue = partition.first.value;
    final currentStart = partition.first.startTime;
    var activeStart = currentStart;
    var activeEnd = partition.first.endTime;
    final metric = partition.first.metric;
    final wasUserEntered = partition.first.wasUserEntered;
    final hasDevice = partition.first.hasDevice;

    for (var i = 1; i < partition.length; i++) {
      final next = partition[i];
      final gapMillis = next.startTime.difference(activeEnd).inMilliseconds.abs();
      if (gapMillis <= 1500) {
        currentIds.add(next.id);
        currentValue += next.value;
        if (next.endTime.isAfter(activeEnd)) {
          activeEnd = next.endTime;
        }
      } else {
        entries.add(
          HealthEntry(
            sampleIds: List<String>.unmodifiable(currentIds),
            metric: metric,
            value: metric == HealthMetricType.steps
                ? currentValue.roundToDouble()
                : _round2(currentValue),
            startTime: activeStart,
            endTime: activeEnd,
            wasUserEntered: wasUserEntered,
            hasDevice: hasDevice,
          ),
        );
        currentIds
          ..clear()
          ..add(next.id);
        currentValue = next.value;
        activeStart = next.startTime;
        activeEnd = next.endTime;
      }
    }

    entries.add(
      HealthEntry(
        sampleIds: List<String>.unmodifiable(currentIds),
        metric: metric,
        value: metric == HealthMetricType.steps
            ? currentValue.roundToDouble()
            : _round2(currentValue),
        startTime: activeStart,
        endTime: activeEnd,
        wasUserEntered: wasUserEntered,
        hasDevice: hasDevice,
      ),
    );
  }

  entries.sort((a, b) => b.endTime.compareTo(a.endTime));
  return entries.take(limit).toList(growable: false);
}
