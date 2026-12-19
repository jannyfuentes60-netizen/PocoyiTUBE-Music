import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Liquid Glass NATIVO de Apple en iPhone (iOS 26+): vista UIKit con
/// `UIGlassEffect` registrada en AppDelegate.swift. En iOS anterior
/// la misma vista cae a `UIBlurEffect` del sistema (material nativo,
/// no imitación). Fuera de iOS no se usa: Android/Windows siguen con
/// el vidrio Mornye.
bool get useNativeIosGlass =>
    !kIsWeb &&
    Platform.isIOS &&
    !Platform.environment.containsKey('FLUTTER_TEST');

class NativeIosGlass extends StatelessWidget {
  const NativeIosGlass({super.key, required this.radius, required this.dark});

  final double radius;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: UiKitView(
        viewType: 'djfaraon.pocoyitube.music/native-glass',
        creationParams: <String, dynamic>{'radius': radius, 'dark': dark},
        creationParamsCodec: const StandardMessageCodec(),
      ),
    );
  }
}
