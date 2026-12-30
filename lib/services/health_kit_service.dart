import 'package:flutter/services.dart';

class StepEntry {
  const StepEntry({
    required this.id,
    required this.steps,
    required this.startTime,
    required this.endTime,
  });

  final String id;
  final int steps;
  final DateTime startTime;
  final DateTime endTime;

  factory StepEntry.fromMap(Map<Object?, Object?> map) {
    final startMillis = (map['startMillis'] as num?)?.toInt() ?? 0;
    final endMillis = (map['endMillis'] as num?)?.toInt() ?? 0;
    return StepEntry(
      id: map['id']?.toString() ?? '',
      steps: (map['steps'] as num?)?.toInt() ?? 0,
      startTime: DateTime.fromMillisecondsSinceEpoch(startMillis),
      endTime: DateTime.fromMillisecondsSinceEpoch(endMillis),
    );
  }
}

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

  Future<int> getTodaySteps();

  Future<String> addSteps({
    required int steps,
    required DateTime startTime,
    required DateTime endTime,
  });

  Future<List<StepEntry>> getRecentAppEntries({int limit = 10});

  Future<bool> deleteEntry(String sampleId);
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
  Future<int> getTodaySteps() {
    return _invoke(() async {
      final result = await _channel.invokeMethod<int>('getTodaySteps');
      return result ?? 0;
    });
  }

  @override
  Future<String> addSteps({
    required int steps,
    required DateTime startTime,
    required DateTime endTime,
  }) {
    return _invoke(() async {
      final response =
          await _channel.invokeMapMethod<Object?, Object?>('addSteps', {
        'steps': steps,
        'startMillis': startTime.millisecondsSinceEpoch,
        'endMillis': endTime.millisecondsSinceEpoch,
      });
      final saved = response?['saved'] == true;
      if (!saved) {
        throw const HealthKitException(
          code: 'SAVE_FAILED',
          message: 'Apple Health did not confirm saving the step entry.',
        );
      }
      return response?['sampleId']?.toString() ?? '';
    });
  }

  @override
  Future<List<StepEntry>> getRecentAppEntries({int limit = 10}) {
    return _invoke(() async {
      final response = await _channel.invokeListMethod<Object?>(
        'getRecentAppEntries',
        {'limit': limit},
      );
      if (response == null) return const [];
      return response
          .whereType<Map<Object?, Object?>>()
          .map(StepEntry.fromMap)
          .toList(growable: false);
    });
  }

  @override
  Future<bool> deleteEntry(String sampleId) {
    return _invoke(() async {
      final result = await _channel.invokeMethod<bool>(
        'deleteEntry',
        {'sampleId': sampleId},
      );
      return result ?? false;
    });
  }
}
