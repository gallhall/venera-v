typedef BilibiliCommentLink = ({Uri uri, String? title});

class BilibiliReply {
  const BilibiliReply({
    required this.id,
    required this.author,
    required this.avatar,
    required this.message,
    required this.time,
    required this.likes,
    required this.replyCount,
    this.emotes = const {},
    this.pictures = const [],
    this.links = const {},
  });

  final int id;
  final String author;
  final String? avatar;
  final String message;
  final DateTime? time;
  final int likes;
  final int replyCount;
  final Map<String, ({String url, bool large})> emotes;
  final List<String> pictures;
  final Map<String, BilibiliCommentLink> links;

  static Uri? webUri(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value.startsWith('//') ? 'https:$value' : value);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }

  static String? _imageUrl(Object? value) =>
      webUri(value)?.replace(scheme: 'https').toString();

  static BilibiliReply? fromJson(Object? value) {
    if (value is! Map || value['rpid'] is! int) return null;
    var member = value['member'];
    final content = value['content'] is Map
        ? value['content'] as Map
        : const {};
    var time = value['ctime'];
    final emotes = content['emote'];
    final pictures = content['pictures'];
    final links = content['jump_url'];
    return BilibiliReply(
      id: value['rpid'] as int,
      author: member is Map && member['uname'] is String
          ? member['uname'] as String
          : '',
      avatar: _imageUrl(member is Map ? member['avatar'] : null),
      message: content['message'] is String ? content['message'] as String : '',
      time: time is int && time > 0 && time <= 8640000000000
          ? DateTime.fromMillisecondsSinceEpoch(time * 1000, isUtc: true)
          : null,
      likes: value['like'] is int ? value['like'] as int : 0,
      replyCount: value['rcount'] is int ? value['rcount'] as int : 0,
      emotes: {
        if (emotes is Map)
          for (final MapEntry(:key, :value) in emotes.entries)
            if (key is String && value is Map)
              if (_imageUrl(value['url']) case final url?)
                key: (
                  url: url,
                  large: value['meta'] is Map && value['meta']['size'] == 2,
                ),
      },
      pictures: [
        if (pictures is List)
          for (final picture in pictures)
            if (picture is Map) ?_imageUrl(picture['img_src']),
      ],
      links: {
        if (links is Map)
          for (final MapEntry(:key, :value) in links.entries)
            if (key is String && key.isNotEmpty && value is Map)
              if ((webUri(value['pc_url']) ?? webUri(value['app_url_schema']))
                  case final uri?)
                key: (
                  uri: uri,
                  title: value['title'] is String
                      ? value['title'] as String
                      : null,
                ),
      },
    );
  }
}

class BilibiliDiscussionPage {
  const BilibiliDiscussionPage(
    this.replies, {
    this.nextOffset,
    this.nextPage,
    this.reportedCount,
  });

  final List<BilibiliReply> replies;
  final String? nextOffset;
  final int? nextPage;
  final int? reportedCount;

  static List<BilibiliReply> parseReplies(Object? values) => [
    if (values is List)
      for (var value in values)
        if (BilibiliReply.fromJson(value) case var reply?) reply,
  ];
}
