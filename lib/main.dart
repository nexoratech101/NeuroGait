import 'package:flutter/material.dart';

import 'ui/brand.dart';
import 'ui/devices_screen.dart';

void main() {
  runApp(const GaitApp());
}

class GaitApp extends StatelessWidget {
  const GaitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: Brand.name,
      theme: Brand.theme(),
      home: const DevicesScreen(),
    );
  }
}
