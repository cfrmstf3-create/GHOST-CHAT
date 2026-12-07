import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/services/bot_api_service.dart';
import 'package:ghost_chat/core/services/gif_picker_service.dart';
import 'package:ghost_chat/core/services/process_presence_service.dart';
import 'package:ghost_chat/core/services/server_governance_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('ServerGovernanceService handles timeout, nickname, overrides, templates & insights', () async {
    final gov = ServerGovernanceService.instance;
    await gov.timeoutMember('s1', 'u2', const Duration(minutes: 5));
    expect(gov.isTimedOut('s1', 'u2'), isTrue);
    await gov.clearTimeout('s1', 'u2');
    expect(gov.isTimedOut('s1', 'u2'), isFalse);

    await gov.setNickname('s1', 'u2', 'Kaptan');
    expect(gov.nicknameOf('s1', 'u2'), 'Kaptan');

    await gov.setChannelOverride(
      'ch1',
      'Üye',
      const ChannelPermissionOverride(canSend: false, canAttach: true),
    );
    expect(gov.overrideFor('ch1', 'Üye').canSend, isFalse);

    final code = ServerGovernanceService.exportTemplate(
      serverName: 'Test Klan',
      channels: [
        {'name': 'genel', 'type': 'text'},
        {'name': 'ses', 'type': 'voice'},
      ],
    );
    final parsed = ServerGovernanceService.importTemplate(code);
    expect(parsed?['name'], 'Test Klan');
    expect((parsed?['channels'] as List).length, 2);

    final insights = ServerGovernanceService.computeInsights([
      (channelId: 'c1', senderUid: 'u1'),
      (channelId: 'c1', senderUid: 'u2'),
      (channelId: 'c2', senderUid: 'u1'),
    ]);
    expect(insights.totalMessages, 3);
    expect(insights.uniqueAuthors, 2);
    expect(insights.mostActiveChannelId, 'c1');
  });

  test('GifPickerService searches built-in catalog offline', () async {
    final res = await GifPickerService.search('gg');
    expect(res, isNotEmpty);
    expect(res.first.url, startsWith('https://'));
  });

  test('ProcessPresenceService detects known games and apps', () {
    final hit = ProcessPresenceService.matchProcessList('systemd\nspotify\nbash');
    expect(hit?.name, 'Spotify');
    expect(hit?.activity, 'Dinliyor');
  });

  test('BotApiService generates token and matches auto-reply triggers', () async {
    final bot = await BotApiService.instance.createBot(
      serverId: 's1',
      name: 'ModBot',
      triggerPrefix: '!kurallar',
      autoReply: 'Saygılı ol!',
    );
    expect(bot.token.startsWith('ghbot_'), isTrue);
    final hit = BotApiService.instance.matchAutoReply('s1', '!kurallar lütfen');
    expect(hit?.botName, 'ModBot');
    expect(hit?.reply, 'Saygılı ol!');
    await BotApiService.instance.deleteBot(bot.id);
  });
}
