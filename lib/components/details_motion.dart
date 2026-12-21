part of 'components.dart';

mixin AppDetailsMotion<T extends StatefulWidget> on State<T> {
  ColorScheme? coverTint;
  (ImageProvider, Brightness)? _tintKey;

  void resolveCoverTint(ImageProvider? coverImage, Brightness brightness) {
    if (coverImage == null) {
      _tintKey = null;
      coverTint = null;
      return;
    }
    final key = (coverImage, brightness);
    if (_tintKey == key) {
      return;
    }
    _tintKey = key;
    coverTint = null;
    ColorScheme.fromImageProvider(provider: key.$1, brightness: brightness)
        .then((colors) {
          if (mounted && _tintKey == key) {
            setState(() => coverTint = colors);
          }
        })
        .catchError((Object error) {
          // An unavailable cover leaves the application palette in place.
        });
  }

  bool showAppbarTitle = false, showFAB = false;
  ScrollController get scrollController;
  void onScroll() {
    var offset =
        scrollController.position.pixels -
        scrollController.position.minScrollExtent;
    if (showFAB != (offset > 0) || showAppbarTitle != (offset > 100)) {
      setState(() {
        showFAB = offset > 0;
        showAppbarTitle = offset > 100;
      });
    }
  }
}
