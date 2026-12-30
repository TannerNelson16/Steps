import 'package:flutter/services.dart';

import 'sample_chunker.dart';

export 'sample_chunker.dart';

class HealthKitException implements Exception {
  const HealthKitException({required this.code, required this.message});

  final String code;
  final String message;

  @override
  String toString() => 'HealthKitException($code): $message';
}

abstract class HealthKitGateway {
  Future<bool> isHealthDataAvailable();

  Future<bool> requestAuthorization();

  Future<DailyHealthTotals> getTodayTotals();

  Future<List<String>> addSamples({
    required HealthMetricType metric,
    required List<HealthSampleChunk> chunks,
    required bool wasUserEntered,
    required bool attachDevice,
  });

  Future<List<HealthEntry>> getRecentAppEntries({int limit = 15});

  Future<bool> deleteEntries({
    required HealthMetricType metric,
    required List<String> sampleIds,
  });
}

class MethodChannelHealthKitGateway implements HealthKitGateway {
  MethodChannelHealthKitGateway({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'net.intellidwell.step_logger/healthkit';

  final MethodChannel _channel;

  Future<T> _invoke<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on PlatformException catch (error) {
      throw HealthKitException(
        code: error.code,
        message: error.message ?? 'An Apple Health error occurred.',
      );
    } on MissingPluginException {
      throw const HealthKitException(
        code: 'MISSING_PLUGIN',
        message:
            'Apple Health integration is only available on iOS devices running the Step Logger app.',
      );
    }
  }

  @override
  Future<bool> isHealthDataAvailable() {
    return _invoke(() async {
      final result = await _channel.invokeMethod<bool>('isHealthDataAvailable');
      return result ?? false;
    });
  }

  @override
  Future<bool> requestAuthorization() {
    return _invoke(() async {
      final result = await _channel.invokeMethod<bool>('requestAuthorization');
      return result ?? false;
    });
  }

  @override
  Future<DailyHealthTotals> getTodayTotals() {
    return _invoke(() async {
      final response =
          await _channel.invokeMapMethod<Object?, Object?>('getTodayTotals');
      if (response == null) {
        return const DailyHealthTotals();
      }
      return DailyHealthTotals(
        steps: ((response['steps'] as num?)?.toDouble() ?? 0.0).round(),
        activeEnergyKcal:
            (response['activeEnergy'] as num?)?.toDouble() ?? 0.0,
        distanceMeters: (response['distance'] as num?)?.toDouble() ?? 0.0,
      );
    });
  }

  @override
  Future<List<String>> addSamples({
    required HealthMetricType metric,
    required List<HealthSampleChunk> chunks,
    required bool wasUserEntered,
    required bool attachDevice,
  }) {
    return _invoke(() async {
      final response =
          await _channel.invokeMapMethod<Object?, Object?>('addSamples', {
        'metric': metric.wireKey,
        'wasUserEntered': wasUserEntered,
        'attachDevice': attachDevice,
        'chunks': chunks.map((chunk) => chunk.toMap()).toList(growable: false),
      });
      final saved = response?['saved'] == true;
      if (!saved) {
        throw const HealthKitException(
          code: 'SAVE_FAILED',
          message: 'Apple Health did not confirm saving the samples.',
        );
      }
      final rawIds = response?['sampleIds'];
      if (rawIds is List) {
        return rawIds.map((id) => id.toString()).toList(growable: false);
      }
      return const [];
    });
  }

  @override
  Future<List<HealthEntry>> getRecentAppEntries({int limit = 15}) {
    return _invoke(() async {
      final response = await _channel.invokeListMethod<Object?>(
        'getRecentAppEntries',
        {'limit': limit},
      );
      if (response == null) return const [];
      final rawSamples = response
          .whereType<Map<Object?, Object?>>()
          .map(RawHealthSample.fromMap)
          .toList(growable: false);
      return groupRawSamples(rawSamples, limit: limit);
    });
  }

  @override
  Future<bool> deleteEntries({
    required HealthMetricType metric,
    required List<String> sampleIds,
  }) {
    return _invoke(() async {
      final result = await _channel.invokeMethod<bool>(
        'deleteEntries',
        {
          'metric': metric.wireKey,
          'sampleIds': sampleIds,
        },
      );
      return result ?? false;
    });
  }
}
