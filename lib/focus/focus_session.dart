// Edge+: Deep Focus. A timer, Do Not Disturb, the app pinned, and a rhythmic
// track to work to. Ending early takes a 30-second hold (ui2/screens/
// focus_screen.dart), so reaching for the phone costs something.
//
// The session lives here, not in the screen: the screen can be rebuilt or
// closed by an app relaunch, and the timer, the music and DND must still end
// together. FocusBridge.kt lifts DND at the end time on its own as well.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../sleep_audio/sleep_audio.dart';
import 'flow_beat.dart';

/// The suggested length. Attention research does not give one magic number:
/// sustained attention on a single task starts to slip after roughly 20 to 30
/// minutes (Pomodoro's 25), people who keep up high output work in blocks of
/// about 50 minutes (DeskTime's 52/17 log study), and the body's ultradian
/// rhythm caps a deep stretch at around 90 minutes. 50 sits in the middle:
/// long enough to get into flow, short of the 90-minute dip.
const kFocusSuggestedMinutes = 50;
const kFocusPresets = [25, 50, 90];

/// How long the exit button has to be held.
const kFocusHoldToExit = Duration(seconds: 30);

enum FocusMusic { beat, fluid, trip, none }

/// Live radio for focus. SomaFM is a listener-supported internet radio that
/// pays for its music licences; playing its public stream is the same as
/// tuning in on its site.
const kFocusStreams = {
  FocusMusic.fluid: 'https://ice1.somafm.com/fluid-128-mp3',
  FocusMusic.trip: 'https://ice1.somafm.com/thetrip-128-mp3',
};

class FocusSession extends ChangeNotifier {
  FocusSession._();
  static final instance = FocusSession._();

  static const _ch = MethodChannel('edgeplus/focus');
  static const _minutesKey = 'edge_plus_focus_minutes';
  static const _musicKey = 'edge_plus_focus_music';
  static const _pinKey = 'edge_plus_focus_pin';

  DateTime? end;
  Duration planned = Duration.zero;
  bool dnd = false;
  bool pinned = false;

  /// Set when the last session ran to its end, cleared by the next start.
  bool finished = false;
  Timer? _tick;

  bool get active => end != null;

  Duration get left {
    final e = end;
    if (e == null) return Duration.zero;
    final d = e.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  // ── settings ──────────────────────────────────────────────────────────────

  Future<({int minutes, FocusMusic music, bool pin})> lastSettings() async {
    try {
      final p = await SharedPreferences.getInstance();
      final m = p.getInt(_minutesKey) ?? kFocusSuggestedMinutes;
      final name = p.getString(_musicKey);
      return (
        minutes: m.clamp(5, 180),
        music: FocusMusic.values.firstWhere((v) => v.name == name,
            orElse: () => FocusMusic.beat),
        pin: p.getBool(_pinKey) ?? true,
      );
    } catch (_) {
      return (minutes: kFocusSuggestedMinutes, music: FocusMusic.beat, pin: true);
    }
  }

  /// Whether the user has given the app Do Not Disturb access.
  Future<bool> hasDndAccess() async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('status');
      return r?['dndAccess'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> openDndAccess() async {
    try {
      await _ch.invokeMethod<bool>('openDndAccess');
    } catch (_) {}
  }

  // ── session ───────────────────────────────────────────────────────────────

  Future<void> start(int minutes, FocusMusic music,
      {required bool pin, required String beatTitle}) async {
    planned = Duration(minutes: minutes);
    end = DateTime.now().add(planned);
    finished = false;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_minutesKey, minutes);
      await p.setString(_musicKey, music.name);
      await p.setBool(_pinKey, pin);
    } catch (_) {}
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('start', {
        'until': end!.millisecondsSinceEpoch,
        'pin': pin,
      });
      dnd = r?['dnd'] == true;
      pinned = r?['pinned'] == true;
    } catch (_) {
      dnd = false;
      pinned = false;
    }
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (left == Duration.zero) {
        unawaited(stop(completed: true));
      } else {
        notifyListeners();
      }
    });
    notifyListeners();
    await playMusic(music, beatTitle: beatTitle);
  }

  Future<void> playMusic(FocusMusic music, {required String beatTitle}) async {
    final audio = SleepAudio.instance;
    switch (music) {
      case FocusMusic.beat:
        await audio.playLoop(
            'focus:beat', beatTitle, 'Deep Focus · $kFlowBpm BPM', flowBeatFile);
      case FocusMusic.fluid:
        await audio.playStream(
            kFocusStreams[music]!, 'SomaFM Fluid', 'Deep Focus · Radio');
      case FocusMusic.trip:
        await audio.playStream(
            kFocusStreams[music]!, 'SomaFM The Trip', 'Deep Focus · Radio');
      case FocusMusic.none:
        if (_isFocusAudio(audio.now)) await audio.stop();
    }
  }

  static bool _isFocusAudio(NowPlaying? n) =>
      n != null && n.subtitle.startsWith('Deep Focus');

  Future<void> stop({bool completed = false}) async {
    if (!active) return;
    _tick?.cancel();
    _tick = null;
    end = null;
    finished = completed;
    dnd = false;
    pinned = false;
    notifyListeners();
    try {
      await _ch.invokeMethod<void>('stop');
    } catch (_) {}
    final audio = SleepAudio.instance;
    if (_isFocusAudio(audio.now)) await audio.stop();
    if (completed) {
      await HapticFeedback.heavyImpact();
      await SystemSound.play(SystemSoundType.alert);
    }
  }
}
