import 'package:flutter/material.dart';

import 'app.dart';

void main() {
  // The kept sign-in is read before the first frame.
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MealPalApp());
}
