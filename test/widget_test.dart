import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:step_logger/main.dart';
import 'package:step_logger/services/health_kit_service.dart';

class FakeHealthKitGateway implements HealthKitGateway {
  FakeHealthKitGateway({
    this.available = true,
    this.authorized = true,
    int initialTodaySteps = 0,
    double initialTodayEnergyKcal = 0.0,
    double initialTodayDistanceMeters = 0.0,
    List<RawHealthSample>? initialSamples,
  })  : _todaySteps = initialTodaySteps,
        _todayEnergyKcal = initialTodayEnergyKcal,
        _todayDistanceMeters = initialTodayDistanceMeters,
        _samples = List<RawHealthSample>.of(initialSamples ?? const []);

  bool available;
  bool authorized;
  int _todaySteps;
  double _todayEnergyKcal;
  double _todayDistanceMeters;
  final List<RawHealthSample> _samples;

  int addSamplesCallCount = 0;
  HealthMetricType? lastMetric;
  List<HealthSampleChunk> lastChunks = const [];
  bool? lastWasUserEntered;
  bool? lastAttachDevice;

  int deleteEntriesCallCount = 0;
  HealthMetricType? lastDeletedMetric;
  List<String> lastDeletedIds = const [];
  int _nextId = 1;

  @override
  Future<bool> isHealthDataAvailable() async => available;

  @override
  Future<bool> requestAuthorization() async => authorized;

  @override
  Future<DailyHealthTotals> getTodayTotals() async => DailyHealthTotals(
        steps: _todaySteps,
        activeEnergyKcal: _todayEnergyKcal,
        distanceMeters: _todayDistanceMeters,
      );

  @override
  Future<List<String>> addSamples({
    required HealthMetricType metric,
    required List<HealthSampleChunk> chunks,
    required bool wasUserEntered,
    required bool attachDevice,
  }) async {
    if (!authorized) {
      throw const HealthKitException(
        code: 'NOT_AUTHORIZED',
        message: 'Write access is disabled.',
      );
    }

    addSamplesCallCount++;
    lastMetric = metric;
    lastChunks = List<HealthSampleChunk>.of(chunks);
    lastWasUserEntered = wasUserEntered;
    lastAttachDevice = attachDevice;

    final createdIds = <String>[];
    var totalAdded = 0.0;
    for (final chunk in chunks) {
      final id = 'sample-${_nextId++}';
      createdIds.add(id);
      totalAdded += chunk.value;
      _samples.add(
        RawHealthSample(
          id: id,
          metric: metric,
          value: chunk.value,
          startTime: chunk.startTime,
          endTime: chunk.endTime,
          wasUserEntered: wasUserEntered,
          hasDevice: attachDevice,
        ),
      );
    }

    switch (metric) {
      case HealthMetricType.steps:
        _todaySteps += totalAdded.round();
        break;
      case HealthMetricType.activeEnergy:
        _todayEnergyKcal += totalAdded;
        break;
      case HealthMetricType.distance:
        _todayDistanceMeters += totalAdded;
        break;
    }

    return createdIds;
  }

  @override
  Future<List<HealthEntry>> getRecentAppEntries({int limit = 15}) async {
    return groupRawSamples(_samples, limit: limit);
  }

  @override
  Future<bool> deleteEntries({
    required HealthMetricType metric,
    required List<String> sampleIds,
  }) async {
    deleteEntriesCallCount++;
    lastDeletedMetric = metric;
    lastDeletedIds = List<String>.of(sampleIds);

    final idSet = sampleIds.toSet();
    final matched =
        _samples.where((s) => s.metric == metric && idSet.contains(s.id)).toList();
    if (matched.isEmpty) return false;

    final removedTotal = matched.fold<double>(0.0, (sum, s) => sum + s.value);
    _samples.removeWhere((s) => s.metric == metric && idSet.contains(s.id));

    switch (metric) {
      case HealthMetricType.steps:
        _todaySteps = (_todaySteps - removedTotal.round()).clamp(0, 1000000);
        break;
      case HealthMetricType.activeEnergy:
        _todayEnergyKcal =
            (_todayEnergyKcal - removedTotal).clamp(0.0, 100000.0);
        break;
      case HealthMetricType.distance:
        _todayDistanceMeters =
            (_todayDistanceMeters - removedTotal).clamp(0.0, 1000000.0);
        break;
    }
    return true;
  }
}

void main() {
  testWidgets('displays today totals and switches between metrics',
      (tester) async {
    final gateway = FakeHealthKitGateway(
      initialTodaySteps: 3450,
      initialTodayEnergyKcal: 215,
      initialTodayDistanceMeters: 2.0 * metersPerMile,
    );

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    expect(find.text('3,450'), findsNWidgets(2));
    expect(find.text('6,550 steps remaining'), findsOneWidget);
    expect(find.text('215 kcal'), findsOneWidget);
    expect(find.text('2.00 mi'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedButton<HealthMetricType>),
        matching: find.text('Calories'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Today's Active Energy"), findsOneWidget);
    expect(find.text('285 kcal remaining'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(SegmentedButton<HealthMetricType>),
        matching: find.text('Distance'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Today's Distance"), findsOneWidget);
    expect(find.text('3.00 mi remaining'), findsOneWidget);
  });

  testWidgets('Fill Remaining sets step input to 10,000 minus today steps',
      (tester) async {
    final gateway = FakeHealthKitGateway(initialTodaySteps: 4200);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Fill Remaining'));
    await tester.pump();

    final field = tester.widget<TextFormField>(find.byType(TextFormField));
    expect(field.controller?.text, '5800');
  });

  testWidgets('quick-fill chip sets step input', (tester) async {
    final gateway = FakeHealthKitGateway(initialTodaySteps: 1000);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ActionChip, '2,500'));
    await tester.pump();

    final field = tester.widget<TextFormField>(find.byType(TextFormField));
    expect(field.controller?.text, '2500');
  });

  testWidgets('validating empty and zero input blocks addSamples call',
      (tester) async {
    final gateway = FakeHealthKitGateway(initialTodaySteps: 1000);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    final saveButton =
        find.widgetWithText(FilledButton, 'Save to Apple Health');
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pump();

    expect(find.text('Enter a step count.'), findsOneWidget);
    expect(gateway.addSamplesCallCount, 0);

    await tester.enterText(find.byType(TextFormField), '0');
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pump();

    expect(find.text('Enter a number greater than 0.'), findsOneWidget);
    expect(gateway.addSamplesCallCount, 0);
  });

  testWidgets(
      'default submission sends chunked device samples and displays Device badge',
      (tester) async {
    final gateway = FakeHealthKitGateway(initialTodaySteps: 6000);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '4000');
    final saveButton =
        find.widgetWithText(FilledButton, 'Save to Apple Health');
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(gateway.addSamplesCallCount, 1);
    expect(gateway.lastMetric, HealthMetricType.steps);
    expect(gateway.lastWasUserEntered, isFalse);
    expect(gateway.lastAttachDevice, isTrue);
    expect(gateway.lastChunks.length, greaterThan(1));
    final sum = gateway.lastChunks
        .fold<int>(0, (total, chunk) => total + chunk.value.round());
    expect(sum, 4000);

    final listView = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('4,000 steps'), 200,
        scrollable: listView);
    expect(find.text('4,000 steps'), findsOneWidget);
    expect(
      find.text('Device · ${gateway.lastChunks.length} chunks'),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(find.text('Goal reached!'), -200,
        scrollable: listView);
    expect(find.text('Goal reached!'), findsOneWidget);
    expect(find.text('0 steps over goal'), findsOneWidget);
  });

  testWidgets('toggling manual flag and single sample sends expected flags',
      (tester) async {
    final gateway = FakeHealthKitGateway(initialTodaySteps: 0);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '2500');

    final splitSwitch =
        find.widgetWithText(SwitchListTile, 'Split into realistic intervals');
    await tester.ensureVisible(splitSwitch);
    await tester.pumpAndSettle();
    await tester.tap(splitSwitch);
    await tester.pump();

    final manualSwitch =
        find.widgetWithText(SwitchListTile, 'Flag as user-entered');
    await tester.ensureVisible(manualSwitch);
    await tester.pumpAndSettle();
    await tester.tap(manualSwitch);
    await tester.pump();

    final saveButton =
        find.widgetWithText(FilledButton, 'Save to Apple Health');
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(gateway.addSamplesCallCount, 1);
    expect(gateway.lastChunks, hasLength(1));
    expect(gateway.lastWasUserEntered, isTrue);
    expect(gateway.lastAttachDevice, isFalse);

    final listView = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Manual · 1 sample'), 200,
        scrollable: listView);
    expect(find.text('Manual · 1 sample'), findsOneWidget);
  });

  testWidgets('deleting a multi-chunk entry passes all sampleIds and updates total',
      (tester) async {
    final now = DateTime.now();
    final gateway = FakeHealthKitGateway(
      initialTodaySteps: 5000,
      initialSamples: [
        RawHealthSample(
          id: 'chunk-1',
          metric: HealthMetricType.steps,
          value: 1000,
          startTime: now.subtract(const Duration(minutes: 30)),
          endTime: now.subtract(const Duration(minutes: 15)),
          wasUserEntered: false,
          hasDevice: true,
        ),
        RawHealthSample(
          id: 'chunk-2',
          metric: HealthMetricType.steps,
          value: 1500,
          startTime: now.subtract(const Duration(minutes: 15)),
          endTime: now,
          wasUserEntered: false,
          hasDevice: true,
        ),
      ],
    );

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    final listView = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('2,500 steps'), 200,
        scrollable: listView);
    expect(find.text('2,500 steps'), findsOneWidget);
    expect(find.text('Device · 2 chunks'), findsOneWidget);

    final deleteButton = find.byTooltip('Delete entry');
    await tester.ensureVisible(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(gateway.deleteEntriesCallCount, 1);
    expect(gateway.lastDeletedMetric, HealthMetricType.steps);
    expect(gateway.lastDeletedIds, ['chunk-1', 'chunk-2']);
    expect(find.text('2,500 steps'), findsNothing);

    await tester.scrollUntilVisible(find.text('7,500 steps remaining'), -200,
        scrollable: listView);
    expect(find.text('7,500 steps remaining'), findsOneWidget);
  });

  testWidgets('handles unavailable HealthKit gracefully', (tester) async {
    final gateway = FakeHealthKitGateway(available: false, authorized: false);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    expect(
      find.text('Apple Health is not available on this device.'),
      findsOneWidget,
    );
    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Save to Apple Health'),
    );
    expect(saveButton.onPressed, isNull);
  });
}
