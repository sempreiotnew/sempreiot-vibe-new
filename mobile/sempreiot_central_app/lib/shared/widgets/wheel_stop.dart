import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// The wheel and the trackpad end here: what is inside [child] takes them
/// first, and nothing outside of it moves.
///
/// A browser sends a trackpad as wheel events with a little sideways in
/// every one. A pager of tabs around a page took that part and snapped
/// back, again and again: the screen trembled. And InteractiveViewer moves
/// on a wheel event without claiming it, so the page under it scrolled at
/// the same time. Touch is not a wheel: a finger still swipes the tabs.
class WheelStop extends StatelessWidget {
  const WheelStop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: (event) {
          // The first to register has the event: whoever is inside already
          // did, if it can scroll at all.
          if (event is PointerScrollEvent) {
            GestureBinding.instance.pointerSignalResolver
                .register(event, (_) {});
          }
        },
        child: child,
      );
}
