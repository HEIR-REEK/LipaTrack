import 'package:material_ui/material_ui.dart';

/// The same LipaTrack mark used by the Android launcher and the web app.
class BrandMark extends StatelessWidget {
  const BrandMark({this.size = 44, super.key});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/brand/lipatrack.png',
        width: size,
        height: size,
        excludeFromSemantics: true,
      );
}
