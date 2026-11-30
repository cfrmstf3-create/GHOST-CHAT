import 'dart:math';

class SlashCommandSpec {
  final String name;
  final String usage;
  final String description;

  const SlashCommandSpec({
    required this.name,
    required this.usage,
    required this.description,
  });
}

class SlashCommandResult {
  /// Kanala gönderilecek metin (null ise mesaj gönderilmez).
  final String? messageText;

  /// Kullanıcıya gösterilecek yerel bildirim / bilgi metni.
  final String? toastText;

  /// Anket açılacaksa: (soru, seçenekler).
  final (String, List<String>)? poll;

  /// Buharlaşan oda açılacaksa: dakika cinsinden süre.
  final int? openBurnerMinutes;

  const SlashCommandResult({
    this.messageText,
    this.toastText,
    this.poll,
    this.openBurnerMinutes,
  });
}

/// Discord tarzı yerleşik Slash Komut (`/`) yorumlayıcısı.
class SlashCommands {
  static const List<SlashCommandSpec> all = [
    SlashCommandSpec(
      name: '/zar',
      usage: '/zar [yüz]',
      description: 'Rastgele zar atar (varsayılan 6 yüzlü)',
    ),
    SlashCommandSpec(
      name: '/yazıtura',
      usage: '/yazıtura',
      description: 'Yazı mı tura mı atar',
    ),
    SlashCommandSpec(
      name: '/şifre',
      usage: '/şifre [uzunluk]',
      description: 'Kriptografik güçlü rastgele şifre üretir (yalnızca sana görünür)',
    ),
    SlashCommandSpec(
      name: '/anket',
      usage: '/anket Soru | Seçenek 1 | Seçenek 2',
      description: 'Kanalda hızlı oylanabilir anket açar',
    ),
    SlashCommandSpec(
      name: '/oda',
      usage: '/oda [dakika]',
      description: 'Süreli kendi kendini imha eden Buharlaşan Oda açar',
    ),
    SlashCommandSpec(
      name: '/zaman',
      usage: '/zaman',
      description: 'Anlık yerel ve UTC zaman damgası paylaşır',
    ),
    SlashCommandSpec(
      name: '/yardım',
      usage: '/yardım',
      description: 'Tüm slash komutlarını listeler',
    ),
  ];

  static bool isCommand(String input) => input.trimLeft().startsWith('/');

  static List<SlashCommandSpec> suggest(String input) {
    final trimmed = input.trimLeft().toLowerCase();
    if (!trimmed.startsWith('/')) return const [];
    final cmdPart = trimmed.split(RegExp(r'\s+')).first;
    return all
        .where((c) => c.name.toLowerCase().startsWith(cmdPart))
        .toList();
  }

  static SlashCommandResult? execute(String rawInput, {Random? random}) {
    final trimmed = rawInput.trim();
    if (!trimmed.startsWith('/')) return null;

    final rng = random ?? Random.secure();
    final parts = trimmed.split(RegExp(r'\s+'));
    final cmd = parts.first.toLowerCase();
    final rest = trimmed.substring(parts.first.length).trim();

    switch (cmd) {
      case '/zar':
      case '/roll':
        final sides = (int.tryParse(rest) ?? 6).clamp(2, 1000);
        final rolled = rng.nextInt(sides) + 1;
        return SlashCommandResult(
          messageText: '🎲 **Zar (1–$sides):** `$rolled`',
        );

      case '/yazıtura':
      case '/yazitura':
      case '/coin':
        final heads = rng.nextBool();
        return SlashCommandResult(
          messageText: '🪙 **Yazı-Tura:** `${heads ? 'Yazı' : 'Tura'}`',
        );

      case '/şifre':
      case '/sifre':
      case '/pass':
        final len = (int.tryParse(rest) ?? 16).clamp(8, 48);
        const chars =
            'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%&*-_';
        final pwd = List.generate(len, (_) => chars[rng.nextInt(chars.length)])
            .join();
        return SlashCommandResult(
          toastText: '🔐 Güçlü şifre ($len karakter): $pwd',
        );

      case '/anket':
      case '/poll':
        final chunks = rest
            .split('|')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (chunks.length < 3) {
          return const SlashCommandResult(
            toastText: 'Kullanım: /anket Soru | Seçenek 1 | Seçenek 2',
          );
        }
        return SlashCommandResult(
          poll: (chunks.first, chunks.sublist(1)),
        );

      case '/oda':
      case '/burner':
        final mins = (int.tryParse(rest) ?? 60).clamp(5, 360);
        return SlashCommandResult(openBurnerMinutes: mins);

      case '/zaman':
      case '/time':
        final now = DateTime.now();
        final utc = now.toUtc();
        String pad(int n) => n.toString().padLeft(2, '0');
        final localStr =
            '${pad(now.day)}.${pad(now.month)}.${now.year} ${pad(now.hour)}:${pad(now.minute)}';
        final utcStr = '${pad(utc.hour)}:${pad(utc.minute)} UTC';
        return SlashCommandResult(
          messageText: '🕒 **Zaman Damgası:** `$localStr` (`$utcStr`)',
        );

      case '/yardım':
      case '/yardim':
      case '/help':
        final list = all.map((c) => '${c.usage} — ${c.description}').join('\n');
        return SlashCommandResult(toastText: list);

      default:
        return SlashCommandResult(
          toastText: 'Bilinmeyen komut: $cmd (/yardım yazarak listeyi gör)',
        );
    }
  }
}
