import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'services/push_service.dart';
import 'state/app_state.dart';
import 'ui/app_shell.dart';
import 'ui/onboarding_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PushService.initialize();
  runApp(const ProviderScope(child: DuoHubApp()));
}

class DuoHubApp extends ConsumerWidget {
  const DuoHubApp({super.key});

  static const _fallbackSeed = Color(0xFF006A6A);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(duoHubProvider);

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final lightScheme = lightDynamic?.harmonized() ??
            ColorScheme.fromSeed(seedColor: _fallbackSeed, brightness: Brightness.light);
        final darkScheme = darkDynamic?.harmonized() ??
            ColorScheme.fromSeed(seedColor: _fallbackSeed, brightness: Brightness.dark);

        return MaterialApp(
          title: 'Duo Hub',
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.system,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: lightScheme,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: darkScheme,
          ),
          home: !state.initialized
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : state.isPaired
                  ? const AppShell()
                  : const OnboardingScreen(),
        );
      },
    );
  }
}
