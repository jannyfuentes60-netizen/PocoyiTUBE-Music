import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
void main(){test('+115 menu grande sin lente premium por pixel',(){final s=File('lib/widgets/mornye_menu.dart').readAsStringSync();expect(s,contains('refracts: false'));expect(s,contains('_PourClipper'));expect(s,isNot(contains('OverflowBox(')));expect(File('pubspec.yaml').readAsStringSync(),contains('1.0.13+124'));});}
