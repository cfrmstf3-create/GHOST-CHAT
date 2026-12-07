import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_chat/core/security/e2ee_service.dart';

void main() {
  final x25519 = X25519();

  tearDown(() {
    E2EEService.instance.reset();
  });

  group('E2EEService', () {
    test(
        'encrypts and decrypts DM between Alice and Bob with X25519 + AES-256-GCM',
        () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final alicePub = base64Encode((await aliceKp.extractPublicKey()).bytes);
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);

      final directory = {'alice': alicePub, 'bob': bobPub};

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (uid) async => directory[uid],
      );

      final cipher =
          await E2EEService.instance.encryptFor('bob', 'Merhaba gizli mesaj!');
      expect(E2EEService.isEncrypted(cipher), isTrue);
      expect(cipher.contains('Merhaba'), isFalse);

      // Switch to Bob's identity and decrypt
      await E2EEService.instance.initForTesting(
        uid: 'bob',
        keyPair: bobKp,
        peerKeyFetcher: (uid) async => directory[uid],
      );

      final clear = await E2EEService.instance.decrypt(
        cipher,
        senderUid: 'alice',
        receiverUid: 'bob',
      );
      expect(clear, 'Merhaba gizli mesaj!');
    });

    test('rejects tampered AAD (sender/receiver swap)', () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final alicePub = base64Encode((await aliceKp.extractPublicKey()).bytes);
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);
      final directory = {'alice': alicePub, 'bob': bobPub};

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (uid) async => directory[uid],
      );
      final cipher = await E2EEService.instance.encryptFor('bob', 'Gizli');

      await E2EEService.instance.initForTesting(
        uid: 'bob',
        keyPair: bobKp,
        peerKeyFetcher: (uid) async => directory[uid],
      );

      // Attempt decrypt with forged senderUid
      final tampered = await E2EEService.instance.decrypt(
        cipher,
        senderUid: 'mallory',
        receiverUid: 'bob',
      );
      expect(tampered, contains('doğrulanamadı'));
    });

    test(
        'prevents silent downgrade to plaintext by default and throws E2EEKeyMissingException',
        () async {
      final aliceKp = await x25519.newKeyPair();
      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (_) async => null,
      );

      await expectLater(
        () => E2EEService.instance.encryptFor('bob', 'Hassas metin'),
        throwsA(allOf(isA<E2EEKeyMissingException>(), isA<E2EEException>())),
      );
      await expectLater(
        () => E2EEService.instance.deriveCallKey(callId: 'c1', peerUid: 'bob'),
        throwsA(allOf(isA<E2EEKeyMissingException>(), isA<E2EEException>())),
      );
    });

    test(
        'TOFU detects peer key change with E2EETofuException and blocks until explicit acceptKeyChange',
        () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp1 = await x25519.newKeyPair();
      final bobKp2 = await x25519.newKeyPair();
      String? currentBobPub =
          base64Encode((await bobKp1.extractPublicKey()).bytes);

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (_) async => currentBobPub,
      );

      // First message pins bobKp1
      final first = await E2EEService.instance.encryptFor('bob', 'Ilk mesaj');
      expect(E2EEService.isEncrypted(first), isTrue);

      // Rotate Bob's key and expire peer cache
      currentBobPub = base64Encode((await bobKp2.extractPublicKey()).bytes);
      E2EEService.instance.expirePeerKeyCacheForTesting('bob');

      await expectLater(
        () => E2EEService.instance.encryptFor('bob', 'Ikinci mesaj'),
        throwsA(allOf(isA<E2EETofuException>(), isA<E2EEException>())),
      );
      expect(E2EEService.instance.hasUnverifiedKeyChange('bob'), isTrue);

      // Explicit user approval unblocks encryption with the new key
      await E2EEService.instance.acceptKeyChange('bob');
      expect(E2EEService.instance.hasUnverifiedKeyChange('bob'), isFalse);
      final afterAccept =
          await E2EEService.instance.encryptFor('bob', 'Onayli mesaj');
      expect(E2EEService.isEncrypted(afterAccept), isTrue);

      // Disappearing previously-pinned key blocks sending and keeps the pin.
      currentBobPub = null;
      E2EEService.instance.expirePeerKeyCacheForTesting('bob');
      await expectLater(
        () => E2EEService.instance.encryptFor('bob', 'Downgrade testi'),
        throwsA(
          allOf(
            isA<E2EETofuException>(),
            isA<E2EEException>(),
            predicate<E2EETofuException>(
              (e) => e.message.contains('silinmedi'),
              'pinned key is kept and the user is told the server key is missing',
            ),
          ),
        ),
      );
      await expectLater(
        () => E2EEService.instance.encryptFor('bob', 'Pin duruyor'),
        throwsA(isA<E2EETofuException>()),
      );
    });

    test(
        'wraps malformed base64 and wrong-length peer public keys in E2EEException without pinning',
        () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final validBobPub = base64Encode((await bobKp.extractPublicKey()).bytes);
      String? currentBobPub = '!!!not-valid-base64!!!';

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (_) async => currentBobPub,
      );

      // Invalid base64 throws E2EEException (not raw FormatException)
      await expectLater(
        () => E2EEService.instance.encryptFor('bob', 'Test'),
        throwsA(isA<E2EEException>()),
      );

      // Wrong key length (3 bytes instead of 32) throws E2EEException (not raw ArgumentError)
      currentBobPub = base64Encode([1, 2, 3]);
      await expectLater(
        () => E2EEService.instance.encryptFor('bob', 'Test'),
        throwsA(isA<E2EEException>()),
      );

      // Malformed keys were never pinned, so a valid key succeeds cleanly
      currentBobPub = validBobPub;
      final cipher =
          await E2EEService.instance.encryptFor('bob', 'Gecerli mesaj');
      expect(E2EEService.isEncrypted(cipher), isTrue);
    });

    test(
        'deriveCallKey derives identical 32-byte ECDH key for both peers and differs per callId',
        () async {
      final aliceKp = await x25519.newKeyPair();
      final bobKp = await x25519.newKeyPair();
      final alicePub = base64Encode((await aliceKp.extractPublicKey()).bytes);
      final bobPub = base64Encode((await bobKp.extractPublicKey()).bytes);
      final directory = {'alice': alicePub, 'bob': bobPub};

      await E2EEService.instance.initForTesting(
        uid: 'alice',
        keyPair: aliceKp,
        peerKeyFetcher: (uid) async => directory[uid],
      );
      final aliceCall1 = await E2EEService.instance.deriveCallKey(
        callId: 'call_123',
        peerUid: 'bob',
      );
      final aliceCall2 = await E2EEService.instance.deriveCallKey(
        callId: 'call_456',
        peerUid: 'bob',
      );
      final aliceSafety = await E2EEService.instance.safetyNumber('bob');

      await E2EEService.instance.initForTesting(
        uid: 'bob',
        keyPair: bobKp,
        peerKeyFetcher: (uid) async => directory[uid],
      );
      final bobCall1 = await E2EEService.instance.deriveCallKey(
        callId: 'call_123',
        peerUid: 'alice',
      );
      final bobSafety = await E2EEService.instance.safetyNumber('alice');

      expect(aliceCall1.length, 32);
      expect(aliceCall1, equals(bobCall1));
      expect(aliceCall1, isNot(equals(aliceCall2)));
      expect(aliceSafety, isNotNull);
      expect(aliceSafety, equals(bobSafety));
    });

    test(
        'PBKDF2 + AES-256-GCM multi-device key backup roundtrip and wrong-passphrase rejection',
        () async {
      final kp = await x25519.newKeyPair();
      final seed = await kp.extractPrivateKeyBytes();

      final backup = await E2EEService.instance.encryptSeedWithPassphrase(
        seed,
        'GucluKurtarmaParolasi!2026',
      );
      expect(backup['cipherText'], isNotNull);

      final restoredSeed = await E2EEService.instance.decryptSeedWithPassphrase(
        backup,
        'GucluKurtarmaParolasi!2026',
      );
      expect(restoredSeed, equals(seed));

      expect(
        () => E2EEService.instance
            .decryptSeedWithPassphrase(backup, 'YanlisParola123'),
        throwsA(isA<E2EEException>()),
      );
    });
  });
}
