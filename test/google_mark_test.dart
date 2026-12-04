import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyperpik_customer/core/google_mark.dart';

void main() {
  testWidgets('Google mark matches the official artwork', (tester) async {
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: RepaintBoundary(child: ColoredBox(color: Colors.white, child: Padding(padding: EdgeInsets.all(8), child: GoogleMark(size: 96))))),
    ));
    await expectLater(find.byType(RepaintBoundary).first, matchesGoldenFile('goldens/google_mark.png'));
  });
}
