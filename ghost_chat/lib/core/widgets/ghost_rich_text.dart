import 'package:flutter/material.dart';

import '../chat/rich_text_parser.dart';
import '../constants/app_colors.dart';

/// `||spoiler||`, ```kod bloğu```, `satır içi kod`, `@etiket` ve `#kanal`
/// biçimlendirmelerini destekleyen mesaj görünümü.
class GhostRichText extends StatefulWidget {
  final String text;
  final double fontSize;
  final Color? textColor;

  const GhostRichText({
    super.key,
    required this.text,
    this.fontSize = 14.5,
    this.textColor,
  });

  @override
  State<GhostRichText> createState() => _GhostRichTextState();
}

class _GhostRichTextState extends State<GhostRichText> {
  final Set<int> _revealedSpoilers = <int>{};

  @override
  Widget build(BuildContext context) {
    final tokens = parseRichTokens(widget.text);
    final baseColor =
        widget.textColor ?? AppColors.textPrimary.withValues(alpha: 0.92);
    final hasCodeBlock =
        tokens.any((t) => t.type == RichTokenType.codeBlock);

    if (!hasCodeBlock) {
      return _buildInlineWrap(tokens, baseColor);
    }

    final children = <Widget>[];
    final inlineBuffer = <RichToken>[];

    void flushInline() {
      if (inlineBuffer.isEmpty) return;
      children.add(_buildInlineWrap(List.of(inlineBuffer), baseColor));
      inlineBuffer.clear();
    }

    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.type == RichTokenType.codeBlock) {
        flushInline();
        children.add(
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1016),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (token.language != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      token.language!.toUpperCase(),
                      style: TextStyle(
                        color: AppColors.accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                SelectableText(
                  token.text,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    color: const Color(0xFFE2E8F0),
                    fontSize: widget.fontSize - 1,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        inlineBuffer.add(token);
      }
    }
    flushInline();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  Widget _buildInlineWrap(List<RichToken> tokens, Color baseColor) {
    final spans = <InlineSpan>[];
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      switch (token.type) {
        case RichTokenType.text:
          spans.add(TextSpan(
            text: token.text,
            style: TextStyle(
              color: baseColor,
              fontSize: widget.fontSize,
              height: 1.4,
            ),
          ));
          break;
        case RichTokenType.inlineCode:
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFF1A1D26),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                token.text,
                style: TextStyle(
                  fontFamily: 'monospace',
                  color: const Color(0xFF38BDF8),
                  fontSize: widget.fontSize - 1,
                ),
              ),
            ),
          ));
          break;
        case RichTokenType.spoiler:
          final revealed = _revealedSpoilers.contains(i);
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: GestureDetector(
              onTap: () => setState(() {
                if (revealed) {
                  _revealedSpoilers.remove(i);
                } else {
                  _revealedSpoilers.add(i);
                }
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: revealed
                      ? AppColors.surfaceAlt
                      : const Color(0xFF232631),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  token.text,
                  style: TextStyle(
                    color: revealed ? baseColor : Colors.transparent,
                    fontSize: widget.fontSize,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ));
          break;
        case RichTokenType.mention:
          final isEveryone = token.text.toLowerCase() == '@everyone' ||
              token.text.toLowerCase() == '@herkes';
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: (isEveryone ? Colors.amber : AppColors.accent)
                    .withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                token.text,
                style: TextStyle(
                  color: isEveryone ? Colors.amberAccent : AppColors.accent,
                  fontSize: widget.fontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ));
          break;
        case RichTokenType.channel:
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFF06B6D4).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                token.text,
                style: TextStyle(
                  color: const Color(0xFF22D3EE),
                  fontSize: widget.fontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ));
          break;
        case RichTokenType.codeBlock:
          break;
      }
    }

    return SelectableText.rich(TextSpan(children: spans));
  }
}
