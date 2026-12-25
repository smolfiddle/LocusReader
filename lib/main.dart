import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'core/contracts.dart';
import 'core/logging.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final bridge = MethodChannelLocusBridge();
  final controller = LocusController(bridge: bridge, log: LocusDiagnosticLog());
  unawaited(controller.attachIntents());
  await controller.initialize();
  runApp(LocusApp(controller: controller));
}
