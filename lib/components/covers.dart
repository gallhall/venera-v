part of 'components.dart';

/// Mouse dragging and Shift-wheel scrolling, scoped to a horizontal cover list.
/// Scrollable reads only dx normally, leaving vertical wheel input to the page.
class HorizontalCoverList extends StatelessWidget {
  const HorizontalCoverList({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
        pointerAxisModifiers: {
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.shiftRight,
        },
      ),
      child: child,
    );
  }
}

/// Chinese and Japanese text may wrap between any two characters, so a short
/// last word such as the season in "转生就是剑 第二季" ends up split as
/// "第 / 二季". Glue that word with word joiners; the space before it stays a
/// break, so it moves to the next line whole.
String keepLastWordTogether(String title, {int maxLength = 6}) {
  final space = title.trimRight().lastIndexOf(' ');
  if (space <= 0) {
    return title;
  }
  final last = title.substring(space + 1).trimRight();
  if (last.isEmpty || last.characters.length > maxLength) {
    return title;
  }
  return title.substring(0, space + 1) + last.characters.join(_wordJoiner);
}

const _wordJoiner = '⁠';

/// Paint the interaction overlay above opaque cover images.
class CoverButton extends StatelessWidget {
  const CoverButton({
    super.key,
    required this.onTap,
    required this.child,
    required this.label,
    this.onLongPress,
    this.borderRadius,
    this.clipChild = true,
  });

  /// A cover with a caption under it: the cover clips its own corners, only
  /// the press highlight is rounded, and the caption is never cut.
  const CoverButton.captioned({
    super.key,
    required this.onTap,
    required this.child,
    required this.label,
    this.onLongPress,
  }) : borderRadius = null,
       clipChild = false;

  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final String label;
  final BorderRadius? borderRadius;

  /// Round the child's corners too. Off when the child holds text that
  /// reaches the corners, which the rounding would cut.
  final bool clipChild;

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ??
        BorderRadius.circular(clipChild ? AppRadius.md : AppRadius.xs);
    final button = Stack(
      fit: StackFit.passthrough,
      children: [
        ExcludeSemantics(
          child: ExcludeFocus(child: IgnorePointer(child: child)),
        ),
        Positioned.fill(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              borderRadius: radius,
              mouseCursor: SystemMouseCursors.click,
              child: Semantics(label: label, child: const SizedBox.expand()),
            ),
          ),
        ),
      ],
    );
    return AppPressable(hoverLift:true, child:clipChild ? ClipRRect(borderRadius:radius,child:button):button);
  }
}

class ComicCoverButton extends StatelessWidget {
  const ComicCoverButton({
    super.key,
    required this.comic,
    required this.heroID,
    required this.onTap,
  });

  final Comic comic;
  final int heroID;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 98,
      child: CoverButton(
        label: comic.title,
        onTap: onTap,
        child: Hero(
          tag: 'cover$heroID',
          child: ColoredBox(
            color: context.colorScheme.surfaceContainerHigh,
            child: FallbackImage(
              image: comicCoverProvider(comic),
              fallback: _historyCoverFallback(comic),
              width: 98,
              height: 132,
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
    );
  }
}
