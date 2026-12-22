import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';

void main() {
  ComicDetails details(int? total, bool liked) => ComicDetails.fromJson({
    'sourceKey': 'picacg',
    'comicId': 'test',
    'title': 'Test',
    'cover': '',
    'tags': {},
    'likesCount': total,
    'isLiked': liked,
  });

  test('displayed likes count only local changes', () {
    expect(details(42, true).displayedLikes(true), 42);
    expect(details(42, true).displayedLikes(false), 41);
    expect(details(42, false).displayedLikes(true), 43);
    expect(details(0, true).displayedLikes(false), 0);
    expect(details(0, false).displayedLikes(false), 0);
    expect(details(null, false).displayedLikes(true), isNull);
  });

  test('single choices stay raw while multi-select stays JSON', () {
    expect(SearchOptions.encodeDefault('title'), 'title');
    expect(SearchOptions.encodeDefault('false'), 'false');
    expect(SearchOptions.encodeDefault(['a', 'b']), '["a","b"]');
    expect(SearchOptions.encodeDefault(null), isNull);
  });
}
