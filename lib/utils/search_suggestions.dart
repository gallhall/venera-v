import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/utils/tags_translation.dart';

bool matchesSuggestion(String text, String key, String value) =>
    text.trim().isNotEmpty &&
    (key.startsWith(text) ||
        key.substring(key.lastIndexOf(' ') + 1).startsWith(text) ||
        value.contains(text));

String applySuggestion(
  String query,
  String text,
  TranslationType? type,
  ComicSource? source,
) {
  final words = query.split(' ');
  final pair = words.length >= 2
      ? words.sublist(words.length - 2).join(' ')
      : '';
  final suffix = matchesSuggestion(pair, text, text.translateTagsToCN)
      ? pair
      : words.last;
  final tag = text.contains(' ') ? "'$text'" : text;
  final insert =
      source?.onTagSuggestionSelected?.call(type?.name ?? '', text) ??
      (type == null ? tag : "${type.name}:$tag");
  return "${query.substring(0, query.length - suffix.length)}$insert ";
}
