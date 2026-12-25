import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/controllers/auth_controller.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:kgka_music_hl/ui/pages/player_page.dart';
import 'package:kgka_music_hl/ui/widgets/blurred_lyric_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestPlayer extends PlayerController {
  _TestPlayer(MusicApi api) : super(api, MusicAudioHandler());

  void setTrack(Song song) {
    currentSong = song;
    notifyListeners();
  }

  void setPlaying(bool value) {
    isPlaying = value;
    notifyListeners();
  }

  void setPosition(Duration value) {
    position = value;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channels = [
    'com.ryanheise.just_audio.methods',
    'com.ryanheise.audio_service.client.methods',
    'com.ryanheise.audio_service.handler.methods',
    'kgka_music_hl/audio_effects',
    'kgka_music_hl/super_lyric',
    'kgka_music_hl/bluetooth_lyrics',
    'kgka_music_hl/desktop_lyrics',
  ];

  testWidgets('歌词页自动跟随播放进度并显示译文切换', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in channels) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (name == 'com.ryanheise.just_audio.methods') {
          return call.method == 'init' ? {'id': 'lyric-test'} : {};
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(MethodChannel(name), null),
      );
    }
    final theme = ThemeController();
    final client = ApiClient();
    final api = MusicApi(client);
    final auth = AuthController(api, CacheService());
    final player = _TestPlayer(api);
    addTearDown(() {
      player.dispose();
      auth.dispose();
      client.close();
      theme.dispose();
    });
    await player.settingsRestored;

    final song = Song(
      id: 'song-lyric',
      hash: 'hash-lyric',
      title: 'Lyric Track',
      artist: 'Artist',
    );
    final lyrics = List.generate(
      20,
      (i) => LyricLine(
        time: Duration(seconds: i * 5),
        // Chinese main lyrics with a translation: availability must not depend
        // on language detection; every translated line must be usable.
        text: '原词第 $i 句',
        translation: '译文 $i',
      ),
    );
    player.queue = [song];
    player.lyrics = lyrics;
    player.setTrack(song);

    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: PlayerPage(player: player, auth: auth)),
    );
    await tester.pumpAndSettle();

    // Start playback while on the cover page: the lyric page is mounted but
    // not visible yet. This reproduces the real swipe-to-lyrics flow.
    player.setPlaying(true);
    player.setPosition(const Duration(seconds: 62));

    // Move to the lyrics page.
    await tester.drag(find.byType(PageView), const Offset(-365, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BlurredLyricView), findsOneWidget);

    // Entering the lyric page at 01:02 must immediately highlight and scroll
    // to line 12 without waiting for the next manual swipe.
    await tester.pump(const Duration(milliseconds: 120));
    final controller = tester
        .widget<BlurredLyricView>(find.byType(BlurredLyricView))
        .controller;
    expect(controller.activeIndexNotifiter.value, 12);
    final viewState = tester.state(find.byType(BlurredLyricView)) as dynamic;
    final scrollAtLine2 = viewState.scrollYNotifier.value as double;

    // Advance to the next lines; active line must follow.
    player.setPosition(const Duration(seconds: 82));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(controller.activeIndexNotifiter.value, 16);
    final scrollAtLine3 = viewState.scrollYNotifier.value as double;
    expect(scrollAtLine3, greaterThan(scrollAtLine2));

    player.setPosition(const Duration(seconds: 97));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(controller.activeIndexNotifiter.value, 19);
    final scrollAtLine5 = viewState.scrollYNotifier.value as double;
    expect(scrollAtLine5, greaterThan(scrollAtLine3));

    // 默认应只显示原文（不显示译文）。
    expect(controller.lyricNotifier.value!.lines[19].translation, isNull);

    // 点开“译”后，应显示译文。
    await tester.tap(find.byTooltip('译'));
    await tester.pump();
    for (final line in controller.lyricNotifier.value!.lines) {
      expect(line.translation, isNotNull);
      expect(line.translation, isNotEmpty);
    }
    expect(controller.lyricNotifier.value!.lines[19].translation, '译文 19');
  });
}
