import 'dart:math';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';

class GhostHangoutSheet {
  static Future<String?> show(BuildContext context) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _GhostHangoutSheet(),
    );
  }
}

enum _HangoutMode { icebreakers, dilemmas, guessMe, decisionWheel }

class _PromptCard {
  final String emoji;
  final String titleTr;
  final String titleEn;
  final String promptTr;
  final String promptEn;

  const _PromptCard({
    required this.emoji,
    required this.titleTr,
    required this.titleEn,
    required this.promptTr,
    required this.promptEn,
  });

  String title(bool english) => english ? titleEn : titleTr;
  String prompt(bool english) => english ? promptEn : promptTr;
}

class _GhostHangoutSheet extends StatefulWidget {
  const _GhostHangoutSheet();

  @override
  State<_GhostHangoutSheet> createState() => _GhostHangoutSheetState();
}

class _GhostHangoutSheetState extends State<_GhostHangoutSheet> {
  static const _cards = <_HangoutMode, List<_PromptCard>>{
    _HangoutMode.icebreakers: [
      _PromptCard(
        emoji: '🌀',
        titleTr: 'Zaman yolculuğu',
        titleEn: 'Time travel',
        promptTr: 'Bir güne geri dönebilseydin hangi günü tekrar yaşardın?',
        promptEn: 'If you could relive one day, which day would you pick?',
      ),
      _PromptCard(
        emoji: '🍜',
        titleTr: 'Son yemek',
        titleEn: 'Last meal',
        promptTr: 'Ömrün boyunca tek bir yemeği seçmen gerekse ne seçerdin?',
        promptEn: 'If you could eat one dish forever, what would you choose?',
      ),
      _PromptCard(
        emoji: '🎬',
        titleTr: 'Film sahnesi',
        titleEn: 'Movie scene',
        promptTr: 'Hayatının şu anı bir film olsa adı ne olurdu?',
        promptEn:
            'If this moment in your life were a movie, what would it be called?',
      ),
      _PromptCard(
        emoji: '🪄',
        titleTr: 'Mini süper güç',
        titleEn: 'Tiny superpower',
        promptTr:
            'Çok havalı olmayan ama her gün işine yarayacak bir gücün olsa?',
        promptEn: 'What unglamorous superpower would make every day easier?',
      ),
      _PromptCard(
        emoji: '🎧',
        titleTr: 'Gizli marş',
        titleEn: 'Secret anthem',
        promptTr: 'Giriş müziğin olarak hangi şarkı çalmalı?',
        promptEn: 'What song should play whenever you make an entrance?',
      ),
      _PromptCard(
        emoji: '🌙',
        titleTr: 'Gece planı',
        titleEn: 'Night plan',
        promptTr: 'Şu an ışınlanabilsen bu geceyi nerede geçirmek isterdin?',
        promptEn:
            'If you could teleport anywhere right now, where would you spend tonight?',
      ),
      _PromptCard(
        emoji: '🧠',
        titleTr: 'Tuhaf yetenek',
        titleEn: 'Odd talent',
        promptTr:
            'İşe yaramaz ama etkileyici olduğunu düşündüğün yeteneğin ne?',
        promptEn: 'What is your most useless but impressive skill?',
      ),
      _PromptCard(
        emoji: '🧸',
        titleTr: 'Çocukluk efsanesi',
        titleEn: 'Childhood lore',
        promptTr: 'Çocukken gerçekten inandığın en komik şey neydi?',
        promptEn: 'What is the funniest thing you genuinely believed as a kid?',
      ),
    ],
    _HangoutMode.dilemmas: [
      _PromptCard(
        emoji: '🧭',
        titleTr: 'Plan mı sürpriz mi?',
        titleEn: 'Plan or surprise?',
        promptTr: '🅰️ Her şeyi önceden planlamak\n🅱️ Yola çıkıp bakmak',
        promptEn: '🅰️ Plan everything ahead\n🅱️ Just go and see what happens',
      ),
      _PromptCard(
        emoji: '🏝️',
        titleTr: 'Tatil modu',
        titleEn: 'Holiday mode',
        promptTr: '🅰️ Issız sahil\n🅱️ Kalabalık şehir',
        promptEn: '🅰️ A quiet beach\n🅱️ A busy city',
      ),
      _PromptCard(
        emoji: '🍕',
        titleTr: 'Ebedi menü',
        titleEn: 'Forever menu',
        promptTr: '🅰️ Bir daha pizza yok\n🅱️ Bir daha makarna yok',
        promptEn: '🅰️ Never eat pizza again\n🅱️ Never eat pasta again',
      ),
      _PromptCard(
        emoji: '⏰',
        titleTr: 'Zaman seçimi',
        titleEn: 'Time choice',
        promptTr: '🅰️ Her gün bir saat fazla\n🅱️ Her hafta üç gün tatil',
        promptEn: '🅰️ One extra hour every day\n🅱️ Three days off every week',
      ),
      _PromptCard(
        emoji: '📱',
        titleTr: 'Dijital mola',
        titleEn: 'Digital break',
        promptTr: '🅰️ Bir ay müziksiz\n🅱️ Bir ay filmsiz/dizisiz',
        promptEn:
            '🅰️ A month without music\n🅱️ A month without movies or shows',
      ),
      _PromptCard(
        emoji: '🐈',
        titleTr: 'Ev arkadaşı',
        titleEn: 'Roommate',
        promptTr: '🅰️ Konuşan bir kedi\n🅱️ Her şeyi bilen bir köpek',
        promptEn: '🅰️ A cat that talks\n🅱️ A dog that knows everything',
      ),
      _PromptCard(
        emoji: '🌮',
        titleTr: 'Yemek tartışması',
        titleEn: 'Food debate',
        promptTr: '🅰️ Ananaslı pizza\n🅱️ Patates kızartmalı dondurma',
        promptEn: '🅰️ Pineapple on pizza\n🅱️ Fries dipped in ice cream',
      ),
      _PromptCard(
        emoji: '🛸',
        titleTr: 'Kaçış planı',
        titleEn: 'Escape plan',
        promptTr: '🅰️ Uzayda bir hafta\n🅱️ Okyanusun altında bir hafta',
        promptEn: '🅰️ One week in space\n🅱️ One week under the ocean',
      ),
    ],
    _HangoutMode.guessMe: [
      _PromptCard(
        emoji: '🔮',
        titleTr: 'İlk izlenim',
        titleEn: 'First impression',
        promptTr:
            'Tahmin et: İlk tanıştığımızda benimle ilgili ne düşünmüştün?',
        promptEn: 'Guess: What was your first impression of me?',
      ),
      _PromptCard(
        emoji: '🎁',
        titleTr: 'Hediye tahmini',
        titleEn: 'Gift guess',
        promptTr: 'Tahmin et: Beni en çok hangi küçük şey mutlu eder?',
        promptEn: 'Guess: What small thing makes me happiest?',
      ),
      _PromptCard(
        emoji: '🧳',
        titleTr: 'Kaçış bileti',
        titleEn: 'Getaway',
        promptTr: 'Tahmin et: Şu an bilet alsam hangi şehre gitmek isterim?',
        promptEn: 'Guess: Which city would I visit if I booked a ticket now?',
      ),
      _PromptCard(
        emoji: '🍿',
        titleTr: 'Konfor filmi',
        titleEn: 'Comfort movie',
        promptTr: 'Tahmin et: Keyfim yokken açacağım film/dizi hangisi?',
        promptEn:
            'Guess: What show or movie do I watch when I need cheering up?',
      ),
      _PromptCard(
        emoji: '🎨',
        titleTr: 'Yeni hobi',
        titleEn: 'New hobby',
        promptTr: 'Tahmin et: Bir anda yeni bir hobiye başlasam bu ne olur?',
        promptEn: 'Guess: What hobby would I suddenly pick up?',
      ),
      _PromptCard(
        emoji: '☀️',
        titleTr: 'İdeal gün',
        titleEn: 'Perfect day',
        promptTr: 'Tahmin et: Benim için mükemmel bir pazar günü nasıl geçer?',
        promptEn: 'Guess: What does my perfect Sunday look like?',
      ),
      _PromptCard(
        emoji: '🛍️',
        titleTr: 'İlk alışveriş',
        titleEn: 'First purchase',
        promptTr: 'Tahmin et: Büyük ikramiye çıksa ilk alacağım şey ne?',
        promptEn:
            'Guess: What is the first thing I would buy after winning big?',
      ),
      _PromptCard(
        emoji: '💬',
        titleTr: 'Favori söz',
        titleEn: 'Favorite phrase',
        promptTr: 'Tahmin et: En sık kullandığım kelime veya cümle ne?',
        promptEn: 'Guess: What word or phrase do I say the most?',
      ),
    ],
  };

  final _choicesController = TextEditingController();
  final _random = Random();
  _HangoutMode _mode = _HangoutMode.icebreakers;
  int _cardOffset = 0;

  @override
  void dispose() {
    _choicesController.dispose();
    super.dispose();
  }

  void _prepareMessage(String message) => Navigator.of(context).pop(message);

  void _drawRandomCard() {
    final cards = _cards[_mode];
    if (cards == null || cards.isEmpty) return;
    setState(() => _cardOffset = _random.nextInt(cards.length));
  }

  void _spinChoice() {
    final english = AppL10n.instance.isEnglish;
    final choices = _choicesController.text
        .split(RegExp(r'[,;\n]'))
        .map((choice) => choice.trim())
        .where((choice) => choice.isNotEmpty)
        .toSet()
        .toList();
    if (choices.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppL10n.instance.tr(
            'En az iki seçenek yaz; virgülle ayırabilirsin.',
            'Add at least two choices, separated by commas.',
          )),
        ),
      );
      return;
    }
    if (choices.length > 12) choices.removeRange(12, choices.length);
    final winner = choices[_random.nextInt(choices.length)];
    _prepareMessage(english
        ? '🎯 **Let the wheel decide!**\n\nOur choices: ${choices.join(' · ')}\n\n✨ The pick: **$winner**'
        : '🎯 **Kararı çark versin!**\n\nSeçeneklerimiz: ${choices.join(' · ')}\n\n✨ Bugünün seçimi: **$winner**');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.instance;
    final english = l10n.isEnglish;
    final modeLabels = <_HangoutMode, (String, IconData)>{
      _HangoutMode.icebreakers: (
        l10n.tr('Sohbet aç', 'Break the ice'),
        Icons.chat_bubble_outline_rounded
      ),
      _HangoutMode.dilemmas: (
        l10n.tr('İkilem', 'This or that'),
        Icons.compare_arrows_rounded
      ),
      _HangoutMode.guessMe: (
        l10n.tr('Beni tanı', 'Guess me'),
        Icons.psychology_alt_outlined
      ),
      _HangoutMode.decisionWheel: (
        l10n.tr('Karar çarkı', 'Decision wheel'),
        Icons.casino_outlined
      ),
    };

    return SafeArea(
      top: false,
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .82),
          decoration: BoxDecoration(
            color: AppColors.surfaceColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            border: Border.all(color: AppColors.borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                      color: AppColors.hintText.withOpacity(.35),
                      borderRadius: BorderRadius.circular(4))),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 14, 14),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                          color: AppColors.accentSoft,
                          borderRadius: BorderRadius.circular(15)),
                      child: Icon(Icons.auto_awesome_rounded,
                          color: AppColors.accent),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l10n.tr('Hangout', 'Hangout'),
                                style: TextStyle(
                                    color: AppColors.primaryText,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800)),
                            const SizedBox(height: 3),
                            Text(
                                l10n.tr('Bir kart çekin, muhabbeti başlatın.',
                                    'Pick a card and get the conversation going.'),
                                style: TextStyle(
                                    color: AppColors.secondaryText,
                                    fontSize: 12.5)),
                          ]),
                    ),
                    IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.close_rounded,
                            color: AppColors.hintText)),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  for (final entry in modeLabels.entries) ...[
                    ChoiceChip(
                      avatar: Icon(entry.value.$2,
                          size: 16,
                          color: _mode == entry.key
                              ? AppColors.accent
                              : AppColors.secondaryText),
                      label: Text(entry.value.$1),
                      selected: _mode == entry.key,
                      onSelected: (_) => setState(() {
                        _mode = entry.key;
                        _cardOffset = 0;
                      }),
                    ),
                    const SizedBox(width: 7),
                  ],
                ]),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: _mode == _HangoutMode.decisionWheel
                    ? _buildDecisionWheel(l10n)
                    : _buildCards(l10n, english),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCards(AppL10n l10n, bool english) {
    final cards = _cards[_mode] ?? const <_PromptCard>[];
    final modeTitle = _mode == _HangoutMode.icebreakers
        ? l10n.tr('Sohbet açıcılar', 'Conversation starters')
        : _mode == _HangoutMode.dilemmas
            ? l10n.tr(
                'Tarafını seç, nedenini anlat', 'Pick a side and tell us why')
            : l10n.tr('Tahmin et, sonra cevabı açıkla',
                'Take a guess, then reveal the answer');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 16, 8),
          child: Row(children: [
            Expanded(
                child: Text(modeTitle,
                    style: TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600))),
            TextButton.icon(
                onPressed: _drawRandomCard,
                icon: const Icon(Icons.shuffle_rounded, size: 17),
                label: Text(l10n.tr('Rastgele çek', 'Surprise me'))),
          ]),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            itemCount: cards.length,
            separatorBuilder: (_, __) => const SizedBox(height: 9),
            itemBuilder: (context, index) {
              final card = cards[(_cardOffset + index) % cards.length];
              return Material(
                color: AppColors.cardColor,
                borderRadius: BorderRadius.circular(17),
                child: InkWell(
                  borderRadius: BorderRadius.circular(17),
                  onTap: () => _prepareMessage(
                      '${card.emoji} **${card.title(english)}**\n\n${card.prompt(english)}\n\n${_mode == _HangoutMode.dilemmas ? l10n.tr('Seçimini A veya B diye yaz 👇', 'Reply with A or B 👇') : l10n.tr('Cevabını bekliyorum 👀', 'Your turn 👀')}'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(15, 13, 13, 13),
                    child: Row(children: [
                      Text(card.emoji, style: const TextStyle(fontSize: 24)),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(card.title(english),
                                style: TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 5),
                            Text(card.prompt(english),
                                style: TextStyle(
                                    color: AppColors.primaryText,
                                    fontSize: 13.5,
                                    height: 1.4)),
                          ])),
                      const SizedBox(width: 8),
                      Icon(Icons.send_rounded,
                          size: 17, color: AppColors.accent),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDecisionWheel(AppL10n l10n) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
              color: AppColors.cardColor,
              borderRadius: BorderRadius.circular(18)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                l10n.tr('Ne yapacağınızı seçemiyor musunuz?',
                    'Can’t decide what to do?'),
                style: TextStyle(
                    color: AppColors.primaryText,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
                l10n.tr(
                    'Seçenekleri virgül, noktalı virgül veya alt alta yazın. Çark rastgele birini seçsin.',
                    'Add choices separated by commas, semicolons, or new lines. Let the wheel pick one.'),
                style: TextStyle(
                    color: AppColors.secondaryText,
                    fontSize: 12.5,
                    height: 1.4)),
            const SizedBox(height: 14),
            TextField(
              controller: _choicesController,
              minLines: 3,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(color: AppColors.primaryText, fontSize: 14),
              decoration: InputDecoration(
                hintText:
                    l10n.tr('Kahve, sinema, yürüyüş…', 'Coffee, movie, walk…'),
                hintStyle: TextStyle(color: AppColors.hintText),
                filled: true,
                fillColor: AppColors.surfaceColor,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: AppColors.borderColor)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: AppColors.borderColor)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        BorderSide(color: AppColors.accent, width: 1.4)),
              ),
            ),
            const SizedBox(height: 13),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _spinChoice,
                icon: const Icon(Icons.casino_rounded),
                label: Text(l10n.tr('Çarkı çevir ve sonucu gönder',
                    'Spin and share the result')),
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13))),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Icon(Icons.lock_outline_rounded, size: 15, color: AppColors.hintText),
          const SizedBox(width: 6),
          Expanded(
              child: Text(
                  l10n.tr(
                      'Seçenekler cihazında kalır; yalnızca seçilen sonuç mesaj taslağına eklenir.',
                      'Choices stay on this device; only the selected result is added to your draft.'),
                  style: TextStyle(color: AppColors.hintText, fontSize: 11.5))),
        ]),
      ],
    );
  }
}
