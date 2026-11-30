import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Mesaj kutusunda `@` veya `#` yazıldığında otomatik tamamlama önerileri sunar.
class MentionSuggestBar extends StatelessWidget {
  final TextEditingController controller;
  final GhostServer server;

  const MentionSuggestBar({
    super.key,
    required this.controller,
    required this.server,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final match = _extractTrigger(value.text, value.selection.baseOffset);
        if (match == null) return const SizedBox.shrink();

        final items = match.trigger == '@'
            ? _memberMatches(match.query)
            : _channelMatches(match.query);
        if (items.isEmpty) return const SizedBox.shrink();

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in items.take(8))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      backgroundColor: AppColors.surfaceAlt,
                      side: BorderSide(color: AppColors.border),
                      label: Text(
                        item,
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () => _insert(match, item),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<String> _memberMatches(String query) {
    final q = query.toLowerCase();
    final results = <String>[];
    if ('everyone'.startsWith(q) || q.isEmpty) results.add('@everyone');
    for (final user in AppDataService.instance.allUsers) {
      final name = user.username.trim();
      if (name.isEmpty) continue;
      if (q.isEmpty || name.toLowerCase().contains(q)) {
        final tag = '@$name';
        if (!results.contains(tag)) results.add(tag);
      }
    }
    return results;
  }

  List<String> _channelMatches(String query) {
    final q = query.toLowerCase();
    return AppDataService.instance
        .getChannels(server.id)
        .where((c) => q.isEmpty || c.name.toLowerCase().contains(q))
        .map((c) => '#${c.name}')
        .toList();
  }

  void _insert(_TriggerMatch match, String replacement) {
    final text = controller.text;
    final before = text.substring(0, match.start);
    final after = text.substring(match.end);
    final nextText = '$before$replacement $after';
    final cursor = before.length + replacement.length + 1;
    controller.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }
}

class _TriggerMatch {
  final String trigger;
  final String query;
  final int start;
  final int end;
  const _TriggerMatch(this.trigger, this.query, this.start, this.end);
}

_TriggerMatch? _extractTrigger(String text, int cursor) {
  final end = (cursor < 0 || cursor > text.length) ? text.length : cursor;
  final prefix = text.substring(0, end);
  final match = RegExp(r'(?:^|\s)([@#])([^\s@#]*)$').firstMatch(prefix);
  if (match == null) return null;
  final trigger = match.group(1)!;
  final query = match.group(2) ?? '';
  final start = end - query.length - 1;
  return _TriggerMatch(trigger, query, start, end);
}
