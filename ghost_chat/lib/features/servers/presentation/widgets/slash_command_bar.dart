import 'package:flutter/material.dart';

import '../../../../core/chat/slash_commands.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';

/// Mesaj kutusunda `/` yazıldığında Slash Komut önerilerini gösterir.
class SlashCommandBar extends StatelessWidget {
  final TextEditingController controller;

  const SlashCommandBar({
    super.key,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final text = value.text;
        if (!SlashCommands.isCommand(text) || text.contains(' ')) {
          return const SizedBox.shrink();
        }
        final matches = SlashCommands.suggest(text);
        if (matches.isEmpty) return const SizedBox.shrink();

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final spec in matches.take(5))
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    final insert = '${spec.name} ';
                    controller.value = TextEditingValue(
                      text: insert,
                      selection: TextSelection.collapsed(offset: insert.length),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 6),
                    child: Row(
                      children: [
                        Text(
                          spec.usage,
                          style: TextStyle(
                            color: AppColors.accent,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            spec.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
