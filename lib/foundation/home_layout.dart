import 'appdata.dart';

enum HomeSection {
  sync('Sync status'),
  resume('Continue'),
  shortcuts('Quick access'),
  history('History'),
  later('Watch Later'),
  calendar('Airing Schedule'),
  local('Local'),
  updates('Follow Updates'),
  images('Image Favorites');

  const HomeSection(this.title);
  final String title;

  static List<HomeSection> ordered(Settings settings) {
    final byId = {for (final item in values) item.name: item};
    final order = settings['homeSectionOrder'];
    return {
      if (order is List)
        for (final id in order)
          if (byId[id] case final item?) item,
      ...values,
    }.toList();
  }

  bool visible(Settings settings) {
    if (this == calendar) return settings['showBangumiCalendar'] != false;
    final hidden = settings['hiddenHomeSections'];
    return hidden is! List || !hidden.contains(name);
  }

  static void apply(
    Settings settings,
    List<String> order,
    Set<String> visible,
  ) {
    settings.updateLayout({
      'homeSectionOrder': List<String>.of(order),
      'hiddenHomeSections': [
        for (final item in values)
          if (item != calendar && !visible.contains(item.name)) item.name,
      ],
      'showBangumiCalendar': visible.contains(calendar.name),
    });
  }
}
