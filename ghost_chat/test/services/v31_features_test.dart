import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/chat/message_search_filter.dart';
import 'package:ghost_chat/core/services/channel_mute_service.dart';
import 'package:ghost_chat/core/services/group_dm_service.dart';
import 'package:ghost_chat/core/services/scheduled_event_service.dart';
import 'package:ghost_chat/core/services/server_folder_service.dart';
import 'package:ghost_chat/core/services/voice_fx_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('GroupDmService creates group up to 10 members and sends messages', () async {
    final g = await GroupDmService.instance.createGroup(
      name: 'Oyun Ekibi',
      memberUids: ['u1', 'u2', 'u3'],
    );
    expect(g.voiceChannelId, 'gdm_${g.id}');
    expect(g.memberUids.length, 3);
    final ok = await GroupDmService.instance.sendMessage(
      groupId: g.id,
      senderUid: 'u1',
      senderName: 'ali',
      text: 'hazır mısınız?',
    );
    expect(ok, isTrue);
    await GroupDmService.instance.deleteGroup(g.id);
  });

  test('ServerFolderService creates, toggles servers and collapses folder', () async {
    final f = await ServerFolderService.instance.createFolder(name: 'Oyun');
    await ServerFolderService.instance.toggleServerInFolder(f.id, 'srv_1');
    expect(f.serverIds.contains('srv_1'), isTrue);
    await ServerFolderService.instance.toggleCollapsed(f.id);
    expect(f.collapsed, isTrue);
    await ServerFolderService.instance.deleteFolder(f.id);
  });

  test('ScheduledEventService schedules and toggles interested users', () async {
    final ev = await ScheduledEventService.instance.createEvent(
      serverId: 'srv_1',
      title: 'Turnuva',
      startsAt: DateTime.now().add(const Duration(hours: 3)),
      creatorUid: 'u1',
    );
    expect(ev.interestedUids, contains('u1'));
    await ScheduledEventService.instance.toggleInterested(ev.id, 'u2');
    expect(ev.interestedUids, contains('u2'));
    await ScheduledEventService.instance.deleteEvent(ev.id);
  });

  test('MessageSearchFilter parses from:, has:image, has:link and mentions', () {
    final q = MessageSearchFilter.parse('from:ali has:image selam');
    expect(q.fromUser, 'ali');
    expect(q.hasImage, isTrue);
    expect(q.freeText, 'selam');
    expect(
      MessageSearchFilter.matches(
        query: q,
        senderUsername: 'ali',
        text: 'selam ![foto](https://x/a.png)',
        timestamp: DateTime.now(),
      ),
      isTrue,
    );
    expect(MessageSearchFilter.mentionsUser('merhaba @ali', 'ali'), isTrue);
    expect(MessageSearchFilter.mentionsUser('duyuru @everyone', 'veli'), isTrue);
  });

  test('ChannelMuteService supports timed and permanent mute', () async {
    await ChannelMuteService.instance.mute('ch_1', duration: const Duration(minutes: 15));
    expect(ChannelMuteService.instance.isMuted('ch_1'), isTrue);
    await ChannelMuteService.instance.unmute('ch_1');
    expect(ChannelMuteService.instance.isMuted('ch_1'), isFalse);
  });

  test('VoiceFxService manages noise suppression, presets, funny sounds and SFU capacity', () {
    final fx = VoiceFxService.instance;
    fx.setNoiseSuppression(true);
    expect(fx.buildAudioConstraints()['noiseSuppression'], isTrue);
    fx.setVoicePreset(VoiceEffectPreset.chipmunk);
    expect(fx.preset, VoiceEffectPreset.chipmunk);
    expect(VoiceFxService.funnySounds.length, greaterThanOrEqualTo(8));
    expect(fx.sfuServerUrl, contains('livekit.cloud'));
    expect(fx.effectiveRoomCapacity, 500);
    fx.configureSfuUrl('');
    expect(fx.effectiveRoomCapacity, 20);
    fx.configureSfuUrl('wss://ghost-chat-9ek9qk4e.livekit.cloud');
    expect(fx.effectiveRoomCapacity, 500);
  });
}
