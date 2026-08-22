import 'package:flutter/material.dart';

import 'src/screens/home_shell.dart';
import 'src/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const JejakApp());
}

class JejakApp extends StatelessWidget {
  const JejakApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) {
        final t = ThemeController.instance.theme;
        return MaterialApp(
                  title: 'Jejak',
                  debugShowCheckedModeBanner: false,
                  themeMode: t.isDark ? ThemeMode.dark : ThemeMode.light,
                  darkTheme: ThemeData(
                    fontFamily: 'PlusJakartaSans',
                    brightness: Brightness.dark,
                    scaffoldBackgroundColor: t.background,
                    colorScheme: ColorScheme.dark(
                      primary: t.primary,
                      secondary: t.accent,
                      surface: t.card,
                    ),
                  ),
                  theme: ThemeData(
                    fontFamily: 'PlusJakartaSans',
                    brightness: Brightness.light,
                    scaffoldBackgroundColor: t.background,
                    colorScheme: ColorScheme.light(
                      primary: t.primary,
                      secondary: t.accent,
                      surface: t.card,
                    ),
                  ),
          home: const HomeShell(),
        );
      },
    );
  }
}
