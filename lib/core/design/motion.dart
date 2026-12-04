import 'package:flutter/widgets.dart';

/// The lengths of the app's animations.
abstract final class Motion {
  static const scroll = Duration(milliseconds: 200);
  static const fade = Duration(milliseconds: 250);
  static const slide = Duration(milliseconds: 280);
  static const count = Duration(milliseconds: 350);
  static const ruler = Duration(milliseconds: 420);
  static const chart = Duration(milliseconds: 700);
}

/// [length], or no time at all when the phone asks for reduced motion.
Duration motion(BuildContext context, Duration length) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : length;
