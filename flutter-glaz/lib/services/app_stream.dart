import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../frame/link.dart';
import '../frame/model.dart';
import '../frame/protocol.dart';
import '../frame/upload.dart';
import '../settings.dart';
import 'glaz_log.dart';

/// The most of an app one piece carries: with its header, under Halo's
/// 4 KB receive buffer, so a piece never waits there for room.
const appCodePiece = 3 * 1024;

/// What starts a MODULE_CALL arg that is a piece of the app, for its
/// stand-in (glaz/glaz_stream.halo.lua): no arg of an app's own does.
const appCodeMark = 0;

/// An app's files as its pieces carry them, one after another: each
/// '>s1s4', its name then its text (ASCII, docs/PROTOCOL.md).
Uint8List appCodeBytes(List<LuaFile> files) {
  final b = BytesBuilder(copy: false);
  for (final (name, text, _) in files) {
    final t = ascii.encode(text);
    b
      ..addByte(name.length)
      ..add(ascii.encode(name))
      ..add([t.length >> 24, t.length >> 16 & 0xFF, t.length >> 8 & 0xFF])
      ..addByte(t.length & 0xFF)
      ..add(t);
  }
  return b.takeBytes();
}

/// How many pieces [code] takes.
int appCodePieces(Uint8List code) =>
    max(1, (code.length + appCodePiece - 1) ~/ appCodePiece);

/// The MODULE_CALL with piece [i] of [code], the app [name]'s
/// ([appCodeBytes]): 'name\n', [appCodeMark], '>HH' piece and the count of
/// pieces, then the piece. [code] null, or [i] past the end: a count of 0,
/// the phone has no such app.
List<int> appCodeMessage(String name, Uint8List? code, int i) {
  final n = code == null ? 0 : appCodePieces(code);
  final count = i < n ? n : 0;
  final from = i * appCodePiece;
  return [
    ...ascii.encode('$name\n'),
    appCodeMark,
    i >> 8 & 0xFF,
    i & 0xFF,
    count >> 8,
    count & 0xFF,
    if (count > 0)
      ...code!.sublist(from, min(from + appCodePiece, code.length)),
  ];
}

/// Halo's thin client (docs/HALO.md, "Thin client"): the apps it does not
/// keep in its file system stay on the phone, and Upload leaves a stub in
/// their place (appStub, upload.dart). When one is opened, the glasses ask
/// for it piece by piece (APP_FETCH); each piece goes to its stand-in as
/// a MODULE_CALL, and the glasses hold the app in memory while it runs.
///
/// Any Halo app can be streamed: the glasses run it as they would have
/// from a file, so a new one needs nothing here.
class AppStream {
  AppStream(this.link, this.settings, {AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final FrameLink link;
  final Settings settings;
  final AssetBundle _bundle;

  /// The bytes each Halo app takes, minified ([appSizes]).
  Map<String, int> sizes = const {};

  /// The app last sent and its [appCodeBytes]: asked for again piece by
  /// piece.
  (String, Uint8List)? _code;

  Future<void> load() async {
    sizes = await appSizes(_bundle, GlassesModel.halo);
  }

  void attach() {
    link.events.listen((m) {
      if (m.isNotEmpty && m[0] == appFetch) onFetch(m);
    });
  }

  /// Whether Halo keeps [module] in its file system at the next Upload.
  bool kept(String module) =>
      keptOnHalo(module, sizes, settings.keepOnGlasses(module));

  /// [0x33, piece (2), name...]: answered with that piece.
  @visibleForTesting
  Future<void> onFetch(List<int> m) async {
    final code = await codeFor(m);
    if (code == null) return;
    await link.send(moduleCall, code, log: false);
  }

  /// The answer to APP_FETCH [m]; null for one too short to be one.
  @visibleForTesting
  Future<List<int>?> codeFor(List<int> m) async {
    if (m.length < 4) return null;
    final i = m[1] << 8 | m[2];
    final name = ascii.decode(m.sublist(3), allowInvalid: true);
    Uint8List? code;
    if (sizes.containsKey(name)) {
      if (_code?.$1 != name) {
        final files = await appFiles(_bundle, name, GlassesModel.halo);
        _code = (name, appCodeBytes(files));
      }
      code = _code!.$2;
    }
    if (i == 0) {
      glazLog(
        LogKind.message,
        code == null
            ? 'APP_FETCH $name: no such app'
            : 'APP_FETCH $name: ${code.length} B in '
                  '${appCodePieces(code)} pieces',
        problem: code == null,
      );
    }
    return appCodeMessage(name, code, i);
  }
}
