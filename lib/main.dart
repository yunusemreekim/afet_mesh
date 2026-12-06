import 'package:material_ui/material_ui.dart';

import 'screens/test_screen.dart';

void main() {
  runApp(const AfetMeshApp());
}

/// Aşama 1 prototipi: tek ekranlı bağlantı/mesaj testi.
class AfetMeshApp extends StatelessWidget {
  const AfetMeshApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Afet Mesh',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.red, useMaterial3: true),
      home: const TestScreen(),
    );
  }
}
