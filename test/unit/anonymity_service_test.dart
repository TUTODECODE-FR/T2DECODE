// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/tools/services/anonymity_service.dart';

void main() {
  final calls = <List<String>>[];
  final passwords = <String?>[];
  late int Function(List<String> cmd) exitFor;

  setUp(() {
    calls.clear();
    passwords.clear();
    exitFor = (_) => 0;
    AnonymityService.sudoRunner = (cmd, password) async {
      calls.add(cmd);
      passwords.add(password);
      return ProcessResult(0, exitFor(cmd), '', exitFor(cmd) == 0 ? '' : 'err');
    };
  });

  tearDown(AnonymityService.resetSudoRunner);

  group('Linux privileged steps run as argv, without helper files', () {
    test(
      'hostname fallback writes /etc/hostname and /etc/hosts directly',
      () async {
        exitFor = (cmd) => cmd.first == 'hostnamectl' ? 1 : 0;

        final r = await AnonymityService.changeHostname(
          'lab-host-01',
          sudoPassword: ' pass word ',
        );

        expect(r.success, isTrue);
        expect(calls, [
          ['hostnamectl', 'set-hostname', 'lab-host-01'],
          ['hostname', 'lab-host-01'],
          [
            'sh',
            '-c',
            'printf "%s\\n" "\$1" > /etc/hostname',
            'sh',
            'lab-host-01',
          ],
          ['sed', '-i', 's/127.0.1.1.*/127.0.1.1\tlab-host-01/', '/etc/hosts'],
        ]);
        expect(passwords, everyElement(' pass word '));
        for (final cmd in calls) {
          expect(
            cmd.any((a) => a.startsWith('/tmp/')),
            isFalse,
            reason: 'privileged steps take no helper-file arguments: $cmd',
          );
        }
      },
      skip: !Platform.isLinux,
    );

    test('hostnamectl path only updates /etc/hosts after it', () async {
      final r = await AnonymityService.changeHostname('lab-host-02');

      expect(r.success, isTrue);
      expect(calls, [
        ['hostnamectl', 'set-hostname', 'lab-host-02'],
        ['sed', '-i', 's/127.0.1.1.*/127.0.1.1\tlab-host-02/', '/etc/hosts'],
      ]);
    }, skip: !Platform.isLinux);

    test('disable IPv6 runs two sysctl calls', () async {
      final r = await AnonymityService.disableIPv6(sudoPassword: 'pw');

      expect(r.success, isTrue);
      expect(calls, [
        ['sysctl', '-w', 'net.ipv6.conf.all.disable_ipv6=1'],
        ['sysctl', '-w', 'net.ipv6.conf.default.disable_ipv6=1'],
      ]);
    }, skip: !Platform.isLinux);

    test('disable IPv6 fails when one sysctl call fails', () async {
      exitFor = (cmd) => cmd.last.contains('default') ? 1 : 0;

      final r = await AnonymityService.disableIPv6();

      expect(r.success, isFalse);
      expect(calls, hasLength(2));
    }, skip: !Platform.isLinux);

    test('disable IPv6 stops after the first failed call', () async {
      exitFor = (cmd) => cmd.last.contains('.all.') ? 1 : 0;

      final r = await AnonymityService.disableIPv6(sudoPassword: 'pw');

      expect(r.success, isFalse);
      expect(r.error, 'err');
      expect(calls, [
        ['sysctl', '-w', 'net.ipv6.conf.all.disable_ipv6=1'],
      ]);
    }, skip: !Platform.isLinux);
  });

  group('sudo password field', () {
    test('an empty or blank field means no password', () {
      expect(AnonymityService.sudoPasswordFromInput(''), isNull);
      expect(AnonymityService.sudoPasswordFromInput('   '), isNull);
      expect(AnonymityService.sudoPasswordFromInput(' \t\n'), isNull);
    });

    test('a password is kept exactly as typed', () {
      expect(AnonymityService.sudoPasswordFromInput('pw'), 'pw');
      expect(
        AnonymityService.sudoPasswordFromInput(' pass word '),
        ' pass word ',
      );
    });
  });
}
