import 'package:material_ui/material_ui.dart';

import 'screens/step_logger_home.dart';
import 'services/health_kit_service.dart';

void main() {
  runApp(const StepLoggerApp());
}

class StepLoggerApp extends StatelessWidget {
  const StepLoggerApp({
    super.key,
    this.gateway,
  });

  final HealthKitGateway? gateway;

  static const Color _seedColor = Color(0xFFFF3B5C);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Step Logger',
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seedColor,
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seedColor,
          brightness: Brightness.dark,
        ),
      ),
      home: StepLoggerHome(
        gateway: gateway ?? MethodChannelHealthKitGateway(),
      ),
    );
  }
}
