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
  static const List<int> _durationMinutesOptions = [15, 30, 60, 90];

  final _formKey = GlobalKey<FormState>();
  final _stepsController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isAvailable = false;
  bool _isAuthorized = false;
  int _todaySteps = 0;
  List<StepEntry> _recentEntries = const [];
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
    _stepsController.dispose();
    super.dispose();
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
              'Connect Apple Health to view today\'s total and save step entries.';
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
        widget.gateway.getTodaySteps(),
        widget.gateway.getRecentAppEntries(),
      ]);
      if (!mounted) return;
      setState(() {
        _todaySteps = results[0] as int;
        _recentEntries = results[1] as List<StepEntry>;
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
              'Permission was not granted. Enable Steps in Settings > Health > Data Access & Devices > Step Logger.';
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

  void _setStepInput(int steps) {
    _stepsController.text = steps.toString();
    _stepsController.selection = TextSelection.fromPosition(
      TextPosition(offset: _stepsController.text.length),
    );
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

  Future<void> _saveSteps() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final steps = int.parse(_stepsController.text.trim());
    final endTime = _buildEndDateTime();
    final startTime =
        endTime.subtract(Duration(minutes: _selectedDurationMinutes));

    setState(() => _isSaving = true);
    try {
      await widget.gateway.addSteps(
        steps: steps,
        startTime: startTime,
        endTime: endTime,
      );
      if (!mounted) return;
      _stepsController.clear();
      _showSnackBar(
        'Saved ${_formatNumber(steps)} steps to Apple Health.',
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

  Future<void> _deleteEntry(StepEntry entry) async {
    try {
      final deleted = await widget.gateway.deleteEntry(entry.id);
      if (!mounted) return;
      if (deleted) {
        _showSnackBar(
          'Deleted ${_formatNumber(entry.steps)} steps.',
          isError: false,
        );
        await _refreshData();
      } else {
        _showSnackBar('Could not find that entry in Apple Health.',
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

  String _formatNumber(int value) {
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
    final remaining = (widget.dailyGoal - _todaySteps).clamp(0, widget.dailyGoal);
    final progress =
        widget.dailyGoal > 0 ? (_todaySteps / widget.dailyGoal).clamp(0.0, 1.0) : 0.0;
    final goalReached = _todaySteps >= widget.dailyGoal;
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
            _buildProgressCard(
              context,
              colorScheme: colorScheme,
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

  Widget _buildProgressCard(
    BuildContext context, {
    required ColorScheme colorScheme,
    required int remaining,
    required double progress,
    required bool goalReached,
  }) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text("Today's Steps", style: textTheme.titleMedium),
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
                    'Goal: ${_formatNumber(widget.dailyGoal)}',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _formatNumber(_todaySteps),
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
                        ? '${_formatNumber(_todaySteps - widget.dailyGoal)} steps over goal'
                        : '${_formatNumber(remaining)} steps remaining',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (!goalReached)
                  FilledButton.tonalIcon(
                    onPressed: _isSaving ? null : () => _setStepInput(remaining),
                    icon: const Icon(Icons.auto_fix_high, size: 18),
                    label: const Text('Fill Remaining'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHealthBanner(BuildContext context, ColorScheme colorScheme) {
    final message = _statusMessage ??
        'Connect Apple Health to read today\'s steps and log new entries.';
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

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Add Manual Steps', style: textTheme.titleMedium),
              const SizedBox(height: 12),
              TextFormField(
                controller: _stepsController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Step count',
                  hintText: 'e.g. 5000',
                  prefixIcon: Icon(Icons.directions_walk),
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final trimmed = value?.trim() ?? '';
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
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _quickStepOptions.map((amount) {
                  return ActionChip(
                    label: Text(_formatNumber(amount)),
                    onPressed: _isSaving ? null : () => _setStepInput(amount),
                  );
                }).toList(growable: false),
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
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_isSaving || !_isAvailable) ? null : _saveSteps,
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
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: colorScheme.primaryContainer,
                    child: Icon(
                      Icons.directions_walk,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  title: Text('${_formatNumber(entry.steps)} steps'),
                  subtitle: Text(
                    '${_formatDate(entry.endTime)} · ${_formatTime(entry.startTime)} – ${_formatTime(entry.endTime)}',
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
