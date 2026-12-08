import 'package:flutter/material.dart';

/// The gradient of the welcome screens (splash and intro).
const welcomeColors = [Color(0xFF2A1280), Color(0xFF140B3A), Color(0xFF0B0716)];

/// How many dark welcome screens are showing. While above zero, the app paints the bands outside its safe area to match.
final darkBands = ValueNotifier<int>(0);

/// Wrap a screen in this when it is dark from edge to edge.
class DarkBands extends StatefulWidget {
  const DarkBands({super.key, required this.child});
  final Widget child;

  @override
  State<DarkBands> createState() => _DarkBandsState();
}

class _DarkBandsState extends State<DarkBands> {
  // After the frame: the listener sits above this widget and cannot be rebuilt while this one is being built.
  void _count(int by) => WidgetsBinding.instance.addPostFrameCallback((_) => darkBands.value += by);

  @override
  void initState() {
    super.initState();
    _count(1);
  }

  @override
  void dispose() {
    _count(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
