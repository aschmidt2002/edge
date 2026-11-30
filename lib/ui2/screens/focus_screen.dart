// Edge+: Deep Focus. Pick a length (50 min suggested), pick a track, start:
// Do Not Disturb goes on, the app is pinned, the timer runs. Leaving early
// means holding the exit button for 30 seconds; Back does nothing.
//
// The session itself is lib/focus/focus_session.dart.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../focus/flow_beat.dart';
import '../../focus/focus_session.dart';
import '../../sleep_audio/sleep_audio.dart';
import '../ui2.dart';
import 'metric_detail.dart' show detailLinkRow, detailScaffold;

String focusMusicName(BuildContext c, FocusMusic m) => switch (m) {
  FocusMusic.beat => tr(c, 'Flow-Beat', 'Flow beat'),
  FocusMusic.fluid => 'SomaFM Fluid',
  FocusMusic.trip => 'SomaFM The Trip',
  FocusMusic.none => tr(c, 'Ohne Musik', 'No music'),
};

String _focusMusicSub(BuildContext c, FocusMusic m) => switch (m) {
  FocusMusic.beat => tr(c, 'Liquid D&B, $kFlowBpm BPM, offline',
      'Liquid D&B, $kFlowBpm BPM, offline'),
  FocusMusic.fluid =>
    tr(c, 'Radio: Instrumental, Liquid', 'Radio: instrumental, liquid'),
  FocusMusic.trip =>
    tr(c, 'Radio: Progressive House, Trance', 'Radio: progressive house, trance'),
  FocusMusic.none => tr(c, 'Nur Stille', 'Silence'),
};

String _mmss(Duration d) {
  final h = d.inHours;
  final m = (d.inMinutes % 60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

class FocusScreen extends StatefulWidget {
  const FocusScreen({super.key});

  @override
  State<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends State<FocusScreen> with WidgetsBindingObserver {
  int _minutes = kFocusSuggestedMinutes;
  FocusMusic _music = FocusMusic.beat;
  bool _pin = true;
  bool? _dndAccess;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FocusSession.instance.lastSettings().then((s) {
      if (!mounted) return;
      setState(() {
        _minutes = s.minutes;
        _music = s.music;
        _pin = s.pin;
      });
    });
    _checkAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from the Do Not Disturb settings page.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _checkAccess();
  }

  Future<void> _checkAccess() async {
    final ok = await FocusSession.instance.hasDndAccess();
    if (mounted) setState(() => _dndAccess = ok);
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    await FocusSession.instance.start(_minutes, _music,
        pin: _pin, beatTitle: focusMusicName(context, FocusMusic.beat));
    if (mounted) setState(() => _starting = false);
  }

  @override
  Widget build(BuildContext c) {
    final s = FocusSession.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (c, _) => PopScope(
        canPop: !s.active,
        child: s.active ? const _Running() : _setup(c, s),
      ),
    );
  }

  Widget _setup(BuildContext c, FocusSession s) {
    final p = P.of(c);
    return detailScaffold(c, 'Deep Focus', [
      if (s.finished) ...[
        Surface(
          color: p.wash(C.domMind),
          child: Row(children: [
            Icon(LucideIcons.partyPopper, size: 20, color: p.on(C.domMind)),
            const SizedBox(width: S.x3),
            Expanded(
              child: Text(
                tr(c, 'Geschafft: ${s.planned.inMinutes} min fokussiert. '
                    'Jetzt 10 bis 15 min Pause, am besten weg vom Bildschirm.',
                    'Done: ${s.planned.inMinutes} min of focus. Take a 10 to '
                        '15 min break now, away from screens.'),
                style: F.body.copyWith(color: p.ink),
              ),
            ),
          ]),
        ),
        const SizedBox(height: S.x2),
      ],
      Section(
        tr(c, 'Wie lange', 'How long'),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Text('$_minutes min', style: F.n34.copyWith(color: p.ink)),
          ),
          Slider(
            value: _minutes.toDouble(),
            min: 10,
            max: 120,
            divisions: 22,
            activeColor: p.fill(C.domMind),
            label: '$_minutes min',
            onChanged: (v) => setState(() => _minutes = v.round()),
          ),
          Row(children: [
            for (final (i, m) in kFocusPresets.indexed) ...[
              if (i > 0) const SizedBox(width: S.x2),
              Expanded(
                child: _Choice(
                  m == kFocusSuggestedMinutes
                      ? tr(c, '$m min · empfohlen', '$m min · suggested')
                      : '$m min',
                  on: _minutes == m,
                  onTap: () => setState(() => _minutes = m),
                ),
              ),
            ],
          ]),
          const SizedBox(height: S.x3),
          Text(
            tr(
              c,
              'Empfohlen sind 50 min: Die Aufmerksamkeit für eine einzelne '
                  'Aufgabe lässt nach etwa 20 bis 30 min zum ersten Mal nach '
                  '(daher die 25 min der Pomodoro-Technik), sehr produktive '
                  'Menschen arbeiten in Blöcken von rund 50 min, und nach etwa '
                  '90 min kommt das natürliche Tief des Tagesrhythmus. 50 min '
                  'reichen, um in den Flow zu kommen, und enden vor dem Tief.',
              '50 min is suggested: attention on one task first slips after '
                  'about 20 to 30 min (hence Pomodoro\'s 25), highly productive '
                  'people work in blocks of about 50 min, and around 90 min the '
                  'body\'s natural dip arrives. 50 min is enough to get into '
                  'flow and ends before the dip.',
            ),
            style: F.over.copyWith(color: p.ink3, height: 1.5),
          ),
        ]),
      ),
      Section(
        tr(c, 'Musik', 'Music'),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final row in const [
            [FocusMusic.beat, FocusMusic.fluid],
            [FocusMusic.trip, FocusMusic.none],
          ]) ...[
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, m) in row.indexed) ...[
                  if (i > 0) const SizedBox(width: S.x2),
                  Expanded(
                    child: _Choice(
                      focusMusicName(c, m),
                      sub: _focusMusicSub(c, m),
                      on: _music == m,
                      onTap: () => setState(() => _music = m),
                    ),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: S.x2),
          ],
          Text(
            tr(
              c,
              'Der Flow-Beat entsteht auf dem Handy: treibender Drum & Bass '
                  'ohne Melodie und ohne Gesang, damit nichts die Aufmerksamkeit '
                  'zieht. Das Radio braucht Internet.',
              'The flow beat is made on the phone: driving drum & bass with no '
                  'melody and no vocals, so nothing pulls your attention. The '
                  'radio needs internet.',
            ),
            style: F.over.copyWith(color: p.ink3, height: 1.5),
          ),
        ]),
      ),
      Section(
        tr(c, 'Ablenkung', 'Distraction'),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_dndAccess == false) ...[
            detailLinkRow(
              c,
              LucideIcons.bellOff,
              tr(c, 'Nicht stören erlauben', 'Allow Do Not Disturb'),
              tr(c, 'Einmal in den Einstellungen freigeben',
                  'Grant it once in Settings'),
              FocusSession.instance.openDndAccess,
            ),
            const SizedBox(height: S.x2),
          ] else if (_dndAccess == true) ...[
            _infoRow(c, LucideIcons.bellOff,
                tr(c, 'Nicht stören geht an', 'Do Not Disturb turns on'),
                tr(c, 'Nur Wecker kommen durch. Danach wie vorher.',
                    'Only alarms get through. Back to how it was after.')),
            const SizedBox(height: S.x2),
          ],
          Pressable(
            onTap: () => setState(() => _pin = !_pin),
            semanticLabel: tr(c, 'App anheften', 'Pin the app'),
            child: _infoRow(
              c,
              LucideIcons.pin,
              tr(c, 'App anheften', 'Pin the app'),
              tr(c, 'Startbildschirm und andere Apps sind gesperrt',
                  'Home screen and other apps are locked'),
              trailing: Switch(
                value: _pin,
                activeTrackColor: p.fill(C.domMind),
                onChanged: (v) => setState(() => _pin = v),
              ),
            ),
          ),
          const SizedBox(height: S.x3),
          Text(
            tr(
              c,
              'Vorzeitig beenden geht nur, wenn du den Knopf '
                  '${kFocusHoldToExit.inSeconds} Sekunden gedrückt hältst. '
                  'Tipp: In den Android-Einstellungen unter "App anheften" '
                  '"Vor dem Loslösen nach PIN fragen" einschalten, dann sperrt '
                  'auch der System-Ausweg das Handy.',
              'Ending early takes holding the button for '
                  '${kFocusHoldToExit.inSeconds} seconds. Tip: turn on "Ask for '
                  'PIN before unpinning" under App pinning in Android settings, '
                  'so the system way out locks the phone too.',
            ),
            style: F.over.copyWith(color: p.ink3, height: 1.5),
          ),
        ]),
      ),
      const SizedBox(height: S.x5),
      BigButton(
        tr(c, 'Fokus starten', 'Start focus'),
        icon: LucideIcons.play,
        color: C.domMind,
        busy: _starting,
        onTap: _starting ? null : _start,
      ),
    ]);
  }

  Widget _infoRow(BuildContext c, IconData icon, String title, String sub,
      {Widget? trailing}) {
    final p = P.of(c);
    return Container(
      padding: const EdgeInsets.all(S.x4),
      decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
      child: Row(children: [
        Icon(icon, size: 17, color: p.ink3),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
            Text(sub, style: F.over.copyWith(color: p.ink3)),
          ]),
        ),
        ?trailing,
      ]),
    );
  }
}

/// One option in an equal-width row.
class _Choice extends StatelessWidget {
  const _Choice(this.label, {this.sub, required this.on, required this.onTap});
  final String label;
  final String? sub;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = on ? p.inkOnFill : p.ink;
    return Pressable(
      onTap: onTap,
      semanticLabel: sub == null ? label : '$label: $sub',
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: S.x3, vertical: S.x2),
        alignment: sub == null ? Alignment.center : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: on ? p.fill(C.domMind) : p.card2,
          borderRadius: R.rMd,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              sub == null ? CrossAxisAlignment.center : CrossAxisAlignment.start,
          children: [
            Text(label,
                textAlign: sub == null ? TextAlign.center : TextAlign.start,
                style: F.cap.copyWith(color: ink, fontWeight: FontWeight.w600)),
            if (sub != null)
              Text(sub!,
                  style: F.over.copyWith(color: on ? p.inkOnFill : p.ink3)),
          ],
        ),
      ),
    );
  }
}

// ── running ────────────────────────────────────────────────────────────────

class _Running extends StatefulWidget {
  const _Running();

  @override
  State<_Running> createState() => _RunningState();
}

class _RunningState extends State<_Running>
    with SingleTickerProviderStateMixin {
  late final _hold =
      AnimationController(vsync: this, duration: kFocusHoldToExit)
        ..addStatusListener((st) {
          if (st == AnimationStatus.completed) {
            unawaited(FocusSession.instance.stop());
          }
        });

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  void _down() => _hold.forward();

  // Letting go starts over: the friction is the point.
  void _up() {
    if (_hold.isCompleted) return;
    _hold.animateBack(0, duration: Motion.slow);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final s = FocusSession.instance;
    final left = s.left;
    final total = s.planned.inMilliseconds;
    final done = total == 0 ? 0.0 : 1 - left.inMilliseconds / total;
    final audio = SleepAudio.instance;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: S.x5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: S.x5),
            Text('DEEP FOCUS',
                textAlign: TextAlign.center,
                style: F.over.copyWith(color: p.ink3)),
            Expanded(
              child: Center(
                child: SizedBox.square(
                  dimension: 240,
                  child: Stack(alignment: Alignment.center, children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: done.clamp(0.0, 1.0),
                        strokeWidth: 6,
                        color: p.fill(C.domMind),
                        backgroundColor: p.card2,
                      ),
                    ),
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      Semantics(
                        liveRegion: false,
                        label: tr(c, 'Noch ${left.inMinutes} Minuten',
                            '${left.inMinutes} minutes left'),
                        child: ExcludeSemantics(
                          child: Text(_mmss(left),
                              style: F.n34.copyWith(color: p.ink)),
                        ),
                      ),
                      Text(tr(c, 'von ${s.planned.inMinutes} min',
                              'of ${s.planned.inMinutes} min'),
                          style: F.cap.copyWith(color: p.ink3)),
                    ]),
                  ]),
                ),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: S.x2,
              runSpacing: S.x2,
              children: [
                if (s.dnd)
                  Pill(tr(c, 'Nicht stören an', 'Do Not Disturb on'), C.domMind,
                      icon: LucideIcons.bellOff),
                if (s.pinned)
                  Pill(tr(c, 'Angeheftet', 'Pinned'), C.domMind,
                      icon: LucideIcons.pin),
              ],
            ),
            const SizedBox(height: S.x4),
            ListenableBuilder(
              listenable: audio,
              builder: (c, _) {
                final now = audio.now;
                if (now == null) return const SizedBox.shrink();
                return Surface(
                  color: p.card2,
                  child: Row(children: [
                    Icon(LucideIcons.music, size: 17, color: p.ink3),
                    const SizedBox(width: S.x3),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(now.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: F.body.copyWith(color: p.ink)),
                            Text(now.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: F.over.copyWith(color: p.ink3)),
                          ]),
                    ),
                    audio.loading
                        ? const SizedBox.square(
                            dimension: 24,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Pressable(
                            onTap: audio.toggle,
                            semanticLabel: audio.playing
                                ? tr(c, 'Pause', 'Pause')
                                : tr(c, 'Abspielen', 'Play'),
                            child: Icon(
                                audio.playing
                                    ? LucideIcons.pause
                                    : LucideIcons.play,
                                size: 22,
                                color: p.ink2),
                          ),
                  ]),
                );
              },
            ),
            const SizedBox(height: S.x4),
            _holdButton(c, p),
            const SizedBox(height: S.x6),
          ]),
        ),
      ),
    );
  }

  Widget _holdButton(BuildContext c, P p) {
    final label = tr(
        c,
        '${kFocusHoldToExit.inSeconds} s gedrückt halten zum Beenden',
        'Hold ${kFocusHoldToExit.inSeconds} s to end');
    return Semantics(
      button: true,
      label: label,
      child: Listener(
        onPointerDown: (_) => _down(),
        onPointerUp: (_) => _up(),
        onPointerCancel: (_) => _up(),
        child: AnimatedBuilder(
          animation: _hold,
          builder: (c, _) {
            final held = _hold.value;
            final secs =
                (kFocusHoldToExit.inSeconds * (1 - held)).ceil();
            return ClipRRect(
              borderRadius: R.rMd,
              child: Stack(children: [
                Container(
                  constraints: const BoxConstraints(minHeight: 52),
                  color: p.wash(C.domMind),
                ),
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: held,
                    child: Container(color: p.fill(C.domMind)),
                  ),
                ),
                Positioned.fill(
                  child: Center(
                    child: Text(
                      held == 0
                          ? label
                          : tr(c, 'Weiter halten: $secs s',
                              'Keep holding: $secs s'),
                      style: F.head.copyWith(
                          color: held > 0.5 ? p.inkOnFill : p.on(C.domMind)),
                    ),
                  ),
                ),
              ]),
            );
          },
        ),
      ),
    );
  }
}
