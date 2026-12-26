// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Network code must go through NetworkPolicy. This test finds every raw
// network call in lib/ and fails unless the code that reaches it asks the
// policy first:
// - the enclosing function calls NetworkPolicy.check/ensure/resolve/checkPeer
//   (or a private helper of the same file that does) before the call; or
// - the enclosing function is private and every use of it in the file is
//   gated in the same way.
// Functions are found by indentation, which `dart format` (enforced by CI)
// makes reliable: top-level declarations start in column 0, class members in
// column 2.
//
// It also checks that markdown views never load images and that no network
// package beyond `http` is used.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// The policy itself: resolve() checks before its lookup; connect(), post()
/// and httpClient() only take addresses returned by resolve().
const _policyFile = 'lib/core/security/network_policy.dart';

/// Process calls: local system commands only, no network tool.
const _processAllowed = <String>{
  'lib/features/tools/services/anonymity_service.dart',
  // Relance l'application elle-même après un changement d'icône : le seul
  // binaire lancé est Platform.resolvedExecutable, sans argument ajouté.
  'lib/core/widgets/restart_widget.dart',
};

/// Packages that can reach the network. Only `http` may be a dependency.
const _networkPackages = <String>[
  'http',
  'dio',
  'web_socket_channel',
  'cached_network_image',
  r'url_launcher\w*',
  r'webview_flutter\w*',
  r'flutter_inappwebview\w*',
  r'firebase\w*',
  r'sentry\w*',
  'google_fonts',
  'flutter_cache_manager',
  'socket_io_client',
  r'supabase\w*',
  'appwrite',
  r'posthog\w*',
  r'mixpanel\w*',
  r'amplitude\w*',
  r'bugsnag\w*',
  r'datadog\w*',
];

final _rawNetwork = RegExp(
  r'(?<![A-Za-z0-9_])('
  r'(Raw)?(Secure)?Socket\s*\.\s*(connect|startConnect)|'
  r'(Raw)?(Secure)?ServerSocket\s*\.\s*bind|'
  r'RawDatagramSocket\s*\.\s*bind|'
  r'HttpServer\s*\.\s*(bind|bindSecure)|'
  r'InternetAddress\s*\.\s*lookup|'
  r'WebSocket\s*\.\s*connect|'
  r'http\s*\.\s*(get|post|put|patch|delete|head|read|readBytes|send|Client\s*\(|Request\s*\()|'
  r'IOClient\s*\(|HttpClient\s*\(|'
  r'NetworkPolicy\s*\.\s*(connect|post|httpClient)\s*\(|'
  r'Image\s*\.\s*network|NetworkImage\s*\(|'
  r'CachedNetworkImage(Provider)?\s*\(|'
  r'FadeInImage\s*\.\s*(network|assetNetwork)|'
  r'SvgPicture\s*\.\s*network|'
  r'launchUrl(String)?\s*\('
  r')|\.\s*reverse\s*\(',
);

final _gateCall =
    RegExp(r'\bNetworkPolicy\s*\.\s*(check|ensure|resolve|checkPeer)\s*\(');

final _process = RegExp(r'Process\s*\.\s*(run|start|runSync)\s*\(');

final _typeDecl = RegExp(
  r'^((abstract|base|final|sealed|interface|mixin)\s+)*'
  r'(class|mixin|extension|enum)\b',
);

Iterable<File> _dartFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

String _rel(File f) => f.path.replaceAll(r'\', '/');

/// Source without full-line comments and multi-line string contents, which
/// may start a line in column 0 (offsets and line numbers are kept).
String _strip(String src) => src
    .split('\n')
    .map((l) => l.trimLeft().startsWith('//') ? ' ' * l.length : l)
    .join('\n')
    .replaceAllMapped(
      RegExp(r"'''[\s\S]*?'''" '|' r'"""[\s\S]*?"""'),
      (m) => m[0]!.replaceAll(RegExp(r'[^\n]'), ' '),
    );

int _line(String src, int offset) =>
    '\n'.allMatches(src.substring(0, offset)).length + 1;

class _Member {
  _Member(this.name, this.start);
  final String name;
  final int start;
  int end = 0;
}

/// Top-level declarations and class members, in source order.
List<_Member> _members(String code) {
  final members = <_Member>[];
  var inType = false;
  var offset = 0;
  for (final line in code.split('\n')) {
    final text = line.trimLeft();
    final indent = line.length - text.length;
    final opens = text.isNotEmpty && !RegExp(r'^[})\]@]').hasMatch(text);
    if (indent == 0 && text.isNotEmpty) {
      if (text.startsWith('}')) {
        inType = false;
      } else if (_typeDecl.hasMatch(text)) {
        inType = true;
      } else if (opens &&
          !RegExp(r'^(import|export|part|library)\b').hasMatch(text)) {
        members.add(_Member(_name(text), offset));
      }
    } else if (indent == 2 && inType && opens) {
      members.add(_Member(_name(text), offset));
    }
    offset += line.length + 1;
  }
  for (var i = 0; i < members.length; i++) {
    members[i].end =
        i + 1 < members.length ? members[i + 1].start : code.length;
  }
  return members;
}

String _name(String header) {
  final getter = RegExp(r'\b[gs]et\s+(\w+)').firstMatch(header);
  if (getter != null) return getter.group(1)!;
  final fn = RegExp(r'(\w+)\s*(<[^()]*>)?\s*\(').firstMatch(header);
  return fn?.group(1) ?? '';
}

/// Raw network calls in [code] that no policy check reaches, as
/// `path:line`.
List<String> ungatedCalls(String path, String code) {
  code = _strip(code);
  final members = _members(code);
  // Private helpers of this file that ask the policy.
  final helpers = {
    for (final m in members)
      if (m.name.startsWith('_') &&
          _gateCall.hasMatch(code.substring(m.start, m.end)))
        m.name,
  };

  _Member? enclosing(int offset) {
    _Member? found;
    for (final m in members) {
      if (m.start > offset) break;
      found = m;
    }
    return found;
  }

  bool gated(int offset, int depth) {
    final m = enclosing(offset);
    if (m == null) return false;
    final before = code.substring(m.start, offset);
    if (_gateCall.hasMatch(before)) return true;
    for (final h in helpers) {
      if (h != m.name && RegExp('\\b$h\\s*\\(').hasMatch(before)) return true;
    }
    if (!m.name.startsWith('_') || depth > 5) return false;
    final uses = [
      for (final u in RegExp('(?<![\\w\$])${m.name}\\b').allMatches(code))
        if (u.start < m.start || u.start >= m.end) u.start,
    ];
    return uses.isNotEmpty && uses.every((u) => gated(u, depth + 1));
  }

  return [
    for (final call in _rawNetwork.allMatches(code))
      if (!gated(call.start, 0)) '$path:${_line(code, call.start)}',
  ];
}

void main() {
  group('the gate finder', () {
    String cls(String body) => 'class A {\n$body}\n';

    test('reports a call without a policy check', () {
      expect(
        ungatedCalls(
          'a.dart',
          cls('  Future<void> f() async {\n'
              "    await Socket.connect('h', 1);\n"
              '  }\n'),
        ),
        ['a.dart:3'],
      );
    });

    test('reports a check placed after the call', () {
      expect(
        ungatedCalls(
          'a.dart',
          cls('  Future<void> f() async {\n'
              "    await Socket.connect('h', 1);\n"
              '    await NetworkPolicy.ensure(NetKind.local);\n'
              '  }\n'),
        ),
        hasLength(1),
      );
    });

    test('accepts a check in the same function', () {
      expect(
        ungatedCalls(
          'a.dart',
          cls('  Future<void> f() async {\n'
              '    await NetworkPolicy.ensure(NetKind.local);\n'
              '    final c = HttpClient();\n'
              '  }\n'),
        ),
        isEmpty,
      );
    });

    test('accepts a private helper that asks the policy', () {
      expect(
        ungatedCalls(
          'a.dart',
          cls('  Future<void> _allowed() =>\n'
              '      NetworkPolicy.ensure(NetKind.internet);\n'
              '\n'
              '  Future<void> f() async {\n'
              '    await _allowed();\n'
              "    await http.get(Uri.parse('x'));\n"
              '  }\n'),
        ),
        isEmpty,
      );
    });

    test('a private function is gated only when every caller is', () {
      const helper = '  Future<void> _probe() async {\n'
          "    await Socket.connect('h', 1);\n"
          '  }\n';
      expect(
        ungatedCalls(
          'a.dart',
          cls('$helper'
              '  Future<void> f() async {\n'
              '    await NetworkPolicy.ensure(NetKind.local);\n'
              '    await _probe();\n'
              '  }\n'),
        ),
        isEmpty,
      );
      expect(
        ungatedCalls(
          'a.dart',
          cls('$helper'
              '  Future<void> f() async {\n'
              '    await NetworkPolicy.ensure(NetKind.local);\n'
              '    await _probe();\n'
              '  }\n'
              '  Future<void> g() async {\n'
              '    await _probe();\n'
              '  }\n'),
        ),
        ['a.dart:3'],
      );
    });

    test('a public function needs its own check', () {
      expect(
        ungatedCalls(
          'a.dart',
          cls('  Future<void> probe() async {\n'
              "    await Socket.connect('h', 1);\n"
              '  }\n'
              '  Future<void> f() async {\n'
              '    await NetworkPolicy.ensure(NetKind.local);\n'
              '    await probe();\n'
              '  }\n'),
        ),
        hasLength(1),
      );
    });

    test('top-level functions are members too', () {
      expect(
        ungatedCalls(
          'a.dart',
          'Future<void> f() async {\n'
              "  await InternetAddress.lookup('h');\n"
              '}\n',
        ),
        ['a.dart:2'],
      );
    });

    test('a multi-line string does not end the function', () {
      expect(
        ungatedCalls(
          'a.dart',
          cls('  Future<void> f() async {\n'
              '    await NetworkPolicy.ensure(NetKind.local);\n'
              "    final s = '''\n"
              'text in column 0\n'
              "''';\n"
              '    final c = HttpClient();\n'
              '  }\n'),
        ),
        isEmpty,
      );
    });

    test('commented-out calls are ignored', () {
      expect(
        ungatedCalls(
          'a.dart',
          cls('  void f() {\n'
              "    // Socket.connect('h', 1);\n"
              '  }\n'),
        ),
        isEmpty,
      );
    });
  });

  test('every network call in lib/ is gated by NetworkPolicy', () {
    final offenders = [
      for (final f in _dartFiles())
        if (_rel(f) != _policyFile)
          ...ungatedCalls(_rel(f), f.readAsStringSync()),
    ];
    expect(
      offenders,
      isEmpty,
      reason: 'Check NetworkPolicy (lib/core/security/network_policy.dart) '
          'before opening a socket or sending a request.',
    );
  });

  test('the http package is only imported as `http`', () {
    final import = RegExp(
      r'''^\s*import\s+['"]package:http/[^'"]+['"]\s*([^;]*);''',
      multiLine: true,
    );
    final offenders = [
      for (final f in _dartFiles())
        for (final m in import.allMatches(f.readAsStringSync()))
          if (m.group(1)!.trim() != 'as http') _rel(f),
    ];
    expect(offenders, isEmpty,
        reason: 'Another prefix would hide its calls from this test');
  });

  test('pubspec has no network or telemetry packages beyond http', () {
    final denied = RegExp(
      '^\\s{2}(${_networkPackages.where((p) => p != 'http').join('|')})\\s*:',
      multiLine: true,
    );
    final found = [
      for (final m
          in denied.allMatches(File('pubspec.yaml').readAsStringSync()))
        m.group(1),
    ];
    expect(found, isEmpty);
  });

  test('Process calls only appear in the anonymity tool', () {
    final offenders = [
      for (final f in _dartFiles())
        if (_process.hasMatch(_strip(f.readAsStringSync())) &&
            !_processAllowed.contains(_rel(f)))
          _rel(f),
    ];
    expect(offenders, isEmpty,
        reason: 'Process.run/start: local system commands only, reviewed');
  });

  test('listed files still exist', () {
    for (final rel in [..._processAllowed, _policyFile]) {
      expect(File(rel).existsSync(), isTrue, reason: '$rel is gone');
    }
  });

  test('every markdown view blocks images', () {
    final view = RegExp(r'(?<![A-Za-z0-9_])Markdown(Body)?\(');
    final offenders = <String>[];
    for (final f in _dartFiles()) {
      final src = _strip(f.readAsStringSync());
      for (final m in view.allMatches(src)) {
        // Take the argument list of the constructor call.
        var depth = 0;
        var end = m.end - 1;
        for (; end < src.length; end++) {
          if (src[end] == '(') depth++;
          if (src[end] == ')' && --depth == 0) break;
        }
        final args = src.substring(m.end, end);
        if (!RegExp(r'imageBuilder:\s*blockedMarkdownImage\s*[,)]')
            .hasMatch('$args)')) {
          offenders.add('${_rel(f)}:${_line(src, m.start)}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Set imageBuilder: blockedMarkdownImage '
          '(lib/widgets/blocked_markdown_image.dart) on every markdown view.',
    );
  });
}
