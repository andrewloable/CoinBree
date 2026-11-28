import 'package:material_ui/material_ui.dart';

void main() => runApp(const CoinBreeApp());

/// Primary brand colour. branding/README.md lists the full palette.
const brandTeal = Color(0xFF0E9C9A);

class CoinBreeApp extends StatelessWidget {
  const CoinBreeApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CoinBree',
    theme: ThemeData(colorSchemeSeed: brandTeal),
    darkTheme: ThemeData(
      colorSchemeSeed: brandTeal,
      brightness: Brightness.dark,
    ),
    // Placeholder. docs/03-roadmap.md Phase 1 replaces it with the real app.
    home: const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image(image: AssetImage('branding/png/mark.png'), width: 160),
            SizedBox(height: 24),
            Text(
              'CoinBree',
              style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800),
            ),
            Text("Money tracking that's a breeze."),
          ],
        ),
      ),
    ),
  );
}
