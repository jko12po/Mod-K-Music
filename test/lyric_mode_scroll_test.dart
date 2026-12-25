import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/controllers/auth_controller.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/performance_settings.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:kgka_music_hl/ui/pages/player_page.dart';
import 'package:kgka_music_hl/ui/widgets/slanted_lyric_view.dart';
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

  testWidgets('斜排歌词跟随播放进度', (tester) async {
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
    await PerformanceSettings.instance.setLyricMode(1);

    final song = Song(
      id: 'song-lyric',
      hash: 'hash-lyric',
      title: 'Lyric Track',
      artist: 'Artist',
    );
    final lyrics = List.generate(
      8,
      (i) => LyricLine(
        time: Duration(seconds: i * 10),
        text: 'Original line $i',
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
    player.setPosition(const Duration(seconds: 22));

    // Move to the lyrics page.
    await tester.drag(find.byType(PageView), const Offset(-365, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final view = tester.widget<SlantedLyricView>(find.byType(SlantedLyricView));
    expect(find.byType(SlantedLyricView), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 120));
    expect(view.activeIndex, 2);
    final scrollFinder = find.descendant(
      of: find.byType(SlantedLyricView),
      matching: find.byType(Scrollable),
    );
    final before = tester.state<ScrollableState>(scrollFinder).position.pixels;

    player.setPosition(const Duration(seconds: 54));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(
      tester.widget<SlantedLyricView>(find.byType(SlantedLyricView)).activeIndex,
      5,
    );
    final after = tester.state<ScrollableState>(scrollFinder).position.pixels;
    expect(after, greaterThan(before));
    await PerformanceSettings.instance.setLyricMode(0);
  });
}
