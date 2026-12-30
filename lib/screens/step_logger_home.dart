import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../services/health_kit_service.dart';

class StepLoggerHome extends StatefulWidget {
  const StepLoggerHome({
    super.key,
    required this.gateway,
    this.dailyGoal = 10000,
  });

  final HealthKitGateway gateway;
  final int dailyGoal;

  @override
  State<StepLoggerHome> createState() => _StepLoggerHomeState();
}

class _StepLoggerHomeState extends State<StepLoggerHome> {
  static const List<int> _quickStepOptions = [1000, 2500, 5000, 10000];
  static const List<double> _quickCalorieOptions = [100, 250, 400, 600];
  static const List<double> _quickMileOptions = [0.5, 1.0, 2.0, 3.1];
  static const List<double> _quickKilometerOptions = [1.0, 2.0, 5.0, 10.0];
  static const List<int> _durationMinutesOptions = [15, 30, 60, 90];

  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isAvailable = false;
  bool _isAuthorized = false;
  HealthMetricType _selectedMetric = HealthMetricType.steps;
  bool _useKilometers = false;
  bool _splitIntoChunks = true;
  bool _flagAsUserEntered = false;
  DailyHealthTotals _todayTotals = const DailyHealthTotals();
  List<HealthEntry> _recentEntries = const [];
  String? _statusMessage;

  late DateTime _selectedDate;
  late TimeOfDay _selectedEndTime;
  int _selectedDurationMinutes = 30;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day);
    _selectedEndTime = TimeOfDay.fromDateTime(now);
    _initializeHealthKit();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  double _dailyGoalCanonical(HealthMetricType metric) {
    if (metric == HealthMetricType.steps) {
      return widget.dailyGoal.toDouble();
    }
    return metric.defaultDailyGoalCanonical;
  }

  double _distanceUnitFactor() =>
      _useKilometers ? metersPerKilometer : metersPerMile;

  String _distanceUnitLabel() => _useKilometers ? 'km' : 'mi';

  IconData _metricIcon(HealthMetricType metric) {
    switch (metric) {
      case HealthMetricType.steps:
        return Icons.directions_walk;
      case HealthMetricType.activeEnergy:
        return Icons.local_fire_department;
      case HealthMetricType.distance:
        return Icons.route;
    }
  }

  Future<void> _initializeHealthKit() async {
    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    try {
      final available = await widget.gateway.isHealthDataAvailable();
      if (!mounted) return;
      if (!available) {
        setState(() {
          _isAvailable = false;
          _isAuthorized = false;
          _isLoading = false;
          _statusMessage = 'Apple Health is not available on this device.';
        });
        return;
      }

      _isAvailable = true;
      final authorized = await widget.gateway.requestAuthorization();
      if (!mounted) return;
      _isAuthorized = authorized;
      if (authorized) {
        await _refreshData();
      } else {
        setState(() {
          _isLoading = false;
          _statusMessage =
              'Connect Apple Health to view today\'s totals and save test data.';
        });
      }
    } on HealthKitException catch (error) {
      if (!mounted) return;
      setState(() {
        _isAuthorized = false;
        _isLoading = false;
        _statusMessage = error.message;
      });
    }
  }

  Future<void> _refreshData() async {
    if (!_isAvailable) return;
    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });

    try {
      final results = await Future.wait<Object>([
        widget.gateway.getTodayTotals(),
        widget.gateway.getRecentAppEntries(),
      ]);
      if (!mounted) return;
      setState(() {
        _todayTotals = results[0] as DailyHealthTotals;
        _recentEntries = results[1] as List<HealthEntry>;
        _isAuthorized = true;
        _isLoading = false;
      });
    } on HealthKitException catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _statusMessage = error.message;
      });
    }
  }

  Future<void> _requestAuthorization() async {
    setState(() {
      _isLoading = true;
      _statusMessage = null;
    });
    try {
      final available = await widget.gateway.isHealthDataAvailable();
      if (!mounted) return;
      if (!available) {
        setState(() {
          _isAvailable = false;
          _isAuthorized = false;
          _isLoading = false;
          _statusMessage = 'Apple Health is not available on this device.';
        });
        return;
      }
      _isAvailable = true;
      final authorized = await widget.gateway.requestAuthorization();
      if (!mounted) return;
      if (authorized) {
        await _refreshData();
      } else {
        setState(() {
          _isAuthorized = false;
          _isLoading = false;
          _statusMessage =
              'Permission was not granted. Enable Steps, Active Energy, and Distance in Settings > Health > Data Access & Devices > Step Logger.';
        });
      }
    } on HealthKitException catch (error) {
      if (!mounted) return;
      setState(() {
        _isAuthorized = false;
        _isLoading = false;
        _statusMessage = error.message;
      });
    }
  }

  void _selectMetric(HealthMetricType metric) {
    if (metric == _selectedMetric) return;
    setState(() {
      _selectedMetric = metric;
      _amountController.clear();
    });
    _formKey.currentState?.reset();
  }

  void _setDistanceUnit(bool useKilometers) {
    if (_useKilometers == useKilometers) return;
    final currentText = _amountController.text.trim();
    final parsed = double.tryParse(currentText);
    setState(() {
      if (parsed != null && parsed > 0) {
        final meters = parsed * _distanceUnitFactor();
        _useKilometers = useKilometers;
        final converted = meters / _distanceUnitFactor();
        _setAmountText(_trimTrailingZeros(converted.toStringAsFixed(2)));
      } else {
        _useKilometers = useKilometers;
      }
    });
  }

  void _setAmountText(String text) {
    _amountController.text = text;
    _amountController.selection = TextSelection.fromPosition(
      TextPosition(offset: _amountController.text.length),
    );
  }

  void _fillRemaining(double remainingCanonical) {
    switch (_selectedMetric) {
      case HealthMetricType.steps:
        _setAmountText(remainingCanonical.round().toString());
        break;
      case HealthMetricType.activeEnergy:
        _setAmountText(
          _trimTrailingZeros(remainingCanonical.toStringAsFixed(1)),
        );
        break;
      case HealthMetricType.distance:
        final display = remainingCanonical / _distanceUnitFactor();
        _setAmountText(_trimTrailingZeros(display.toStringAsFixed(2)));
        break;
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(today) ? today : _selectedDate,
      firstDate: today.subtract(const Duration(days: 30)),
      lastDate: today,
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _pickEndTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedEndTime,
    );
    if (picked != null && mounted) {
      setState(() => _selectedEndTime = picked);
    }
  }

  DateTime _buildEndDateTime() {
    return DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedEndTime.hour,
      _selectedEndTime.minute,
    );
  }

  double _toCanonicalValue(double input) {
    switch (_selectedMetric) {
      case HealthMetricType.steps:
        return input.roundToDouble();
      case HealthMetricType.activeEnergy:
        return input;
      case HealthMetricType.distance:
        return input * _distanceUnitFactor();
    }
  }

  Future<void> _saveEntry() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final rawInput = double.parse(_amountController.text.trim());
    final canonicalValue = _toCanonicalValue(rawInput);
    final endTime = _buildEndDateTime();
    final startTime =
        endTime.subtract(Duration(minutes: _selectedDurationMinutes));
    final chunks = generateSampleChunks(
      metric: _selectedMetric,
      totalValue: canonicalValue,
      startTime: startTime,
      endTime: endTime,
      splitIntoChunks: _splitIntoChunks,
    );
    final wasUserEntered = _flagAsUserEntered;
    final attachDevice = !_flagAsUserEntered;

    setState(() => _isSaving = true);
    try {
      await widget.gateway.addSamples(
        metric: _selectedMetric,
        chunks: chunks,
        wasUserEntered: wasUserEntered,
        attachDevice: attachDevice,
      );
      if (!mounted) return;
      _amountController.clear();
      final modeLabel = wasUserEntered ? 'manual mode' : 'device mode';
      final chunkLabel =
          chunks.length == 1 ? '1 sample' : '${chunks.length} chunks';
      _showSnackBar(
        'Saved ${_formatMetricValue(_selectedMetric, canonicalValue, includeUnit: true)} ($chunkLabel, $modeLabel) to Apple Health.',
        isError: false,
      );
      await _refreshData();
    } on HealthKitException catch (error) {
      if (!mounted) return;
      setState(() => _statusMessage = error.message);
      _showSnackBar(error.message, isError: true);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _deleteEntry(HealthEntry entry) async {
    try {
      final deleted = await widget.gateway.deleteEntries(
        metric: entry.metric,
        sampleIds: entry.sampleIds,
      );
      if (!mounted) return;
      if (deleted) {
        _showSnackBar(
          'Deleted ${_formatMetricValue(entry.metric, entry.value, includeUnit: true)}.',
          isError: false,
        );
        await _refreshData();
      } else {
        _showSnackBar('Could not find those samples in Apple Health.',
            isError: true);
      }
    } on HealthKitException catch (error) {
      if (!mounted) return;
      _showSnackBar(error.message, isError: true);
    }
  }

  void _showSnackBar(String message, {required bool isError}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  String _trimTrailingZeros(String formatted) {
    if (!formatted.contains('.')) return formatted;
    var trimmed = formatted.replaceAll(RegExp(r'0+$'), '');
    if (trimmed.endsWith('.')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  String _formatInteger(int value) {
    final text = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      final remaining = text.length - i;
      buffer.write(text[i]);
      if (remaining > 1 && remaining % 3 == 1) {
        buffer.write(',');
      }
    }
    return buffer.toString();
  }

  String _formatMetricValue(
    HealthMetricType metric,
    double canonicalValue, {
    required bool includeUnit,
  }) {
    switch (metric) {
      case HealthMetricType.steps:
        final formatted = _formatInteger(canonicalValue.round());
        return includeUnit ? '$formatted steps' : formatted;
      case HealthMetricType.activeEnergy:
        final rounded = (canonicalValue - canonicalValue.roundToDouble()).abs() < 0.05
            ? _formatInteger(canonicalValue.round())
            : canonicalValue.toStringAsFixed(1);
        return includeUnit ? '$rounded kcal' : rounded;
      case HealthMetricType.distance:
        final display = canonicalValue / _distanceUnitFactor();
        final formatted = display.toStringAsFixed(2);
        return includeUnit ? '$formatted ${_distanceUnitLabel()}' : formatted;
    }
  }

  String _formatGoalValue(HealthMetricType metric, double canonicalGoal) {
    switch (metric) {
      case HealthMetricType.steps:
        return _formatInteger(canonicalGoal.round());
      case HealthMetricType.activeEnergy:
        return '${_formatInteger(canonicalGoal.round())} kcal';
      case HealthMetricType.distance:
        final display = canonicalGoal / _distanceUnitFactor();
        return '${display.toStringAsFixed(1)} ${_distanceUnitLabel()}';
    }
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    if (target == today) return 'Today';
    if (target == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return '${date.month}/${date.day}/${date.year}';
  }

  String _formatTime(DateTime dateTime) {
    return MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(dateTime));
  }

  @override
  Widget build(BuildContext context) {
    final activeTotal = _todayTotals.valueFor(_selectedMetric);
    final activeGoal = _dailyGoalCanonical(_selectedMetric);
    final remaining = (activeGoal - activeTotal).clamp(0.0, activeGoal);
    final progress =
        activeGoal > 0 ? (activeTotal / activeGoal).clamp(0.0, 1.0) : 0.0;
    final goalReached = activeTotal >= activeGoal;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Step Logger'),
        actions: [
          IconButton(
            tooltip: 'Refresh from Apple Health',
            onPressed: _isLoading || !_isAvailable ? null : _refreshData,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildMetricSelector(),
            const SizedBox(height: 12),
            _buildProgressCard(
              context,
              colorScheme: colorScheme,
              activeTotal: activeTotal,
              activeGoal: activeGoal,
              remaining: remaining,
              progress: progress,
              goalReached: goalReached,
            ),
            if (!_isAuthorized || _statusMessage != null) ...[
              const SizedBox(height: 12),
              _buildHealthBanner(context, colorScheme),
            ],
            const SizedBox(height: 16),
            _buildEntryFormCard(context, colorScheme),
            const SizedBox(height: 16),
            _buildRecentEntriesCard(context, colorScheme),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricSelector() {
    return SegmentedButton<HealthMetricType>(
      segments: HealthMetricType.values
          .map(
            (metric) => ButtonSegment<HealthMetricType>(
              value: metric,
              label: Text(metric.shortLabel),
              icon: Icon(_metricIcon(metric), size: 18),
            ),
          )
          .toList(growable: false),
      selected: {_selectedMetric},
      onSelectionChanged: (selection) {
        if (selection.isNotEmpty) {
          _selectMetric(selection.first);
        }
      },
    );
  }

  Widget _buildProgressCard(
    BuildContext context, {
    required ColorScheme colorScheme,
    required double activeTotal,
    required double activeGoal,
    required double remaining,
    required double progress,
    required bool goalReached,
  }) {
    final textTheme = Theme.of(context).textTheme;
    final overAmount = activeTotal - activeGoal;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "Today's ${_selectedMetric.label}",
                  style: textTheme.titleMedium,
                ),
                if (goalReached)
                  Chip(
                    avatar: Icon(
                      Icons.check_circle,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    label: const Text('Goal reached!'),
                    visualDensity: VisualDensity.compact,
                  )
                else
                  Text(
                    'Goal: ${_formatGoalValue(_selectedMetric, activeGoal)}',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _formatMetricValue(
                _selectedMetric,
                activeTotal,
                includeUnit: _selectedMetric != HealthMetricType.steps,
              ),
              style: textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 10,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    goalReached
                        ? '${_formatMetricValue(_selectedMetric, overAmount, includeUnit: true)} over goal'
                        : '${_formatMetricValue(_selectedMetric, remaining, includeUnit: true)} remaining',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (!goalReached)
                  FilledButton.tonalIcon(
                    onPressed:
                        _isSaving ? null : () => _fillRemaining(remaining),
                    icon: const Icon(Icons.auto_fix_high, size: 18),
                    label: const Text('Fill Remaining'),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Row(
              children: HealthMetricType.values.map((metric) {
                final selected = metric == _selectedMetric;
                return Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _selectMetric(metric),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 6,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? colorScheme.primaryContainer.withValues(alpha: 0.6)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          Text(
                            metric.shortLabel,
                            style: textTheme.labelSmall?.copyWith(
                              color: selected
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatMetricValue(
                              metric,
                              _todayTotals.valueFor(metric),
                              includeUnit: metric != HealthMetricType.steps,
                            ),
                            textAlign: TextAlign.center,
                            style: textTheme.labelLarge?.copyWith(
                              fontWeight:
                                  selected ? FontWeight.bold : FontWeight.w500,
                              color: selected
                                  ? colorScheme.onPrimaryContainer
                                  : colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(growable: false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHealthBanner(BuildContext context, ColorScheme colorScheme) {
    final message = _statusMessage ??
        'Connect Apple Health to read today\'s totals and log test entries.';
    return Card(
      color: colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              Icons.health_and_safety_outlined,
              color: colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSecondaryContainer,
                    ),
              ),
            ),
            if (_isAvailable) ...[
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _isLoading ? null : _requestAuthorization,
                child: const Text('Connect'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEntryFormCard(BuildContext context, ColorScheme colorScheme) {
    final textTheme = Theme.of(context).textTheme;
    final endTime = _buildEndDateTime();
    final startTime =
        endTime.subtract(Duration(minutes: _selectedDurationMinutes));
    final parsedInput = double.tryParse(_amountController.text.trim());
    final estimatedChunks = estimateChunkCount(
      Duration(minutes: _selectedDurationMinutes),
      metric: _selectedMetric,
      totalValue:
          parsedInput != null && parsedInput > 0 ? _toCanonicalValue(parsedInput) : null,
    );

    final String fieldLabel;
    final String fieldHint;
    final List<TextInputFormatter> formatters;
    final TextInputType keyboardType;
    final List<Widget> quickFillChips;

    switch (_selectedMetric) {
      case HealthMetricType.steps:
        fieldLabel = 'Step count';
        fieldHint = 'e.g. 5000';
        formatters = [FilteringTextInputFormatter.digitsOnly];
        keyboardType = TextInputType.number;
        quickFillChips = _quickStepOptions
            .map(
              (amount) => ActionChip(
                label: Text(_formatInteger(amount)),
                onPressed: _isSaving
                    ? null
                    : () => _setAmountText(amount.toString()),
              ),
            )
            .toList(growable: false);
        break;
      case HealthMetricType.activeEnergy:
        fieldLabel = 'Active calories (kcal)';
        fieldHint = 'e.g. 250';
        formatters = [
          FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,1}$')),
        ];
        keyboardType = const TextInputType.numberWithOptions(decimal: true);
        quickFillChips = _quickCalorieOptions
            .map(
              (amount) => ActionChip(
                label: Text('${amount.round()} kcal'),
                onPressed: _isSaving
                    ? null
                    : () => _setAmountText(amount.round().toString()),
              ),
            )
            .toList(growable: false);
        break;
      case HealthMetricType.distance:
        final unit = _distanceUnitLabel();
        fieldLabel = 'Distance ($unit)';
        fieldHint = _useKilometers ? 'e.g. 2.5' : 'e.g. 1.5';
        formatters = [
          FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}$')),
        ];
        keyboardType = const TextInputType.numberWithOptions(decimal: true);
        final options =
            _useKilometers ? _quickKilometerOptions : _quickMileOptions;
        quickFillChips = options
            .map(
              (amount) => ActionChip(
                label: Text('${_trimTrailingZeros(amount.toStringAsFixed(1))} $unit'),
                onPressed: _isSaving
                    ? null
                    : () => _setAmountText(
                          _trimTrailingZeros(amount.toStringAsFixed(2)),
                        ),
              ),
            )
            .toList(growable: false);
        break;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Add Activity Data', style: textTheme.titleMedium),
                  if (_selectedMetric == HealthMetricType.distance)
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('mi'),
                          selected: !_useKilometers,
                          visualDensity: VisualDensity.compact,
                          onSelected: _isSaving
                              ? null
                              : (selected) {
                                  if (selected) _setDistanceUnit(false);
                                },
                        ),
                        ChoiceChip(
                          label: const Text('km'),
                          selected: _useKilometers,
                          visualDensity: VisualDensity.compact,
                          onSelected: _isSaving
                              ? null
                              : (selected) {
                                  if (selected) _setDistanceUnit(true);
                                },
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountController,
                keyboardType: keyboardType,
                inputFormatters: formatters,
                decoration: InputDecoration(
                  labelText: fieldLabel,
                  hintText: fieldHint,
                  prefixIcon: Icon(_metricIcon(_selectedMetric)),
                  border: const OutlineInputBorder(),
                ),
                validator: _validateAmount,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: quickFillChips,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isSaving ? null : _pickDate,
                      icon: const Icon(Icons.calendar_today, size: 18),
                      label: Text(_formatDate(_selectedDate)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isSaving ? null : _pickEndTime,
                      icon: const Icon(Icons.schedule, size: 18),
                      label: Text(
                        MaterialLocalizations.of(context)
                            .formatTimeOfDay(_selectedEndTime),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Duration',
                style: textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _durationMinutesOptions.map((minutes) {
                  return ChoiceChip(
                    label: Text('${minutes}m'),
                    selected: _selectedDurationMinutes == minutes,
                    onSelected: _isSaving
                        ? null
                        : (selected) {
                            if (selected) {
                              setState(() => _selectedDurationMinutes = minutes);
                            }
                          },
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 8),
              Text(
                'Window: ${_formatTime(startTime)} – ${_formatTime(endTime)}',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 4),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Split into realistic intervals'),
                subtitle: Text(
                  _splitIntoChunks
                      ? 'Writes ~$estimatedChunks varied sensor intervals across the window'
                      : 'Writes a single sample spanning the full window',
                ),
                value: _splitIntoChunks,
                onChanged: _isSaving
                    ? null
                    : (value) => setState(() => _splitIntoChunks = value),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Flag as user-entered'),
                subtitle: Text(
                  _flagAsUserEntered
                      ? 'On: sets HKMetadataKeyWasUserEntered = true (filter testing)'
                      : 'Off: omits WasUserEntered & attaches local HKDevice',
                ),
                value: _flagAsUserEntered,
                onChanged: _isSaving
                    ? null
                    : (value) => setState(() => _flagAsUserEntered = value),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_isSaving || !_isAvailable) ? null : _saveEntry,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add),
                  label: Text(
                    _isSaving ? 'Saving...' : 'Save to Apple Health',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _validateAmount(String? value) {
    final trimmed = value?.trim() ?? '';
    switch (_selectedMetric) {
      case HealthMetricType.steps:
        if (trimmed.isEmpty) {
          return 'Enter a step count.';
        }
        final parsed = int.tryParse(trimmed);
        if (parsed == null || parsed <= 0) {
          return 'Enter a number greater than 0.';
        }
        if (parsed > 100000) {
          return 'Enter 100,000 steps or fewer per entry.';
        }
        return null;
      case HealthMetricType.activeEnergy:
        if (trimmed.isEmpty) {
          return 'Enter active calories.';
        }
        final parsed = double.tryParse(trimmed);
        if (parsed == null || parsed <= 0) {
          return 'Enter a number greater than 0.';
        }
        if (parsed > 10000) {
          return 'Enter 10,000 kcal or fewer per entry.';
        }
        return null;
      case HealthMetricType.distance:
        final unit = _distanceUnitLabel();
        final maxDistance = _useKilometers ? 160.0 : 100.0;
        if (trimmed.isEmpty) {
          return 'Enter a distance.';
        }
        final parsed = double.tryParse(trimmed);
        if (parsed == null || parsed <= 0) {
          return 'Enter a number greater than 0.';
        }
        if (parsed > maxDistance) {
          return 'Enter ${maxDistance.round()} $unit or less per entry.';
        }
        return null;
    }
  }

  Widget _buildRecentEntriesCard(
    BuildContext context,
    ColorScheme colorScheme,
  ) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Recent Entries', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            if (_recentEntries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Entries saved from Step Logger will appear here.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ..._recentEntries.map((entry) {
                final originLabel = entry.wasUserEntered
                    ? 'Manual'
                    : (entry.hasDevice ? 'Device' : 'Clean');
                final chunkLabel = entry.chunkCount == 1
                    ? '1 sample'
                    : '${entry.chunkCount} chunks';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: colorScheme.primaryContainer,
                    child: Icon(
                      _metricIcon(entry.metric),
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  title: Text(
                    _formatMetricValue(
                      entry.metric,
                      entry.value,
                      includeUnit: true,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_formatDate(entry.endTime)} · ${_formatTime(entry.startTime)} – ${_formatTime(entry.endTime)}',
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$originLabel · $chunkLabel',
                        style: textTheme.labelSmall?.copyWith(
                          color: entry.wasUserEntered
                              ? colorScheme.error
                              : colorScheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  trailing: IconButton(
                    tooltip: 'Delete entry',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _deleteEntry(entry),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
