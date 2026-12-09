import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/chat/decision_card.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/widgets/owned_controllers.dart';

class DecisionCardView extends StatelessWidget {
  final DecisionCard card;
  final Map<String, String> votes;
  final String myUid;
  final bool pinned;
  final ValueChanged<int> onVote;

  const DecisionCardView({
    super.key,
    required this.card,
    required this.votes,
    required this.myUid,
    required this.onVote,
    this.pinned = false,
  });

  @override
  Widget build(BuildContext context) {
    final counts = DecisionCard.tally(votes, card.options.length);
    final total = counts.fold<int>(0, (sum, n) => sum + n);
    final mine = DecisionCard.voteIndex(votes[myUid] ?? '');
    final joined = card.isSplit ? (counts.isEmpty ? 0 : counts.first) : 0;
    final share = joined > 0 ? card.amount / joined : card.amount;

    return Container(
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 320),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                card.isSplit
                    ? Icons.payments_rounded
                    : card.isMeetup
                        ? Icons.event_rounded
                        : Icons.how_to_vote_rounded,
                size: 16,
                color: AppColors.accent,
              ),
              const SizedBox(width: 6),
              Text(
                card.kindLabel,
                style: TextStyle(
                  color: AppColors.accent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (pinned) ...[
                const Spacer(),
                Icon(Icons.push_pin_rounded, size: 14, color: AppColors.accent),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            card.title.isEmpty ? card.kindLabel : card.title,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (card.isSplit && card.amount > 0) ...[
            const SizedBox(height: 4),
            Text(
              joined > 0
                  ? 'Toplam ${card.amount.toStringAsFixed(0)} · kişi başı ${share.toStringAsFixed(0)}'
                  : 'Toplam ${card.amount.toStringAsFixed(0)}',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
          const SizedBox(height: 8),
          for (var i = 0; i < card.options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _OptionBar(
                label: card.options[i],
                count: counts[i],
                total: total,
                selected: mine == i,
                onTap: () => onVote(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _OptionBar extends StatelessWidget {
  final String label;
  final int count;
  final int total;
  final bool selected;
  final VoidCallback onTap;

  const _OptionBar({
    required this.label,
    required this.count,
    required this.total,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fraction = total == 0 ? 0.0 : count / total;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: selected
                    ? AppColors.accent
                    : AppColors.border,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Stack(
              children: [
                FractionallySizedBox(
                  widthFactor: fraction.clamp(0.0, 1.0),
                  child: Container(
                    height: 36,
                    color: AppColors.accent.withValues(alpha: selected ? 0.55 : 0.28),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.textPrimary, fontSize: 13),
                        ),
                      ),
                      Text(
                        '$count',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<String?> showDecisionCardSheet(BuildContext context) {
  final titleCtrl = TextEditingController();
  final optionCtrls = [
    TextEditingController(),
    TextEditingController(),
  ];
  final amountCtrl = TextEditingController();
  final controllers = <TextEditingController>[
    titleCtrl,
    amountCtrl,
    ...optionCtrls,
  ];
  var kind = 'poll';

  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) {
      return OwnedControllers(
        controllers: controllers,
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 14,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom + 16,
          ),
          child: StatefulBuilder(
            builder: (ctx, setLocal) {
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Karar kartı',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('Oylama'),
                          selected: kind == 'poll',
                          onSelected: (_) => setLocal(() => kind = 'poll'),
                        ),
                        ChoiceChip(
                          label: const Text('Buluşma'),
                          selected: kind == 'meetup',
                          onSelected: (_) => setLocal(() {
                            kind = 'meetup';
                            if (optionCtrls[0].text.isEmpty) {
                              optionCtrls[0].text = 'Yarın 19:00';
                              optionCtrls[1].text = 'Yarın 21:00';
                            }
                          }),
                        ),
                        ChoiceChip(
                          label: const Text('Hesap'),
                          selected: kind == 'split',
                          onSelected: (_) => setLocal(() => kind = 'split'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleCtrl,
                      maxLength: 80,
                      decoration: InputDecoration(
                        labelText: kind == 'meetup'
                            ? 'Nerede buluşalım?'
                            : kind == 'split'
                                ? 'Ne bölüşülecek?'
                                : 'Soru',
                      ),
                    ),
                    if (kind == 'split')
                      TextField(
                        controller: amountCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                        ],
                        decoration: const InputDecoration(labelText: 'Toplam tutar'),
                      ),
                    if (kind != 'split')
                      for (var i = 0; i < optionCtrls.length; i++)
                        TextField(
                          controller: optionCtrls[i],
                          maxLength: 40,
                          decoration: InputDecoration(labelText: 'Seçenek ${i + 1}'),
                        ),
                    if (kind != 'split' && optionCtrls.length < 4)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () {
                            final extra = TextEditingController();
                            controllers.add(extra);
                            setLocal(() => optionCtrls.add(extra));
                          },
                          child: const Text('Seçenek ekle'),
                        ),
                      ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () {
                        final title = titleCtrl.text.trim();
                        if (title.isEmpty) return;
                        final List<String> options;
                        var amount = 0.0;
                        if (kind == 'split') {
                          options = const ['Varım', 'Yokum'];
                          amount = double.tryParse(amountCtrl.text.trim()) ?? 0;
                        } else {
                          options = optionCtrls
                              .map((c) => c.text.trim())
                              .where((t) => t.isNotEmpty)
                              .toList();
                          if (options.length < 2) return;
                        }
                        final card = DecisionCard(
                          kind: kind,
                          title: title,
                          options: options,
                          amount: amount,
                        );
                        Navigator.pop(ctx, card.encode());
                      },
                      child: const Text('Sohbete gönder'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
    },
  );
}

void voteOnDirectCard(String otherUid, String messageId, int option) {
  AppDataService.instance.toggleDirectMessageReaction(
    otherUid,
    messageId,
    DecisionCard.voteToken(option),
  );
}

void voteOnChannelCard(String channelId, String messageId, int option) {
  AppDataService.instance.toggleChannelReaction(
    channelId,
    messageId,
    DecisionCard.voteToken(option),
  );
}
