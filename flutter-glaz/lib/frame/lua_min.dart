/// Shrinks Lua source for the glasses: comments out, each line's leading
/// and trailing blanks, and the blanks between tokens that Lua does not
/// need (`local x = f(a, b)` becomes `local x=f(a,b)`). Every line break
/// stays, so line N here is line N in the repository: the compiled code,
/// line numbers and all, is byte for byte the same (test/lua_min_test.dart),
/// and a line number in an error on the glasses points at the right line.
/// Halo keeps the text in a file system of 1 KB blocks (docs/HALO.md), and
/// the phone streams it its big apps as text, so every byte counts there.
///
/// It matters for more than upload time. Frame's require() reads the whole
/// file into memory before compiling it (lua_file_require in the firmware's
/// file.c), so comments cost heap at the worst moment: glaz.lua with
/// its comments ran the glasses out of memory on start. Strings, including
/// long [[ ]] and [==[ ]==] ones, are copied untouched: '--:--' in a string
/// is not a comment.
///
/// A line longer than [maxLine] is broken at a blank, or after , ; ( ) { },
/// outside any string:
/// the glasses read a file a line at a time, at most 512 bytes a read
/// (LUAL_BUFFERSIZE on their 32-bit build), and compiling on them goes
/// through those reads (upload.dart). Only already-minified one-line files
/// (lib/*.min.lua) have such lines.
String minifyLua(String src, {int maxLine = 400}) {
  final out = StringBuffer();
  final line = StringBuffer();
  var i = 0;
  final n = src.length;
  // blanks (or a comment) seen since the last token, not written yet
  var gap = false;
  // the last character written, and whether the name or number it ends
  // is a number
  var last = '';
  var number = false;

  void endLine() {
    out.writeln(line.toString().trim());
    line.clear();
    gap = false;
    last = '';
  }

  // The next token starts with [next]: the gap before it is written only
  // where Lua needs it, or broken into a line break on a long line.
  void token(String next) {
    if (gap && last.isNotEmpty) {
      if (line.length >= maxLine) {
        endLine();
      } else if (_needsBlank(last, number, next)) {
        line.write(' ');
      }
      last = ' ';
    }
    gap = false;
  }

  void write(String s) {
    if (s.length == 1 && _word(s) && !_word(last)) number = _digit(s);
    line.write(s);
    last = s[s.length - 1];
  }

  // Length of a long bracket's '=' run at [at] ('[' then '='* then '['),
  // or -1 when there is none.
  int longLevel(int at) {
    if (at >= n || src[at] != '[') return -1;
    var j = at + 1;
    while (j < n && src[j] == '=') {
      j++;
    }
    return j < n && src[j] == '[' ? j - at - 1 : -1;
  }

  // Index just past the long bracket closing level [level], from [from].
  int longEnd(int from, int level) {
    final close = ']${'=' * level}]';
    final k = src.indexOf(close, from);
    return k < 0 ? n : k + close.length;
  }

  while (i < n) {
    final c = src[i];
    if (c == '-' && i + 1 < n && src[i + 1] == '-') {
      // a comment: long, to its closing bracket; short, to the end of line
      final level = longLevel(i + 2);
      if (level >= 0) {
        final end = longEnd(i + 2 + level + 2, level);
        // a long comment may span lines; keep each break it held
        for (final ch in src.substring(i, end).split('')) {
          if (ch == '\n') endLine();
        }
        i = end;
      } else {
        while (i < n && src[i] != '\n') {
          i++;
        }
      }
      gap = true; // `a--[[ ]]b` is `a b`
      continue;
    }
    if (c == '[') {
      final level = longLevel(i);
      if (level >= 0) {
        // a long string: verbatim, line breaks and all
        final end = longEnd(i + level + 2, level);
        token(c);
        write(src.substring(i, end));
        i = end;
        continue;
      }
    }
    if (c == '"' || c == "'") {
      // a short string: to the matching quote, minding escapes
      var j = i + 1;
      while (j < n && src[j] != c && src[j] != '\n') {
        j += src[j] == '\\' ? 2 : 1;
      }
      final end = j < n && src[j] == c ? j + 1 : j;
      token(c);
      write(src.substring(i, end));
      i = end;
      continue;
    }
    if (c == '\n') {
      endLine();
      i++;
      continue;
    }
    if (' \t\r\f\v'.contains(c)) {
      gap = true; // a blank between tokens: a line break is just as good
    } else {
      token(c);
      write(c);
      // or right after punctuation that ends a token, for lines with no
      // blank to break at; to Lua a line break is only white space
      if (line.length >= maxLine && ',;(){}'.contains(c)) endLine();
    }
    i++;
  }
  if (line.isNotEmpty) endLine();
  return out.toString();
}

bool _word(String c) => c.length == 1 && RegExp(r'[A-Za-z0-9_]').hasMatch(c);

bool _digit(String c) => c.length == 1 && RegExp(r'[0-9]').hasMatch(c);

/// Whether a blank between a token ending in [a] ([number]: a number does)
/// and one starting with [b] must stay: two names or numbers (`local x`,
/// `1 and`); a number before a dot (`1 ..x`, `0xF ..x`: `1..x` is a
/// malformed number); a dot before a dot or a digit (`.. .5`); `[` before
/// `[` or `=` (`t[ [[k]] ]`, a long bracket otherwise); and two operator
/// characters that would make another operator (`- -x`, a comment
/// otherwise; `< =`, `/ /`, `: :`).
bool _needsBlank(String a, bool number, String b) {
  if (_word(a)) return _word(b) || (number && b == '.');
  if (a == '.') return b == '.' || _digit(b);
  if (a == '[') return b == '[' || b == '=';
  if (a == b) return '-=<>/:~'.contains(a);
  return b == '=' && '<>~'.contains(a);
}
