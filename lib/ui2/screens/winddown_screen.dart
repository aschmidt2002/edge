// Edge+: Schlaf → Einschlafen → Klänge & Geschichten.
//
// Sleep sounds made on the phone, stories / radio plays from free podcast
// feeds, LibriVox audiobooks, the person's own audiobook files, and links into
// Spotify / YouTube / Audible for what only plays there. Everything played
// here plays on with the phone locked (lib/sleep_audio). Kept to one screen
// and one player: pick, set a timer, put the phone away.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../sleep_audio/noise.dart';
import '../../sleep_audio/podcasts.dart';
import '../../sleep_audio/sleep_audio.dart';
import '../ui2.dart';
import 'metric_detail.dart' show detailScaffold;

String soundName(BuildContext c, SleepSound s) => switch (s) {
  SleepSound.rain => tr(c, 'Regen', 'Rain'),
  SleepSound.waves => tr(c, 'Meer', 'Sea'),
  SleepSound.brown => tr(c, 'Braunes Rauschen', 'Brown noise'),
  SleepSound.pink => tr(c, 'Rosa Rauschen', 'Pink noise'),
  SleepSound.white => tr(c, 'Weißes Rauschen', 'White noise'),
};

IconData _soundIcon(SleepSound s) => switch (s) {
  SleepSound.rain => LucideIcons.cloudRain,
  SleepSound.waves => LucideIcons.waves,
  SleepSound.brown => LucideIcons.audioWaveform,
  SleepSound.pink => LucideIcons.audioLines,
  SleepSound.white => LucideIcons.wind,
};

/// Equal tiles, [cols] to a row, each row as tall as its tallest tile, so no
/// button is bigger than its neighbour.
Widget equalGrid(List<Widget> tiles, {int cols = 2}) => Column(children: [
  for (var r = 0; r < tiles.length; r += cols) ...[
    if (r > 0) const SizedBox(height: S.x2),
    IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = r; i < r + cols; i++) ...[
          if (i > r) const SizedBox(width: S.x2),
          Expanded(child: i < tiles.length ? tiles[i] : const SizedBox()),
        ],
      ]),
    ),
  ],
]);

Future<void> _openExternal(Uri u) async {
  try {
    await launchUrl(u, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

class WinddownScreen extends StatefulWidget {
  const WinddownScreen({super.key});

  @override
  State<WinddownScreen> createState() => _WinddownScreenState();
}

class _WinddownScreenState extends State<WinddownScreen> {
  final _q = TextEditingController();
  List<PodcastShow> _saved = const [];
  List<PodcastShow>? _results;
  List<PodcastShow> _books = const [];
  String? _shelf;
  String _term = '';
  bool _searching = false;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    SleepAudio.instance.addListener(_reloadSaved);
    _reloadSaved();
  }

  @override
  void dispose() {
    SleepAudio.instance.removeListener(_reloadSaved);
    _q.dispose();
    super.dispose();
  }

  Future<void> _reloadSaved() async {
    final s = await SleepAudio.instance.savedShows();
    if (mounted) setState(() => _saved = s);
  }

  /// Audiobooks and podcasts at once, so a search is not only podcasts.
  Future<void> _search(String term, {String? shelf}) async {
    final t = term.trim();
    if (t.isEmpty) return;
    setState(() {
      _searching = true;
      _shelf = shelf;
      _term = t;
    });
    final r = await Future.wait([searchAudiobooks(t), searchPodcasts(t)]);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _books = r[0];
      _results = r[1];
    });
  }

  Future<void> _remove(PodcastShow s) async {
    final imported = s.kind == ShowKind.dir;
    final ok = await confirmRemove(
      context,
      title: tr(context, '„${s.title}“ entfernen?', 'Remove "${s.title}"?'),
      body: imported
          ? tr(context,
              'Die importierten Dateien werden vom Handy gelöscht.',
              'The imported files are deleted from the phone.')
          : tr(context, 'Du kannst es jederzeit wieder hinzufügen.',
              'You can add it again at any time.'),
      remove: tr(context, 'Entfernen', 'Remove'),
      keep: tr(context, 'Behalten', 'Keep it'),
    );
    if (!ok) return;
    await SleepAudio.instance.setSaved(s, false);
    if (imported) await deleteImported(s.feedUrl);
  }

  Future<void> _add() async {
    final what = await _sheet<String>(context, (s) => [
      Text(tr(s, 'Zu Favoriten hinzufügen', 'Add to favourites'),
          style: F.head.copyWith(color: P.of(s).ink)),
      const SizedBox(height: S.x2),
      Text(
        tr(
          s,
          'Podcasts und LibriVox-Hörbücher merkst du dir mit dem Lesezeichen '
              'oben rechts in ihrer Folgenliste.',
          'Save podcasts and LibriVox audiobooks with the bookmark at the top '
              'of their episode list.',
        ),
        style: F.cap.copyWith(color: P.of(s).ink2, height: 1.5),
      ),
      const SizedBox(height: S.x5),
      BigButton(
        tr(s, 'Eigene Hörbuch-Dateien importieren', 'Import your own audiobook files'),
        icon: LucideIcons.upload,
        color: C.domMind,
        onTap: () => Navigator.of(s).pop('files'),
      ),
      const SizedBox(height: S.x3),
      BigButton(
        tr(s, 'Link (Spotify, YouTube, Audible …)', 'Link (Spotify, YouTube, Audible …)'),
        icon: LucideIcons.externalLink,
        color: C.domMind,
        soft: true,
        onTap: () => Navigator.of(s).pop('link'),
      ),
    ]);
    if (!mounted) return;
    if (what == 'files') await _importFiles();
    if (what == 'link') await _addLink();
  }

  Future<void> _importFiles() async {
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: true,
        onFileLoading: (st) {
          if (mounted) setState(() => _importing = st == FilePickerStatus.picking);
        },
      );
    } catch (_) {
      picked = null;
    }
    if (mounted) setState(() => _importing = false);
    final paths = [
      for (final f in picked?.files ?? const <PlatformFile>[]) ?f.path,
    ];
    if (paths.isEmpty || !mounted) return;
    final name = await _askText(
      tr(context, 'Wie heißt das Hörbuch?', 'What is the audiobook called?'),
      [tr(context, 'Name', 'Name')],
      initial: [picked!.files.first.name.replaceFirst(RegExp(r'\.[^.]+$'), '')],
    );
    if (name == null || !mounted) return;
    setState(() => _importing = true);
    final title =
        name[0].trim().isEmpty ? tr(context, 'Hörbuch', 'Audiobook') : name[0].trim();
    final sub = tr(context, '${paths.length} Dateien auf dem Handy',
        '${paths.length} files on the phone');
    try {
      final dir = await importAudiobook(name[0], paths);
      await SleepAudio.instance.setSaved(
        PodcastShow(
          title: title,
          author: sub,
          feedUrl: dir,
          kind: ShowKind.dir,
        ),
        true,
      );
    } catch (_) {
      // The picker's cache copies stay where they were; nothing is lost.
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _addLink() async {
    final v = await _askText(
      tr(context, 'Link hinzufügen', 'Add a link'),
      [
        tr(context, 'Name, z. B. Harry Potter 2', 'Name, e.g. Harry Potter 2'),
        tr(context, 'Link aus „Teilen“ in Spotify, YouTube …',
            'Link from Share in Spotify, YouTube …'),
      ],
    );
    if (v == null) return;
    final url = Uri.tryParse(v[1].trim());
    if (url == null || !(url.isScheme('https') || url.isScheme('http'))) return;
    await SleepAudio.instance.setSaved(
      PodcastShow(
        title: v[0].trim().isEmpty ? url.host : v[0].trim(),
        author: url.host.replaceFirst(RegExp(r'^(www|open|m)\.'), ''),
        feedUrl: url.toString(),
        kind: ShowKind.link,
      ),
      true,
    );
  }

  /// One text field per label; null when cancelled.
  Future<List<String>?> _askText(String title, List<String> labels,
      {List<String>? initial}) async {
    final ctrls = [
      for (var i = 0; i < labels.length; i++)
        TextEditingController(text: initial != null && i < initial.length ? initial[i] : ''),
    ];
    final ok = await _sheet<bool>(context, (s) {
      final p = P.of(s);
      return [
        Text(title, style: F.head.copyWith(color: p.ink)),
        for (var i = 0; i < labels.length; i++) ...[
          const SizedBox(height: S.x3),
          Container(
            constraints: const BoxConstraints(minHeight: S.tap),
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
            child: TextField(
              controller: ctrls[i],
              autofocus: i == 0,
              style: F.body.copyWith(color: p.ink),
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                hintText: labels[i],
                hintStyle: F.body.copyWith(color: p.ink3),
              ),
            ),
          ),
        ],
        const SizedBox(height: S.x5),
        BigButton(tr(s, 'Hinzufügen', 'Add'),
            color: C.domMind, onTap: () => Navigator.of(s).pop(true)),
      ];
    });
    final out = [for (final c in ctrls) c.text];
    for (final c in ctrls) {
      c.dispose();
    }
    return ok == true ? out : null;
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final audio = SleepAudio.instance;
    return ListenableBuilder(
      listenable: audio,
      builder: (c, _) => detailScaffold(
        c,
        tr(c, 'Klänge & Geschichten', 'Sounds & stories'),
        [
          if (audio.now != null) ...[
            const PlayerCard(),
            const SizedBox(height: S.x2),
          ],
          if (audio.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: S.x2),
              child: Text(
                tr(c, 'Konnte nicht abgespielt werden.', 'Could not play that.'),
                style: F.cap.copyWith(color: p.on(C.red)),
              ),
            ),
          Section(
            tr(c, 'Favoriten', 'Favourites'),
            action: tr(c, '+ Hinzufügen', '+ Add'),
            onAction: _importing ? null : _add,
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_importing)
                Padding(
                  padding: const EdgeInsets.only(top: S.x2),
                  child: Row(children: [
                    const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: S.x2),
                    Text(tr(c, 'Hörbuch wird importiert …', 'Importing audiobook …'),
                        style: F.cap.copyWith(color: p.ink2)),
                  ]),
                ),
              if (_saved.isEmpty)
                Text(
                  tr(c, 'Noch nichts gemerkt. Über „Hinzufügen“ oder das '
                      'Lesezeichen in einer Folgenliste.',
                      'Nothing saved yet. Use Add or the bookmark in an '
                      'episode list.'),
                  style: F.cap.copyWith(color: p.ink3, height: 1.5),
                ),
              for (final s in _saved) _ShowRow(s, onRemove: () => _remove(s)),
            ]),
          ),
          Section(tr(c, 'Klänge', 'Sounds'), _sounds(c, audio)),
          Section(
            tr(c, 'Hörbücher, Hörspiele & Podcasts',
                'Audiobooks, radio plays & podcasts'),
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _searchBox(c, p),
              const SizedBox(height: S.x3),
              equalGrid([
                for (final s in kPodcastShelves)
                  _Chip(
                    tr(c, s.de, s.en),
                    on: _shelf == s.query,
                    onTap: () {
                      _q.clear();
                      _search(s.query, shelf: s.query);
                    },
                  ),
              ]),
              const SizedBox(height: S.x3),
              Text(tr(c, 'AUCH SUCHEN IN', 'ALSO SEARCH IN'),
                  style: F.over.copyWith(color: p.ink3)),
              const SizedBox(height: S.x2),
              equalGrid(cols: 3, [
                for (final a in ExternalApp.values)
                  _Chip(
                    externalAppName(a),
                    icon: LucideIcons.externalLink,
                    on: false,
                    onTap: () => _openExternal(externalSearch(
                        a, _q.text.trim().isNotEmpty ? _q.text.trim() : _term)),
                  ),
              ]),
              if (_searching)
                const Padding(
                  padding: EdgeInsets.all(S.x5),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_results != null) ...[
                const SizedBox(height: S.x3),
                if (_results!.isEmpty && _books.isEmpty)
                  Text(
                    tr(c, 'Nichts gefunden, oder keine Verbindung.',
                        'Nothing found, or no connection.'),
                    style: F.cap.copyWith(color: p.ink3),
                  ),
                if (_books.isNotEmpty) ...[
                  const SizedBox(height: S.x2),
                  Text(tr(c, 'HÖRBÜCHER · LIBRIVOX', 'AUDIOBOOKS · LIBRIVOX'),
                      style: F.over.copyWith(color: p.ink3)),
                  for (final s in _books.take(10)) _ShowRow(s),
                ],
                if (_results!.isNotEmpty) ...[
                  const SizedBox(height: S.x3),
                  Text(tr(c, 'PODCASTS & HÖRSPIELE', 'PODCASTS & RADIO PLAYS'),
                      style: F.over.copyWith(color: p.ink3)),
                  for (final s in _results!) _ShowRow(s),
                ],
              ],
              const SizedBox(height: S.x3),
              Text(
                tr(
                  c,
                  'Hier abgespielt wird aus freien Podcast-Feeds (z. B. '
                      'ARD-Hörspiele), von LibriVox (gemeinfreie Hörbücher) '
                      'und aus deinen eigenen Dateien, auch bei gesperrtem '
                      'Handy. Spotify, YouTube und Audible öffnen ihre eigene App.',
                  'Played here: free podcast feeds (such as the ARD\'s radio '
                      'plays), LibriVox (public-domain audiobooks) and your own '
                      'files, also with the phone locked. Spotify, YouTube and '
                      'Audible open their own app.',
                ),
                style: F.over.copyWith(color: p.ink3, height: 1.5),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _sounds(BuildContext c, SleepAudio audio) {
    final p = P.of(c);
    Widget tile(SleepSound s) {
      final on = audio.now?.sound == s;
      return Pressable(
        onTap: () => audio.playSound(
            s, soundName(c, s), tr(c, 'Einschlafen', 'Falling asleep')),
        semanticLabel: soundName(c, s),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: S.x4, horizontal: S.x2),
          decoration: BoxDecoration(
            color: on ? p.wash(C.domMind) : p.card2,
            borderRadius: R.rMd,
          ),
          child: Column(children: [
            Icon(_soundIcon(s), size: 20, color: on ? p.on(C.domMind) : p.ink2),
            const SizedBox(height: S.x2),
            Text(soundName(c, s),
                textAlign: TextAlign.center,
                maxLines: 2,
                style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
    }

    return equalGrid(cols: 3, [for (final s in SleepSound.values) tile(s)]);
  }

  Widget _searchBox(BuildContext c, P p) => Container(
    constraints: const BoxConstraints(minHeight: S.tap),
    padding: const EdgeInsets.symmetric(horizontal: S.x4),
    decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
    child: Row(children: [
      Icon(LucideIcons.search, size: 17, color: p.ink3),
      const SizedBox(width: S.x2),
      Expanded(
        child: TextField(
          controller: _q,
          textInputAction: TextInputAction.search,
          onSubmitted: (v) => _search(v),
          style: F.body.copyWith(color: p.ink),
          decoration: InputDecoration(
            border: InputBorder.none,
            isDense: true,
            hintText: tr(c, 'Hörbuch, Hörspiel oder Podcast',
                'Audiobook, radio play or podcast'),
            hintStyle: F.body.copyWith(color: p.ink3),
          ),
        ),
      ),
    ]),
  );
}

/// A button that fills its grid cell: placed through [equalGrid], every chip
/// in a row has the same width and height.
class _Chip extends StatelessWidget {
  const _Chip(this.label, {required this.on, required this.onTap, this.icon});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = on ? p.inkOnFill : p.ink2;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: S.x2, vertical: S.x2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? p.fill(C.domMind) : p.card2,
          borderRadius: R.rMd,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: ink),
              const SizedBox(width: S.x1),
            ],
            Text(label,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: F.cap.copyWith(color: ink)),
          ]),
        ),
      ),
    );
  }
}

Future<T?> _sheet<T>(BuildContext c, List<Widget> Function(BuildContext) body) =>
    showModalBottomSheet<T>(
      context: c,
      isScrollControlled: true,
      sheetAnimationStyle: sheetMotion(c),
      backgroundColor: P.of(c).card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl)),
      ),
      builder: (s) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              S.x5, S.x5, S.x5, S.x5 + MediaQuery.viewInsetsOf(s).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: body(s),
          ),
        ),
      ),
    );

class _ShowRow extends StatelessWidget {
  const _ShowRow(this.show, {this.onRemove});
  final PodcastShow show;

  /// Set for a favourite: an × to take it off the list.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final link = show.kind == ShowKind.link;
    return Padding(
      padding: const EdgeInsets.only(top: S.x2),
      child: Surface(
        onTap: () => link
            ? _openExternal(Uri.parse(show.feedUrl))
            : Navigator.of(c).push(MaterialPageRoute<void>(
                builder: (_) => EpisodesScreen(show))),
        child: Row(children: [
          if (show.artwork != null)
            ClipRRect(
              borderRadius: R.rMd,
              child: Image.network(show.artwork!,
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox(width: 40)),
            )
          else
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: p.wash(C.domMind), borderRadius: R.rMd),
              child: Icon(
                switch (show.kind) {
                  ShowKind.link => LucideIcons.externalLink,
                  ShowKind.dir => LucideIcons.folder,
                  ShowKind.feed => LucideIcons.headphones,
                },
                size: 18,
                color: p.on(C.domMind),
              ),
            ),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(show.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
              if (show.author.isNotEmpty)
                Text(show.author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: F.cap.copyWith(color: p.ink3)),
            ]),
          ),
          if (onRemove != null)
            Pressable(
              onTap: onRemove,
              semanticLabel: tr(c, 'Aus Favoriten entfernen', 'Remove from favourites'),
              child: SizedBox.square(
                dimension: S.tap,
                child: Icon(LucideIcons.x, size: 18, color: p.ink3),
              ),
            )
          else
            Icon(link ? LucideIcons.externalLink : LucideIcons.chevronRight,
                size: 18, color: p.ink3),
        ]),
      ),
    );
  }
}

/// One show's episodes. A tap plays; the bookmark keeps the show on the
/// first screen.
class EpisodesScreen extends StatefulWidget {
  const EpisodesScreen(this.show, {super.key});
  final PodcastShow show;

  @override
  State<EpisodesScreen> createState() => _EpisodesScreenState();
}

class _EpisodesScreenState extends State<EpisodesScreen> {
  List<PodcastEpisode>? _eps;
  bool _failed = false;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final saved = await SleepAudio.instance.savedShows();
    _saved = saved.any((s) => s.feedUrl == widget.show.feedUrl);
    try {
      final e = await episodesOf(widget.show);
      if (mounted) setState(() => _eps = e);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final audio = SleepAudio.instance;
    return ListenableBuilder(
      listenable: audio,
      builder: (c, _) => detailScaffold(
        c,
        widget.show.title,
        sub: widget.show.author,
        trailing: Pressable(
          onTap: () async {
            setState(() => _saved = !_saved);
            await audio.setSaved(widget.show, _saved);
          },
          semanticLabel: tr(c, 'Zu Favoriten', 'Add to favourites'),
          child: Icon(
            _saved ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
            size: 20,
            color: _saved ? p.on(C.domMind) : p.ink2,
          ),
        ),
        [
          if (audio.now != null) ...[
            const PlayerCard(),
            const SizedBox(height: S.x3),
          ],
          if (_failed)
            StatusCard(
              tr(c, 'Feed nicht erreichbar', 'Feed unavailable'),
              tr(c, 'Keine Verbindung, oder der Podcast gibt seinen Feed nicht frei.',
                  'No connection, or the show does not share its feed.'),
              icon: LucideIcons.wifiOff,
            )
          else if (_eps == null)
            const Padding(
              padding: EdgeInsets.all(S.x6),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            for (final e in _eps!.take(100))
              Padding(
                padding: const EdgeInsets.only(bottom: S.x2),
                child: Surface(
                  onTap: () => audio.playEpisode(e, widget.show.title,
                      art: widget.show.artwork),
                  color: audio.now?.id == e.url ? p.wash(C.domMind) : null,
                  child: Row(children: [
                    Icon(
                      audio.now?.id == e.url && audio.playing
                          ? LucideIcons.pause
                          : LucideIcons.play,
                      size: 18,
                      color: p.on(C.domMind),
                    ),
                    const SizedBox(width: S.x3),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: F.body.copyWith(color: p.ink)),
                            if (_meta(e).isNotEmpty)
                              Text(_meta(e),
                                  style: F.cap.copyWith(color: p.ink3)),
                          ]),
                    ),
                  ]),
                ),
              ),
        ],
      ),
    );
  }

  static String _meta(PodcastEpisode e) => [
    if (e.published case final d?)
      '${d.day}.${d.month}.${d.year}',
    if (e.duration case final d?) clockMinutes(d),
  ].join(' · ');
}

String clockMinutes(Duration d) => d.inHours > 0
    ? '${d.inHours} h ${d.inMinutes % 60} min'
    : '${d.inMinutes} min';

/// What is playing, its controls and the sleep timer.
class PlayerCard extends StatelessWidget {
  const PlayerCard({super.key});

  static const _timers = [15, 30, 45, 60];

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final a = SleepAudio.instance;
    final now = a.now;
    if (now == null) return const SizedBox.shrink();
    final left = a.timerLeft;
    Widget btn(IconData i, String label, VoidCallback onTap, {bool big = false}) =>
        Pressable(
          onTap: onTap,
          semanticLabel: label,
          child: Container(
            width: big ? 52 : 40,
            height: big ? 52 : 40,
            decoration: BoxDecoration(
              color: big ? p.fill(C.domMind) : p.card2,
              shape: BoxShape.circle,
            ),
            child: Icon(i, size: big ? 22 : 17, color: big ? p.inkOnFill : p.ink2),
          ),
        );
    return Surface(
      color: p.wash(C.domMind),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(now.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: F.body.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
        Text(now.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: F.cap.copyWith(color: p.ink3)),
        if (now.sound == null)
          StreamBuilder<Duration>(
            stream: a.positionStream,
            builder: (c, s) {
              final d = a.duration;
              final at = s.data ?? Duration.zero;
              return Padding(
                padding: const EdgeInsets.only(top: S.x2),
                child: Text(
                  d == null ? clockMinutes(at) : '${clockMinutes(at)} / ${clockMinutes(d)}',
                  style: F.cap.copyWith(color: p.ink2),
                ),
              );
            },
          ),
        const SizedBox(height: S.x3),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (now.sound == null) ...[
            btn(LucideIcons.rotateCcw, tr(c, '15 s zurück', 'Back 15 s'),
                () => a.skip(const Duration(seconds: -15))),
            const SizedBox(width: S.x4),
          ],
          a.loading
              ? const SizedBox(
                  width: 52,
                  height: 52,
                  child: Padding(
                    padding: EdgeInsets.all(14),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : btn(a.playing ? LucideIcons.pause : LucideIcons.play,
                  a.playing ? tr(c, 'Pause', 'Pause') : tr(c, 'Abspielen', 'Play'),
                  a.toggle,
                  big: true),
          const SizedBox(width: S.x4),
          if (now.sound == null) ...[
            btn(LucideIcons.rotateCw, tr(c, '30 s vor', 'Forward 30 s'),
                () => a.skip(const Duration(seconds: 30))),
            const SizedBox(width: S.x4),
          ],
          btn(LucideIcons.square, tr(c, 'Stopp', 'Stop'), a.stop),
        ]),
        const SizedBox(height: S.x3),
        Row(children: [
          Icon(LucideIcons.timer, size: 16, color: p.ink3),
          const SizedBox(width: S.x2),
          Expanded(
            child: equalGrid(cols: _timers.length + 1, [
              _Chip(tr(c, 'Aus', 'Off'),
                  on: left == null, onTap: () => a.setTimer(null)),
              for (final m in _timers)
                _Chip('$m min',
                    on: false, onTap: () => a.setTimer(Duration(minutes: m))),
            ]),
          ),
        ]),
        if (left != null)
          Padding(
            padding: const EdgeInsets.only(top: S.x2),
            child: Text(
              tr(c, 'Leiser werden und aus in ${_mmss(left)}',
                  'Fades out and stops in ${_mmss(left)}'),
              style: F.cap.copyWith(color: p.ink2),
            ),
          ),
      ]),
    );
  }

  static String _mmss(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}
