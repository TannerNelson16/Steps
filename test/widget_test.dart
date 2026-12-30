import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:step_logger/main.dart';
import 'package:step_logger/services/health_kit_service.dart';

class FakeHealthKitGateway implements HealthKitGateway {
  FakeHealthKitGateway({
    this.available = true,
    this.authorized = true,
    int initialTodaySteps = 0,
    List<StepEntry>? initialEntries,
  })  : _todaySteps = initialTodaySteps,
        _entries = List<StepEntry>.of(initialEntries ?? const []);

  bool available;
  bool authorized;
  int _todaySteps;
  final List<StepEntry> _entries;
  int addStepsCallCount = 0;
  int deleteEntryCallCount = 0;
  int _nextId = 1;

  @override
  Future<bool> isHealthDataAvailable() async => available;

  @override
  Future<bool> requestAuthorization() async => authorized;

  @override
  Future<int> getTodaySteps() async => _todaySteps;

  @override
  Future<String> addSteps({
    required int steps,
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    if (!authorized) {
      throw const HealthKitException(
        code: 'NOT_AUTHORIZED',
        message: 'Write access to Steps is disabled.',
      );
    }
    addStepsCallCount++;
    final id = 'sample-${_nextId++}';
    _todaySteps += steps;
    _entries.insert(
      0,
      StepEntry(
        id: id,
        steps: steps,
        startTime: startTime,
        endTime: endTime,
      ),
    );
    return id;
  }

  @override
  Future<List<StepEntry>> getRecentAppEntries({int limit = 10}) async {
    return _entries.take(limit).toList(growable: false);
  }

  @override
  Future<bool> deleteEntry(String sampleId) async {
    deleteEntryCallCount++;
    final index = _entries.indexWhere((entry) => entry.id == sampleId);
    if (index == -1) return false;
    final removed = _entries.removeAt(index);
    _todaySteps = (_todaySteps - removed.steps).clamp(0, 1000000);
    return true;
  }
}

void main() {
  testWidgets('displays today steps and remaining steps toward 10,000',
      (tester) async {
    final gateway = FakeHealthKitGateway(initialTodaySteps: 3450);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    expect(find.text('3,450'), findsOneWidget);
    expect(find.text('6,550 steps remaining'), findsOneWidget);
    expect(find.text('Fill Remaining'), findsOneWidget);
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

  testWidgets('validating empty and zero input blocks addSteps call',
      (tester) async {
    final gateway = FakeHealthKitGateway(initialTodaySteps: 1000);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    final saveButton = find.widgetWithText(FilledButton, 'Save to Apple Health');
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pump();

    expect(find.text('Enter a step count.'), findsOneWidget);
    expect(gateway.addStepsCallCount, 0);

    await tester.enterText(find.byType(TextFormField), '0');
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pump();

    expect(find.text('Enter a number greater than 0.'), findsOneWidget);
    expect(gateway.addStepsCallCount, 0);
  });

  testWidgets('submitting valid steps saves entry and updates total',
      (tester) async {
    final gateway = FakeHealthKitGateway(initialTodaySteps: 6000);

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '4000');
    final saveButton = find.widgetWithText(FilledButton, 'Save to Apple Health');
    await tester.ensureVisible(saveButton);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(gateway.addStepsCallCount, 1);
    expect(
      find.text('Saved 4,000 steps to Apple Health.'),
      findsOneWidget,
    );

    final listView = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('4,000 steps'), 200,
        scrollable: listView);
    expect(find.text('4,000 steps'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Goal reached!'), -200,
        scrollable: listView);
    expect(find.text('Goal reached!'), findsOneWidget);
    expect(find.text('0 steps over goal'), findsOneWidget);
  });

  testWidgets('deleting an entry removes it and updates today total',
      (tester) async {
    final now = DateTime.now();
    final gateway = FakeHealthKitGateway(
      initialTodaySteps: 5000,
      initialEntries: [
        StepEntry(
          id: 'entry-1',
          steps: 2500,
          startTime: now.subtract(const Duration(minutes: 30)),
          endTime: now,
        ),
      ],
    );

    await tester.pumpWidget(StepLoggerApp(gateway: gateway));
    await tester.pumpAndSettle();

    final listView = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('2,500 steps'), 200,
        scrollable: listView);
    expect(find.text('2,500 steps'), findsOneWidget);
    final deleteButton = find.byTooltip('Delete entry');
    await tester.ensureVisible(deleteButton);
    await tester.pumpAndSettle();
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(gateway.deleteEntryCallCount, 1);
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
