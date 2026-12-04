import 'package:flutter/material.dart';

/// Google's four-colour G, drawn inline so nothing has to be downloaded.
class GoogleMark extends StatelessWidget {
  const GoogleMark({super.key, this.size = 17});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: const CustomPaint(painter: _GooglePainter()));
}

/// Paints Google's official "G" (the 48x48 artwork from Google's sign-in branding guidelines), scaled to the box.
class _GooglePainter extends CustomPainter {
  const _GooglePainter();

  static const _parts = [
    (0xFFEA4335, 'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z'),
    (0xFF4285F4, 'M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z'),
    (0xFFFBBC05, 'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z'),
    (0xFF34A853, 'M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z'),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    for (final (color, d) in _parts) {
      canvas.drawPath(_svgPath(d), Paint()..color = Color(color));
    }
    canvas.restore();
  }

  /// Just enough of SVG path syntax for the artwork above: M, C/c, S/s, L/l, H/h, V/v and Z.
  static Path _svgPath(String d) {
    final tokens = RegExp(r'[A-Za-z]|-?(?:\d+\.?\d*|\.\d+)').allMatches(d).map((m) => m[0]!).toList();
    final path = Path();
    var i = 0, x = 0.0, y = 0.0, cx = 0.0, cy = 0.0;
    var cmd = 'M';
    double n() => double.parse(tokens[i++]);
    while (i < tokens.length) {
      if (RegExp(r'[A-Za-z]').hasMatch(tokens[i])) cmd = tokens[i++];
      final rel = cmd == cmd.toLowerCase();
      final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
      switch (cmd.toUpperCase()) {
        case 'M':
          x = ox + n();
          y = oy + n();
          path.moveTo(x, y);
          cmd = rel ? 'l' : 'L';
        case 'L':
          x = ox + n();
          y = oy + n();
          path.lineTo(x, y);
        case 'H':
          x = ox + n();
          path.lineTo(x, y);
        case 'V':
          y = oy + n();
          path.lineTo(x, y);
        case 'C':
          final x1 = ox + n(), y1 = oy + n();
          cx = ox + n();
          cy = oy + n();
          x = ox + n();
          y = oy + n();
          path.cubicTo(x1, y1, cx, cy, x, y);
        case 'S':
          final x1 = 2 * x - cx, y1 = 2 * y - cy;
          cx = ox + n();
          cy = oy + n();
          x = ox + n();
          y = oy + n();
          path.cubicTo(x1, y1, cx, cy, x, y);
        case 'Z':
          path.close();
      }
      if (cmd.toUpperCase() != 'C' && cmd.toUpperCase() != 'S') {
        cx = x;
        cy = y;
      }
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
