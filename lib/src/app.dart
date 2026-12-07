import 'package:flutter/material.dart';

import 'screens/library_screen.dart';
import 'theme/app_theme.dart';

class FluencaReaderApp extends StatelessWidget {
  const FluencaReaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fluenca Reader',
      debugShowCheckedModeBanner: false,
      // Like Fluenca, the app is dark regardless of the system setting.
      theme: AppTheme.dark,
      home: const LibraryScreen(),
    );
  }
}
