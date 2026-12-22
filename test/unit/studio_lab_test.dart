// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 TUTODECODE Association <contact@tutodecode.org>
//
// Un cours écrit par TDC Studio avec un lab s'ouvre et se joue.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/core/services/tdc_dsl_parser.dart';
import 'package:tutodecode/core/services/tdc_studio_document.dart';
import 'package:tutodecode/features/courses/data/course_repository.dart';

void main() {
  test('cours TDC Studio avec lab', () {
    final src = File('test/fixtures/studio-lab.tdc').readAsStringSync();
    final doc = TdcStudioDocument.inspect(src);
    expect(doc.accepted, isTrue, reason: doc.rejection);

    final lab = Course.fromMap(TdcDslParser.parse(src)).labs.single;
    expect(lab.title, 'Lab');
    expect(lab.dirs, ['~/a', '~/b']);
    expect(lab.files.first.content, 'a\n    b\t"""c""" \\ \${X} é\r\n');
    expect(lab.files.first.mode, 416); // 0640
    expect(lab.steps.single.checks, hasLength(8));

    final shell = lab.createShell();
    final held = {
      for (final c in lab.steps.single.checks) c.kind: c.holds(shell, ['ls -l'])
    };
    expect(held, {
      'exists': true,
      'dir': false,
      'missing': false,
      'contains': true,
      'notcontains': false,
      'mode': true,
      'cwd': false,
      'ran': true,
    });
  });
}
