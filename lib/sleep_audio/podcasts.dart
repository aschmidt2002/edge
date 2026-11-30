// Edge+: stories and radio plays for falling asleep, from free podcast feeds.
//
// Why podcasts and not YouTube: playing YouTube audio with the screen off is
// against YouTube's terms (that is YouTube Premium), and there is no official
// way to do it. Podcast feeds are published to be downloaded and played in
// any player, which includes the ARD's radio plays and the German sleep
// podcasts. Apple's podcast directory (the iTunes Search API, free, no key)
// turns a name into the feed address, so nothing here hard-codes a URL that
// can move.
//
// Audiobooks: LibriVox (public-domain books read by volunteers, free API, an
// RSS feed per book) plays here like a podcast. Anything under copyright, such
// as Rufus Beck's Harry Potter, is either opened in the app that sells or
// streams it (Spotify, YouTube, Audible) or imported from files the person
// owns into the app's own folder. Nothing here downloads from those services.

import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart' show compareNatural;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

/// feed: an RSS feed (podcast or LibriVox book). dir: a folder of the
/// person's own audio files. link: opens another app (Spotify, YouTube …).
enum ShowKind { feed, dir, link }

class PodcastShow {
  const PodcastShow({
    required this.title,
    required this.author,
    required this.feedUrl,
    this.artwork,
    this.kind = ShowKind.feed,
  });
  final String title;
  final String author;

  /// The feed URL, the folder path or the link, by [kind].
  final String feedUrl;
  final String? artwork;
  final ShowKind kind;

  Map<String, Object?> toJson() => {
    't': title,
    'a': author,
    'f': feedUrl,
    'i': artwork,
    if (kind != ShowKind.feed) 'k': kind.name,
  };

  static PodcastShow? fromJson(Object? j) => j is Map && j['f'] is String
      ? PodcastShow(
          title: (j['t'] as String?) ?? '',
          author: (j['a'] as String?) ?? '',
          feedUrl: j['f'] as String,
          artwork: j['i'] as String?,
          kind: ShowKind.values.asNameMap()[j['k']] ?? ShowKind.feed,
        )
      : null;
}

/// The other apps a search can be handed to.
enum ExternalApp { spotify, youtube, audible }

String externalAppName(ExternalApp a) => switch (a) {
  ExternalApp.spotify => 'Spotify',
  ExternalApp.youtube => 'YouTube',
  ExternalApp.audible => 'Audible',
};

/// A search in that app. https links, so Android opens the installed app and
/// falls back to the browser without it.
Uri externalSearch(ExternalApp a, String q) => switch (a) {
  ExternalApp.spotify =>
    Uri.parse('https://open.spotify.com/search/${Uri.encodeComponent(q)}'),
  ExternalApp.youtube =>
    Uri.https('www.youtube.com', '/results', {'search_query': q}),
  ExternalApp.audible =>
    Uri.https('www.audible.de', '/search', {'keywords': q}),
};

/// The favourites a fresh install starts with; removable like any other.
final kDefaultFavourites = <PodcastShow>[
  PodcastShow(
    title: 'Harry Potter, gelesen von Rufus Beck',
    author: 'Spotify',
    feedUrl: externalSearch(ExternalApp.spotify, 'Harry Potter Rufus Beck')
        .toString(),
    kind: ShowKind.link,
  ),
  PodcastShow(
    title: 'Sherlock Holmes, Hörspiele von Maritim',
    author: 'YouTube',
    feedUrl: externalSearch(
            ExternalApp.youtube, 'Maritim Sherlock Holmes Hörspiel')
        .toString(),
    kind: ShowKind.link,
  ),
];

class PodcastEpisode {
  const PodcastEpisode({
    required this.title,
    required this.url,
    this.duration,
    this.published,
    this.artwork,
  });
  final String title;
  final String url;
  final Duration? duration;
  final DateTime? published;
  final String? artwork;
}

/// A shelf on the screen: a German heading and the directory search behind it.
class PodcastShelf {
  const PodcastShelf(this.de, this.en, this.query);
  final String de, en, query;
}

/// What the screen offers before anyone searches. Searches, not URLs: the
/// directory resolves each to whatever the show's feed is today.
const kPodcastShelves = <PodcastShelf>[
  PodcastShelf('Einschlafen', 'Falling asleep', 'Einschlafen'),
  PodcastShelf('Hörspiele', 'Radio plays', 'ARD Hörspiel'),
  PodcastShelf('Gute-Nacht-Geschichten', 'Bedtime stories', 'Gute Nacht Geschichte'),
  PodcastShelf('Hörbücher', 'Audiobooks', 'Hörbuch gelesen'),
];

/// Shows matching [term] in the German directory. Empty on any failure.
Future<List<PodcastShow>> searchPodcasts(String term,
    {http.Client? client}) async {
  final uri = Uri.https('itunes.apple.com', '/search', {
    'term': term,
    'media': 'podcast',
    'country': 'DE',
    'limit': '25',
  });
  try {
    final res = await (client?.get(uri) ?? http.get(uri))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) return const [];
    return parseItunesSearch(utf8.decode(res.bodyBytes));
  } catch (_) {
    return const [];
  }
}

List<PodcastShow> parseItunesSearch(String body) {
  final j = jsonDecode(body);
  final results = j is Map ? j['results'] : null;
  if (results is! List) return const [];
  return [
    for (final r in results)
      if (r is Map && r['feedUrl'] is String)
        PodcastShow(
          title: (r['collectionName'] ?? r['trackName'] ?? '').toString(),
          author: (r['artistName'] ?? '').toString(),
          feedUrl: r['feedUrl'] as String,
          artwork: (r['artworkUrl600'] ?? r['artworkUrl100']) as String?,
        ),
  ];
}

/// LibriVox books matching [term] by title, or by author's last name (the
/// API's author field takes only that). German books first. Empty on any
/// failure.
Future<List<PodcastShow>> searchAudiobooks(String term,
    {http.Client? client}) async {
  Future<List<PodcastShow>> by(String field, String value) async {
    final uri = Uri.https('librivox.org', '/api/feed/audiobooks/',
        {field: value, 'format': 'json', 'limit': '25'});
    try {
      final res = await (client?.get(uri) ?? http.get(uri))
          .timeout(const Duration(seconds: 15));
      // No match is a 404 with an error body.
      if (res.statusCode != 200) return const [];
      return parseLibrivox(utf8.decode(res.bodyBytes));
    } catch (_) {
      return const [];
    }
  }

  final t = term.trim();
  if (t.isEmpty) return const [];
  final r = await Future.wait(
      [by('title', t), by('author', t.split(RegExp(r'\s+')).last)]);
  final seen = <String>{};
  final all = [
    for (final l in r)
      for (final s in l)
        if (seen.add(s.feedUrl)) s,
  ];
  bool de(PodcastShow s) => s.author.endsWith('· Deutsch');
  return [...all.where(de), ...all.where((s) => !de(s))];
}

List<PodcastShow> parseLibrivox(String body) {
  final j = jsonDecode(body);
  final books = j is Map ? j['books'] : null;
  if (books is! List) return const [];
  return [
    for (final b in books)
      if (b is Map && b['url_rss'] is String && (b['url_rss'] as String).isNotEmpty)
        PodcastShow(
          title: (b['title'] ?? '').toString(),
          author: [
            [
              if (b['authors'] case final List a)
                for (final x in a)
                  if (x is Map) '${x['first_name'] ?? ''} ${x['last_name'] ?? ''}'.trim(),
            ].where((n) => n.isNotEmpty).join(', '),
            switch (b['language']) {
              'German' => 'Deutsch',
              'English' => 'Englisch',
              final String l => l,
              _ => '',
            },
          ].where((x) => x.isNotEmpty).join(' · '),
          feedUrl: (b['url_rss'] as String)
              .replaceFirst(RegExp('^http://'), 'https://'),
        ),
  ];
}

/// A show's episodes: the feed's, or the audio files in the folder.
Future<List<PodcastEpisode>> episodesOf(PodcastShow s, {http.Client? client}) =>
    s.kind == ShowKind.dir
        ? Future(() => folderEpisodes(s.feedUrl))
        : loadEpisodes(s.feedUrl, client: client);

const _audioExt = {
  '.mp3', '.m4a', '.m4b', '.aac', '.ogg', '.opus', '.flac', '.wav',
};

/// The audio files under [dir], in reading order: "Kapitel 2" before
/// "Kapitel 10".
List<PodcastEpisode> folderEpisodes(String dir) {
  final files = Directory(dir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => _audioExt.contains(p.extension(f.path).toLowerCase()))
      .toList()
    ..sort((a, b) => compareNatural(
        p.relative(a.path, from: dir).toLowerCase(),
        p.relative(b.path, from: dir).toLowerCase()));
  return [
    for (final f in files)
      PodcastEpisode(
        title: p.basenameWithoutExtension(f.path),
        url: Uri.file(f.path).toString(),
      ),
  ];
}

/// Where imported audiobooks live: the app's own documents, so no storage
/// permission and nothing the system clears.
Future<Directory> audiobookLibrary() async =>
    Directory(p.join((await getApplicationDocumentsDirectory()).path, 'hoerbuecher'));

/// Moves the picked files (file_picker's cache copies) into the library under
/// [name] and returns the folder. The same name again adds to that folder.
Future<String> importAudiobook(String name, List<String> paths) async {
  var safe = name.replaceAll(RegExp(r'[^A-Za-z0-9äöüÄÖÜß ._-]'), '_').trim();
  if (safe.isEmpty || safe.startsWith('.')) safe = 'Hörbuch';
  final dir = Directory(p.join((await audiobookLibrary()).path, safe));
  await dir.create(recursive: true);
  for (final src in paths) {
    final dst = p.join(dir.path, p.basename(src));
    try {
      await File(src).rename(dst);
    } on FileSystemException {
      await File(src).copy(dst);
    }
  }
  return dir.path;
}

/// Deletes an imported folder. Only inside the library, never anything else.
Future<void> deleteImported(String dir) async {
  final lib = (await audiobookLibrary()).path;
  if (p.isWithin(lib, dir)) {
    try {
      await Directory(dir).delete(recursive: true);
    } catch (_) {}
  }
}

/// The episodes in a show's feed, newest first as the feed lists them.
Future<List<PodcastEpisode>> loadEpisodes(String feedUrl,
    {http.Client? client}) async {
  final uri = Uri.parse(feedUrl);
  final res = await (client?.get(uri) ?? http.get(uri))
      .timeout(const Duration(seconds: 20));
  if (res.statusCode != 200) {
    throw http.ClientException('HTTP ${res.statusCode}', uri);
  }
  return parseFeed(utf8.decode(res.bodyBytes, allowMalformed: true));
}

List<PodcastEpisode> parseFeed(String xml) {
  final doc = XmlDocument.parse(xml);
  final channelArt = doc
      .findAllElements('itunes:image')
      .firstOrNull
      ?.getAttribute('href');
  final out = <PodcastEpisode>[];
  for (final item in doc.findAllElements('item')) {
    final enc = item.findElements('enclosure').firstOrNull;
    var url = enc?.getAttribute('url');
    final type = enc?.getAttribute('type') ?? 'audio/';
    if (url == null || !type.startsWith('audio')) continue;
    // Android refuses cleartext by default; almost every host serves both.
    if (url.startsWith('http://')) url = 'https://${url.substring(7)}';
    out.add(PodcastEpisode(
      title: item.findElements('title').firstOrNull?.innerText.trim() ?? '',
      url: url,
      duration: parseItunesDuration(
          item.findElements('itunes:duration').firstOrNull?.innerText),
      published: _rfc822(item.findElements('pubDate').firstOrNull?.innerText),
      artwork: item.findElements('itunes:image').firstOrNull?.getAttribute('href') ??
          channelArt,
    ));
  }
  return out;
}

/// `3600`, `59:30` or `1:02:03`.
Duration? parseItunesDuration(String? s) {
  if (s == null) return null;
  final parts = s.trim().split(':').map(int.tryParse).toList();
  if (parts.isEmpty || parts.any((p) => p == null)) return null;
  var secs = 0;
  for (final p in parts) {
    secs = secs * 60 + p!;
  }
  return secs > 0 ? Duration(seconds: secs) : null;
}

const _months = {
  'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6,
  'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
};

/// `Tue, 05 Nov 2024 18:00:00 +0100` → the day; the time is not shown.
DateTime? _rfc822(String? s) {
  final m = RegExp(r'(\d{1,2}) (\w{3}) (\d{4})').firstMatch(s ?? '');
  final mon = _months[m?.group(2)];
  if (m == null || mon == null) return null;
  return DateTime(int.parse(m.group(3)!), mon, int.parse(m.group(1)!));
}
