import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:glaz/frame/lua_min.dart';

void main() {
  test('comments go, strings and line breaks stay', () {
    const src = '''
-- a comment
local clock = '--:--'   -- not a comment inside the string
local s = "a -- b"
local long = [[
  -- this is a string, kept as is
]]
--[[ a long
comment ]] local x = 137
  local y = 2 --[==[ ]] still a comment ]==]
''';
    final min = minifyLua(src);
    expect(min.split('\n').length, src.split('\n').length);
    expect(min, contains("local clock='--:--'"));
    expect(min, contains('local s="a -- b"'));
    expect(min, contains('  -- this is a string, kept as is'));
    expect(min, isNot(contains('a comment')));
    expect(min, isNot(contains('still a comment')));
    expect(min.split('\n')[7], 'local x=137');
    expect(min.split('\n')[8], 'local y=2');
  });

  test('blanks go between tokens, but where Lua needs them', () {
    String line(String s) => minifyLua(s).trimRight();
    expect(line('local x = f(a, b) .. "c d"'), 'local x=f(a,b).."c d"');
    expect(
      line('if a and not b then return - 1 end'),
      'if a and not b then return-1 end',
    );
    // a number before .., a dot before a number or a dot
    expect(line('s = 1 .. x'), 's=1 ..x');
    expect(line('s = 0x1F .. x'), 's=0x1F ..x');
    expect(line('s = 1.5 .. x'), 's=1.5 ..x');
    expect(line('s = 1e-5 .. x'), 's=1e-5 ..x');
    expect(line('s = t.e1 .. x1 .. y'), 's=t.e1..x1..y');
    expect(line('s = x .. .5'), 's=x.. .5');
    expect(line('s = a .. ...'), 's=a.. ...');
    // two minuses would start a comment, [ [ or [ = a long bracket
    expect(line('y = a - -b'), 'y=a- -b');
    expect(line('y = t[ [[k]] ]'), 'y=t[ [[k]]]');
    expect(line('y = t[ [=[k]=] ]'), 'y=t[ [=[k]=]]');
    // a comment between two names still parts them
    expect(line('local a--[[ ]]b = 1'), 'local a b=1');
    expect(line("print 'x'"), "print'x'");
    expect(line('a\t=\tb'), 'a=b');
  });

  test('a long line is broken at a blank between tokens', () {
    final src = '${List.filled(30, 'local abc = 1').join(' ')}\n';
    final min = minifyLua(src, maxLine: 100);
    for (final l in min.split('\n')) {
      expect(l.length, lessThanOrEqualTo(110));
    }
    expect(min.split('\n').length, greaterThan(3));
    expect(min.replaceAll(RegExp(r'\s'), ''), 'localabc=1' * 30);
  });

  // The real proof: Lua compiles each minified file to exactly the bytecode
  // of the original, its line numbers too (not stripped). Needs lua 5.4 on
  // PATH (the devenv shell has it).
  test('every Lua file compiles to the same bytecode, minified', () async {
    final lua = await Process.run('lua', [
      '-v',
    ]).catchError((_) => ProcessResult(0, 1, '', ''));
    if (lua.exitCode != 0 || !'${lua.stdout}${lua.stderr}'.contains('5.4')) {
      markTestSkipped('no lua 5.4 on PATH');
      return;
    }
    final dir = Directory.systemTemp.createTempSync('glaz_min');
    final files = [
      for (final d in ['glaz', 'apps', 'lib'])
        ...Directory('assets/lua/$d')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.lua')),
    ];
    for (final f in files) {
      final name = f.path.split('/').last;
      File('${dir.path}/$name').writeAsStringSync(f.readAsStringSync());
      File('${dir.path}/$name.min')
          .writeAsStringSync(minifyLua(f.readAsStringSync()));
    }
    // Files with lines too long for the glasses to read whole get extra
    // line breaks (lib/*.min.lua): there the line numbers inside differ,
    // so they only have to load. Every other file must match exactly.
    const check = r'''
local dir, bad = arg[1], {}
for name in io.popen('ls ' .. dir):lines() do
  if not name:match('%.min$') then
    local src = io.open(dir .. '/' .. name):read('a')
    local min = io.open(dir .. '/' .. name .. '.min'):read('a')
    local a = assert(load(src, '=' .. name))
    local b, err = load(min, '=' .. name)
    local wrapped = false
    for l in src:gmatch('[^\n]*') do if #l > 400 then wrapped = true end end
    for l in min:gmatch('[^\n]*') do
      if #l > 500 then bad[#bad + 1] = name .. ' (a line over 500)' end
    end
    if not b then
      bad[#bad + 1] = name .. ' (' .. err .. ')'
    elseif not wrapped and string.dump(a) ~= string.dump(b) then
      bad[#bad + 1] = name
    end
  end
end
print(table.concat(bad, ' '))
''';
    final r = await Process.run('lua', ['-e', check, '-', dir.path]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect('${r.stdout}'.trim(), '', reason: 'differ: ${r.stdout}');
    expect(files.length, greaterThan(15));
  });
}
