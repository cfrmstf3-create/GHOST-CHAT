enum RichTokenType { text, spoiler, inlineCode, codeBlock, mention, channel }

class RichToken {
  final RichTokenType type;
  final String text;
  final String? language;

  const RichToken(this.type, this.text, {this.language});
}

/// Mesaj metnini `||spoiler||`, ```kod bloğu```, `satır içi kod`,
/// `@etiket` ve `#kanal` parçalarına ayırır.
List<RichToken> parseRichTokens(String input) {
  if (input.isEmpty) return const [];
  final tokens = <RichToken>[];
  final pattern = RegExp(
    r'```([a-zA-Z0-9_+-]*)\n?([\s\S]*?)```|\|\|([^\n|]+?)\|\||`([^`\n]+)`|(@[a-zA-Z0-9_ğüşöçıİĞÜŞÖÇ.-]+)|(#[a-zA-Z0-9_ğüşöçıİĞÜŞÖÇ-]+)',
  );

  var last = 0;
  for (final match in pattern.allMatches(input)) {
    if (match.start > last) {
      tokens.add(RichToken(RichTokenType.text, input.substring(last, match.start)));
    }
    if (match.group(2) != null) {
      final lang = match.group(1)?.trim();
      tokens.add(RichToken(
        RichTokenType.codeBlock,
        match.group(2)!.trimRight(),
        language: (lang != null && lang.isNotEmpty) ? lang : null,
      ));
    } else if (match.group(3) != null) {
      tokens.add(RichToken(RichTokenType.spoiler, match.group(3)!));
    } else if (match.group(4) != null) {
      tokens.add(RichToken(RichTokenType.inlineCode, match.group(4)!));
    } else if (match.group(5) != null) {
      tokens.add(RichToken(RichTokenType.mention, match.group(5)!));
    } else if (match.group(6) != null) {
      tokens.add(RichToken(RichTokenType.channel, match.group(6)!));
    }
    last = match.end;
  }

  if (last < input.length) {
    tokens.add(RichToken(RichTokenType.text, input.substring(last)));
  }
  return tokens;
}
