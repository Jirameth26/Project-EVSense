import 'package:material_ui/material_ui.dart';
import 'package:evsense/core/constants/app_theme.dart';
import 'package:evsense/core/router/app_router.dart';

class EvSenseApp extends StatelessWidget {
  const EvSenseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'EVSense Logger',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      themeMode: ThemeMode.light,
      routerConfig: appRouter,
    );
  }
}
