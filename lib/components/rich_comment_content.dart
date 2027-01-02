import 'dart:collection';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:photo_view/photo_view.dart';
import 'package:venera/components/components.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart' show CommentEmote;
import 'package:venera/foundation/image_provider/cached_image.dart';
import 'package:venera/utils/app_links.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/translations.dart';

import 'bangumi_comment_html.dart';

class _Tag {
  final String name;
  final Map<String, String> attributes;

  const _Tag(this.name, this.attributes);

  /// [hidden] is for the text of a mask that was not tapped yet;
  /// [onReveal] shows it. Recognizers made here are added to [made], for
  /// the caller to dispose of.
  TextSpan merge(TextSpan s, BuildContext context,
      {bool hidden = false, VoidCallback? onReveal,
      List<GestureRecognizer>? made}) {
    var style = s.style ?? ts;
    style = switch (name) {
      'quote' => style.italic.withColor(context.colorScheme.onSurfaceVariant),
      'code' => style.copyWith(fontFamily: 'monospace'),
      // Text and ground of one colour: there, but not to be read.
      'mask' => hidden
          ? style.copyWith(
              color: context.colorScheme.onSurface,
              backgroundColor: context.colorScheme.onSurface)
          : style.copyWith(
              backgroundColor: context.colorScheme.surfaceContainerHighest),
      'b' => style.bold,
      'i' => style.italic,
      'u' => style.underline,
      's' => style.lineThrough,
      'a' => style.withColor(context.colorScheme.primary),
      'strong' => style.bold,
      'span' => () {
        if (attributes.containsKey('style')) {
          var s = attributes['style']!;
          var css = s.split(';');
          for (var c in css) {
            var kv = c.split(':');
            if (kv.length == 2) {
              var key = kv[0].trim();
              var value = kv[1].trim();
              switch (key) {
                case 'color':
                  // Color is not supported, we should make text display well in light and dark mode.
                  break;
                case 'font-weight':
                  if (value == 'bold') {
                    style = style.bold;
                  } else if (value == 'lighter') {
                    style = style.light;
                  }
                  break;
                case 'font-style':
                  if (value == 'italic') {
                    style = style.italic;
                  }
                  break;
                case 'text-decoration':
                  if (value == 'underline') {
                    style = style.underline;
                  } else if (value == 'line-through') {
                    style = style.lineThrough;
                  }
                  break;
                case 'font-size':
                  // Font size is not supported.
                  break;
              }
            }
          }
        }
        return style;
      }(),
      _ => style,
    };
    if (style.color != null) {
      style = style.copyWith(decorationColor: style.color);
    }
    var recognizer = s.recognizer;
    if (name == 'a') {
      var link = attributes['href'];
      if (link != null && link.isURL) {
        recognizer = TapGestureRecognizer()
          ..onTap = () {
            handleLink(link);
          };
        made?.add(recognizer);
      }
    }
    // Over a link in it too: a tap reveals, it does not follow the link.
    if (name == 'mask' && hidden && onReveal != null) {
      recognizer = TapGestureRecognizer()..onTap = onReveal;
      made?.add(recognizer);
    }
    return TextSpan(text: s.text, style: style, recognizer: recognizer);
  }

  static void handleLink(String link) async {
    if (link.isURL) {
      if (await handleAppLink(Uri.parse(link))) {
        Navigator.of(App.rootContext).maybePop();
      } else {
        launchUrlString(link);
      }
    }
  }
}

class _InlineEmote extends StatelessWidget {
  const _InlineEmote({required this.code, required this.emote});

  final String code;
  final CommentEmote emote;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(emote.size);
    return Image(
      image: CachedImageProvider(emote.url),
      semanticLabel: code,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => Text(code),
    );
  }
}

class _CommentImage {
  final String url;
  final String? link;

  const _CommentImage(this.url, this.link);
}

class RichCommentContent extends StatefulWidget {
  const RichCommentContent({
    super.key,
    required this.text,
    this.showImages = true,
    this.bangumi = false,
    this.emotes = const {},
  });

  final String text;

  final bool showImages;
  final Map<String, CommentEmote> emotes;

  /// Episode discussions contain BBCode rather than HTML.
  final bool bangumi;

  @override
  State<RichCommentContent> createState() => _RichCommentContentState();
}

class _RichCommentContentState extends State<RichCommentContent> {
  var textSpan = <InlineSpan>[];
  var images = <_CommentImage>[];
  StringBuffer? _copyText;

  /// A Bangumi comment as it was written: runs of text (a list of spans)
  /// and of pictures (a list of [_CommentImage]) in their order. Gathered
  /// under the text, the pictures left empty lines where they had been.
  var _blocks = <Object>[];

  /// Whether the masked text of this comment was tapped.
  bool revealed = false;
  final _recognizers = <GestureRecognizer>[];

  static const _smiles = 'https://bgm.tv/img/smiles/';

  @override
  void dispose() {
    for (var recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    render();
  }

  @override
  void didUpdateWidget(RichCommentContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text || widget.emotes != oldWidget.emotes ||
        widget.bangumi != oldWidget.bangumi) {
      revealed = false;
      render();
    }
  }

  bool isValidUrlChar(String char) {
    return RegExp(r'[a-zA-Z0-9%:/.@\-_?&=#*!+;]').hasMatch(char);
  }

  void render() {
    for (var recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    textSpan = [];
    images = [];
    _blocks = [];
    var s = Queue<_Tag>();

    int i = 0;
    var buffer = StringBuffer();
    var text = widget.text;
    text = text.replaceAll('\r\n', '\n');
    text = text.replaceAll('&amp;', '&');

    _copyText = null;
    // Only match literal codes in text runs. Keep HTML attributes and
    // autodetected URLs intact, and prefer the longest overlapping code.
    final codes = widget.emotes.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final pattern = codes.isEmpty || widget.bangumi ? null :
        RegExp(codes.map(RegExp.escape).join('|'));

    void insertEmote(String code, CommentEmote emote) {
      _copyText ??= StringBuffer(
        TextSpan(children: textSpan).toPlainText(includePlaceholders: false),
      );
      _copyText!.write(code);
      textSpan.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: _InlineEmote(code: code, emote: emote),
      ));
    }

    void writeBuffer() {
      if (buffer.isEmpty) return;
      var value = buffer.toString();
      if (widget.bangumi) {
        value = value.replaceAll('&lt;', '<').replaceAll('&gt;', '>');
      }
      var span = TextSpan(text: value);
      // A mask last, whatever it holds: a link in it took its colour and
      // its tap, and the hidden text could be read and was not revealed.
      for (var tag in [
        ...s.where((t) => t.name != 'mask'),
        ...s.where((t) => t.name == 'mask'),
      ]) {
        span = tag.merge(span, context,
            hidden: !revealed,
            onReveal: () => setState(() {
              revealed = true;
              render();
            }),
            made: _recognizers);
      }
      void append(String part) {
        if (part.isEmpty) return;
        _copyText?.write(part);
        textSpan.add(TextSpan(text: part, style: span.style, recognizer: span.recognizer));
      }

      var start = 0;
      if (pattern != null && !s.any((tag) => tag.name == 'a')) {
        for (final match in pattern.allMatches(value)) {
          append(value.substring(start, match.start));
          final code = match[0]!;
          insertEmote(code, widget.emotes[code]!);
          start = match.end;
        }
      }
      append(value.substring(start));
      buffer.clear();
    }

    if (widget.bangumi) {
      text = bangumiCommentHtml(text);
    }

    // Ends the run of text before a picture, or at the end.
    void closeText() {
      writeBuffer();
      var spans = _trimmed(textSpan);
      if (spans.isNotEmpty) {
        _blocks.add(spans);
      }
      textSpan = [];
    }

    while (i < text.length) {
      if (text[i] == '<' && i != text.length - 1) {
        if (text[i + 1] != '/') {
          // start tag
          var j = text.indexOf('>', i);
          if (j != -1) {
            var tagContent = text.substring(i + 1, j);
            var splits = tagContent.split(' ');
            splits.removeWhere((element) => element.isEmpty);
            var tagName = splits[0];
            var attributes = <String, String>{};
            for (var k = 1; k < splits.length; k++) {
              var attr = splits[k];
              var separator = attr.indexOf('=');
              if (separator > 0) {
                attributes[attr.substring(0, separator)] =
                    attr.substring(separator + 1).replaceAll('"', '');
              }
            }
            const acceptedTags = [
              'img',
              'a',
              'b',
              'i',
              'u',
              's',
              'br',
              'span',
              'strong',
            ];
            const bangumiTags = ['quote', 'mask', 'code'];
            if (acceptedTags.contains(tagName) ||
                widget.bangumi && bangumiTags.contains(tagName)) {
              writeBuffer();
              if (tagName == 'img' &&
                  widget.bangumi &&
                  (attributes['src'] ?? '').startsWith(_smiles)) {
                // A sticker stands where it was typed, not under the text.
                textSpan.add(WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Image(
                    width: 22,
                    height: 22,
                    image: CachedImageProvider(attributes['src']!),
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox(width: 22, height: 22),
                  ),
                ));
              } else if (tagName == 'img') {
                var url = attributes['src'];
                final marker = attributes['data-emote'];
                if (!widget.bangumi && marker != null && marker.isNotEmpty) {
                  final emote = CommentEmote.parse({
                    'url': url,
                    'size': double.tryParse(attributes['size'] ?? ''),
                  });
                  if (emote != null) {
                    insertEmote(marker, emote);
                  } else {
                    buffer.write(marker);
                  }
                  i = j + 1;
                  continue;
                }
                String? link;
                for (var tag in s) {
                  if (tag.name == 'a') {
                    link = tag.attributes['href'];
                    break;
                  }
                }
                if (url != null && widget.bangumi) {
                  closeText();
                  var last = _blocks.isEmpty ? null : _blocks.last;
                  if (last is List<_CommentImage>) {
                    last.add(_CommentImage(url, link));
                  } else {
                    _blocks.add([_CommentImage(url, link)]);
                  }
                } else if (url != null) {
                  images.add(_CommentImage(url, link));
                }
              } else if (tagName == 'br') {
                buffer.write('\n');
              } else {
                s.add(_Tag(tagName, attributes));
              }
              i = j + 1;
              continue;
            }
          }
        } else {
          // end tag
          var j = text.indexOf('>', i);
          if (j != -1) {
            var tagContent = text.substring(i + 2, j);
            var splits = tagContent.split(' ');
            splits.removeWhere((element) => element.isEmpty);
            var tagName = splits[0];
            if (s.isNotEmpty && s.last.name == tagName) {
              writeBuffer();
              s.removeLast();
              i = j + 1;
              continue;
            }
            if (tagName == 'br') {
              i = j + 1;
              buffer.write('\n');
              continue;
            }
          }
        }
      } else if (text.length - i > 8 &&
          text.substring(i, i + 4) == 'http' &&
          !s.any((e) => e.name == 'a') &&
          // A bare link in a mask stays hidden text until it is revealed.
          (revealed || !s.any((e) => e.name == 'mask'))) {
        // auto link
        int j = i;
        for (; j < text.length; j++) {
          if (!isValidUrlChar(text[j])) {
            break;
          }
        }
        var url = text.substring(i, j);
        if (url.isURL) {
          writeBuffer();
          var recognizer = TapGestureRecognizer()
            ..onTap = () {
              _Tag.handleLink(url);
            };
          _recognizers.add(recognizer);
          _copyText?.write(url);
          textSpan.add(
            TextSpan(
              text: url,
              style: ts.withColor(context.colorScheme.primary),
              recognizer: recognizer,
            ),
          );
          i = j;
          continue;
        }
      }
      buffer.write(text[i]);
      i++;
    }
    writeBuffer();
    if (widget.bangumi) {
      closeText();
    }
  }

  /// [spans] without the white space at their ends: the line breaks that
  /// stood between text and a picture.
  static List<InlineSpan> _trimmed(List<InlineSpan> spans) {
    spans = [...spans];
    TextSpan cut(TextSpan span, String text) => TextSpan(
        text: text, style: span.style, recognizer: span.recognizer);
    while (spans.isNotEmpty) {
      var first = spans.first;
      if (first is! TextSpan || first.text == null) break;
      var text = first.text!.trimLeft();
      if (text.isEmpty) {
        spans.removeAt(0);
        continue;
      }
      spans[0] = cut(first, text);
      break;
    }
    while (spans.isNotEmpty) {
      var last = spans.last;
      if (last is! TextSpan || last.text == null) break;
      var text = last.text!.trimRight();
      if (text.isEmpty) {
        spans.removeLast();
        continue;
      }
      spans[spans.length - 1] = cut(last, text);
      break;
    }
    return spans;
  }

  Widget _buildBangumi(BuildContext context) {
    var style = DefaultTextStyle.of(context).style;
    var plain = <String>[];
    var children = <Widget>[];
    for (var block in _blocks) {
      if (block is List<InlineSpan>) {
        var span = TextSpan(style: style, children: block);
        plain.add(span.toPlainText(includePlaceholders: false));
        children.add(Text.rich(span));
      } else if (block is List<_CommentImage> && widget.showImages) {
        children.add(Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [for (var e in block) CommentPicture(url: e.url)],
        ));
      }
    }
    // Selectable text has no place for stickers, and in a list a second
    // quick flick is a double tap to it: it selected words instead of
    // scrolling. On a touch screen the comment is copied by a long press.
    return CopyableText(
      text: plain.join('\n'),
      child: children.length == 1
          ? children.single
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  children[i],
                ],
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.bangumi) {
      return _buildBangumi(context);
    }
    final span = TextSpan(style: DefaultTextStyle.of(context).style, children: textSpan);
    Widget content = _copyText == null
        ? SelectableText.rich(span)
        : CopyableText(text: _copyText.toString(), child: Text.rich(span));
    if (images.isNotEmpty && widget.showImages) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          content,
          Wrap(
            runSpacing: 4,
            spacing: 4,
            children: [
              for (final image in images)
                CommentPicture(
                  url: image.url,
                  onTap: image.link == null
                      ? null
                      : () => _Tag.handleLink(image.link!),
                ),
            ],
          ),
        ],
      );
    }
    return content;
  }
}

/// Text that is selected with the mouse, and copied whole by a long press
/// where there is none.
class CopyableText extends StatelessWidget {
  const CopyableText({super.key, required this.text, required this.child});

  final String text;

  /// Not selectable by itself.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (App.isDesktop) {
      return SelectionArea(child: child);
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () {
        Clipboard.setData(ClipboardData(text: text));
        context.showMessage(kind: ToastKind.success, message: 'Copied'.tl);
      },
      child: child,
    );
  }
}

class CommentPicture extends StatelessWidget {
  const CommentPicture({super.key, required this.url, this.onTap});

  final String url;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final image = CachedImageProvider(url);
    Widget placeholder([Widget? child]) => Container(
      width: 100,
      height: 100,
      color: context.colorScheme.surfaceContainerLow,
      child: child,
    );
    return InkWell(
      onTap: onTap ?? () => _preview(context, image),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240, maxHeight: 160),
          child: Image(
            image: image,
            fit: BoxFit.contain,
            frameBuilder: (context, child, frame, sync) =>
                frame == null && !sync ? placeholder() : child,
            errorBuilder: (context, error, stackTrace) => placeholder(
              const Icon(PhosphorIconsRegular.imageBroken),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _preview(BuildContext context, ImageProvider image) => showDialog(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      constraints: const BoxConstraints(maxWidth: 1200),
      child: SizedBox(
        width: double.infinity,
        height: MediaQuery.sizeOf(context).height * .8,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PhotoView(
              imageProvider: image,
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.covered * 3,
              backgroundDecoration: const BoxDecoration(color: Colors.black),
              loadingBuilder: (context, event) =>
                  const Center(child: CircularProgressIndicator()),
              errorBuilder: (context, error, stackTrace, retry) => const Center(
                child: Icon(PhosphorIconsRegular.imageBroken, color: Colors.white),
              ),
            ),
            PositionedDirectional(
              top: AppSpacing.sm,
              end: AppSpacing.sm,
              child: IconButton.filledTonal(
                tooltip: 'Close'.tl,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(PhosphorIconsRegular.x),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
