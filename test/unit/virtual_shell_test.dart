// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:tutodecode/features/lab/services/virtual_shell.dart';

void main() {
  late VirtualShell shell;

  setUp(() {
    shell = VirtualShell();
  });

  group('VirtualFileSystem', () {
    test('default filesystem has essential directories', () {
      expect(shell.fs.isDir('/home/admin'), true);
      expect(shell.fs.isDir('/etc'), true);
      expect(shell.fs.isDir('/var/log'), true);
      expect(shell.fs.isDir('/proc'), true);
    });

    test('default filesystem has config files', () {
      expect(shell.fs.isFile('/etc/hostname'), true);
      expect(shell.fs.isFile('/etc/passwd'), true);
      expect(shell.fs.readFile('/etc/hostname'), 't2decode');
    });
  });

  group('Navigation', () {
    test('pwd returns home by default', () {
      expect(shell.execute('pwd'), ['/home/admin']);
    });

    test('cd changes directory', () {
      shell.execute('cd /etc');
      expect(shell.execute('pwd'), ['/etc']);
    });

    test('cd to nonexistent directory fails', () {
      final result = shell.execute('cd /nonexistent');
      expect(result.first, contains('No such file or directory'));
    });

    test('cd with no args goes home', () {
      shell.execute('cd /etc');
      shell.execute('cd');
      expect(shell.execute('pwd'), ['/home/admin']);
    });

    test('cd .. navigates up', () {
      shell.execute('cd /home/admin/Documents');
      shell.execute('cd ..');
      expect(shell.execute('pwd'), ['/home/admin']);
    });

    test('cd ~ resolves to home', () {
      shell.execute('cd /etc');
      shell.execute('cd ~');
      expect(shell.execute('pwd'), ['/home/admin']);
    });
  });

  group('File operations', () {
    test('ls lists directory contents', () {
      final result = shell.execute('ls /etc');
      expect(result.first, contains('hostname'));
      expect(result.first, contains('passwd'));
    });

    test('ls -la shows hidden files', () {
      final result = shell.execute('ls -la');
      expect(result.any((l) => l.contains('.bashrc')), true);
      expect(result.any((l) => l.contains('.ssh')), true);
    });

    test('cat reads file content', () {
      final result = shell.execute('cat /etc/hostname');
      expect(result.first, 't2decode');
    });

    test('cat nonexistent file fails', () {
      final result = shell.execute('cat /no/such/file');
      expect(result.first, contains('No such file or directory'));
    });

    test('touch creates empty file', () {
      shell.execute('touch /tmp/test.txt');
      expect(shell.fs.isFile('/tmp/test.txt'), true);
      expect(shell.fs.readFile('/tmp/test.txt'), '');
    });

    test('mkdir creates directory', () {
      shell.execute('mkdir /tmp/mydir');
      expect(shell.fs.isDir('/tmp/mydir'), true);
    });

    test('rm removes file', () {
      shell.execute('touch /tmp/todelete');
      shell.execute('rm /tmp/todelete');
      expect(shell.fs.exists('/tmp/todelete'), false);
    });

    test('rm -r removes directory', () {
      shell.execute('mkdir /tmp/rmdir');
      shell.execute('touch /tmp/rmdir/file.txt');
      shell.execute('rm -r /tmp/rmdir');
      expect(shell.fs.exists('/tmp/rmdir'), false);
    });

    test('cp copies file', () {
      shell.execute('cp /etc/hostname /tmp/hostname-copy');
      expect(shell.fs.readFile('/tmp/hostname-copy'), 't2decode');
    });

    test('mv moves file', () {
      shell.execute('touch /tmp/moveme');
      shell.execute('mv /tmp/moveme /tmp/moved');
      expect(shell.fs.exists('/tmp/moveme'), false);
      expect(shell.fs.exists('/tmp/moved'), true);
    });
  });

  group('Text processing', () {
    test('head shows first N lines', () {
      final result = shell.execute('head -n 1 /etc/passwd');
      expect(result.length, 1);
      expect(result.first, contains('root'));
    });

    test('tail shows last N lines', () {
      final result = shell.execute('tail -n 1 /etc/passwd');
      expect(result.length, 1);
      expect(result.first, contains('nobody'));
    });

    test('wc counts lines/words/bytes', () {
      final result = shell.execute('wc /etc/hostname');
      expect(result.first, contains('1'));
      expect(result.first, contains('hostname'));
    });

    test('wc -l counts lines only', () {
      final result = shell.execute('wc -l /etc/passwd');
      expect(result.first, contains('3'));
    });

    test('grep finds matching lines', () {
      final result = shell.execute('grep root /etc/passwd');
      expect(result.every((l) => l.contains('root')), true);
      expect(result.isNotEmpty, true);
    });

    test('grep -r searches recursively', () {
      final result = shell.execute('grep -r admin /etc');
      expect(result.isNotEmpty, true);
    });

    test('find locates files by name', () {
      final result = shell.execute('find /etc -name hostname');
      expect(result, contains('/etc/hostname'));
    });

    test('find lists all files without name', () {
      final result = shell.execute('find /etc');
      expect(result, contains('/etc/hostname'));
      expect(result.length, greaterThan(1));
    });

    test('grep with invalid regex returns error', () {
      final result = shell.execute('grep [invalid /etc/hostname');
      expect(result.first, contains('invalid regular expression'));
    });
  });

  group('Pipes', () {
    test('cat | grep filters content', () {
      final result = shell.execute('cat /etc/passwd | grep root');
      expect(result.every((l) => l.contains('root')), true);
    });

    test('cat | head limits output', () {
      final result = shell.execute('cat /etc/passwd | head -n 1');
      expect(result.length, 1);
    });

    test('cat | wc -l counts piped lines', () {
      final result = shell.execute('cat /etc/passwd | wc -l');
      expect(result.first, '3');
    });

    test('cat | sort sorts output', () {
      shell.fs.write('/tmp/unsorted', 'banana\napple\ncherry');
      final result = shell.execute('cat /tmp/unsorted | sort');
      expect(result, ['apple', 'banana', 'cherry']);
    });

    test('malformed pipes return syntax error', () {
      final result = shell.execute('cat /etc/passwd |  | grep');
      expect(result.first, contains("syntax error near unexpected token '|'"));
    });
  });

  group('Redirection', () {
    test('echo > file writes to file', () {
      shell.execute('echo Hello World > /tmp/out.txt');
      expect(shell.fs.readFile('/tmp/out.txt'), 'Hello World');
    });

    test('malformed redirection returns syntax error', () {
      final result = shell.execute('echo Hello >  >  >');
      expect(result.first,
          contains("syntax error near unexpected token 'newline'"));
    });
  });

  group('System commands', () {
    test('whoami returns current user', () {
      expect(shell.execute('whoami'), ['admin']);
    });

    test('hostname returns hostname', () {
      expect(shell.execute('hostname'), ['t2decode']);
    });

    test('id returns user info', () {
      final result = shell.execute('id');
      expect(result.first, contains('uid=1000'));
      expect(result.first, contains('admin'));
    });

    test('uname -a returns kernel info', () {
      final result = shell.execute('uname -a');
      expect(result.first, contains('Linux'));
      expect(result.first, contains('t2decode'));
    });

    test('ps aux lists all processes', () {
      final result = shell.execute('ps aux');
      expect(result.length, greaterThan(5));
      expect(result.first, contains('USER'));
      expect(result.any((l) => l.contains('sshd')), true);
    });

    test('kill removes process', () {
      final before = shell.execute('ps aux');
      shell.execute('kill 455');
      final after = shell.execute('ps aux');
      expect(after.length, lessThan(before.length));
    });

    test('df shows disk usage', () {
      final result = shell.execute('df');
      expect(result.first, contains('Filesystem'));
      expect(result.any((l) => l.contains('/dev/sda1')), true);
    });

    test('free shows memory', () {
      final result = shell.execute('free');
      expect(result.first, contains('total'));
    });

    test('env shows environment variables', () {
      final result = shell.execute('env');
      expect(result.any((l) => l.startsWith('PATH=')), true);
      expect(result.any((l) => l.startsWith('HOME=')), true);
    });

    test('export sets and env reads variables', () {
      shell.execute('export MY_VAR=hello');
      final result = shell.execute('env');
      expect(result.any((l) => l == 'MY_VAR=hello'), true);
    });
  });

  group('Network commands', () {
    test('ping returns ICMP results', () {
      final result = shell.execute('ping google.com');
      expect(result.first, contains('PING google.com'));
      expect(result.any((l) => l.contains('icmp_seq=')), true);
      expect(result.any((l) => l.contains('packet loss')), true);
    });

    test('ping without target shows usage', () {
      final result = shell.execute('ping');
      expect(result.first, contains('usage'));
    });

    test('ip addr shows interfaces', () {
      final result = shell.execute('ip addr');
      expect(result.any((l) => l.contains('eth0')), true);
      expect(result.any((l) => l.contains('192.168.1.10')), true);
    });

    test('ss shows connections', () {
      final result = shell.execute('ss');
      expect(result.any((l) => l.contains('LISTEN')), true);
      expect(result.any((l) => l.contains('ESTAB')), true);
    });

    test('dig resolves domain', () {
      final result = shell.execute('dig google.com');
      expect(result.any((l) => l.contains('ANSWER')), true);
    });

    test('traceroute shows hops', () {
      final result = shell.execute('traceroute google.com');
      expect(result.any((l) => l.contains('gateway')), true);
    });

    test('curl returns simulated response', () {
      final result = shell.execute('curl http://example.com');
      expect(result.any((l) => l.contains('200 OK')), true);
    });

    test('wget downloads file', () {
      shell.execute('wget http://example.com/test.html');
      expect(shell.fs.exists('/home/admin/test.html'), true);
    });

    test('ping with ; runs two commands like bash, and odd hosts are sanitized',
        () {
      final result = shell.execute('ping -c 1 google.com;whoami');
      expect(result.first, contains('PING google.com (142.250.74.46)'));
      expect(result.last, 'admin');
      expect(shell.execute('ping -c 1 "a\$b"').first, contains('(127.0.0.1)'));
    });
  });

  group('User switching', () {
    test('su root switches user', () {
      shell.execute('su root');
      expect(shell.execute('whoami'), ['root']);
      expect(shell.execute('pwd'), ['/root']);
    });

    test('sudo executes command as root', () {
      final result = shell.execute('sudo whoami');
      expect(result.last, 'admin');
    });
  });

  group('Misc commands', () {
    test('which finds binaries', () {
      expect(shell.execute('which bash'), ['/usr/bin/bash']);
      expect(
          shell.execute('which nonexistent').first, contains('no nonexistent'));
    });

    test('file identifies file type', () {
      final result = shell.execute('file /usr/bin/bash');
      expect(result.first, contains('ELF'));
    });

    test('stat shows file info', () {
      final result = shell.execute('stat /etc/hostname');
      expect(result.any((l) => l.contains('regular file')), true);
    });

    test('history tracks commands', () {
      shell.execute('pwd');
      shell.execute('ls');
      final result = shell.execute('history');
      expect(result.length, 3);
      expect(result.any((l) => l.contains('pwd')), true);
      expect(result.any((l) => l.contains('ls')), true);
    });

    test('man shows manual pages', () {
      final result = shell.execute('man ls');
      expect(result.any((l) => l.contains('list directory')), true);
    });

    test('help lists commands', () {
      final result = shell.execute('help');
      expect(result.any((l) => l.contains('ls')), true);
      expect(result.any((l) => l.contains('grep')), true);
    });

    test('unknown command returns error', () {
      final result = shell.execute('doesnotexist');
      expect(result.first, 'bash: doesnotexist: command not found');
    });

    test('clear returns clear signal', () {
      final result = shell.execute('clear');
      expect(result, ['__CLEAR__']);
    });

    test('uniq filters duplicate lines', () {
      shell.fs.write('/tmp/dup', 'a\na\nb\nc\nc');
      final result = shell.execute('uniq /tmp/dup');
      expect(result, ['a', 'b', 'c']);

      final emptyResult = shell.execute('uniq /no/such/file');
      expect(emptyResult.first, contains('No such file or directory'));

      final missingOperand = shell.execute('uniq');
      expect(missingOperand.first, contains('missing operand'));
    });

    test('sort orders lines', () {
      shell.fs.write('/tmp/unsorted2', 'b\na\nc');
      final result = shell.execute('sort /tmp/unsorted2');
      expect(result, ['a', 'b', 'c']);

      final resultR = shell.execute('sort -r /tmp/unsorted2');
      expect(resultR, ['c', 'b', 'a']);

      final emptyResult = shell.execute('sort /no/such/file');
      expect(emptyResult.first, contains('No such file or directory'));

      final missingOperand = shell.execute('sort');
      expect(missingOperand.first, contains('missing operand'));
    });

    test('file identifies types', () {
      shell.fs.write('/tmp/script', '#!/bin/bash\n');
      expect(shell.execute('file /tmp/script').first, contains('script'));

      shell.fs.write('/tmp/bin', 'ELF binary');
      expect(shell.execute('file /tmp/bin').first, contains('ELF'));

      shell.fs.write('/tmp/cert', '-----BEGIN CERTIFICATE-----');
      expect(shell.execute('file /tmp/cert').first, contains('PEM'));

      shell.execute('mkdir /tmp/dir');
      expect(shell.execute('file /tmp/dir').first, contains('directory'));

      expect(shell.execute('file /no/file').first, contains('cannot open'));

      expect(shell.execute('file').first, contains('missing operand'));
    });

    test('stat shows info', () {
      shell.execute('mkdir /tmp/sdir');
      expect(shell.execute('stat /tmp/sdir').length, greaterThan(2));

      expect(shell.execute('stat /no/file').first, contains('cannot stat'));
      expect(shell.execute('stat').first, contains('missing operand'));
    });

    test('tar errors', () {
      expect(shell.execute('tar -czf out.tar.gz file').first,
          contains('No such file'));
      expect(
          shell.execute('tar -xzf out.tar.gz').first, contains('Cannot open'));
      expect(shell.execute('tar').first, contains('usage'));
    });

    test('ssh simulation', () {
      expect(
          shell.execute('ssh user@host').first, contains('Connection refused'));
      expect(shell.execute('ssh').first, contains('usage: ssh destination'));
    });

    test('man pages', () {
      expect(shell.execute('man ls').length, greaterThan(1));
      expect(
          shell.execute('man doesnt_exist').first, contains('No manual entry'));
      expect(shell.execute('man').first, contains('What manual page'));
    });

    test('su returns auth failure if not root', () {
      expect(shell.execute('su someuser').first,
          contains('Authentication failure'));
    });

    test('sudo usage', () {
      expect(shell.execute('sudo').first, contains('usage: sudo <command>'));
    });

    test('pipe cut, grep format error, uniq pipe, sort pipe', () {
      shell.fs.write('/tmp/csv', 'a,b,c\nd,e,f');
      final resultCut = shell.execute('cat /tmp/csv | cut -d , -f 2');
      expect(resultCut, ['b', 'e']);

      final resultUniqPipe = shell.execute('cat /tmp/csv | uniq');
      expect(resultUniqPipe.length, 2);

      final resultSortPipe = shell.execute('cat /tmp/csv | sort -r');
      expect(resultSortPipe, ['d,e,f', 'a,b,c']);

      final errPipeGrep = shell.execute('cat /tmp/csv | grep [');
      expect(errPipeGrep.first, contains('invalid regular expression'));
    });
    test('more pipes: tail and full wc', () {
      shell.fs.write('/tmp/words', 'one two three\nfour five');
      final rTail = shell.execute('cat /tmp/words | tail -n 1');
      expect(rTail, ['four five']);

      final rWcFull = shell.execute('cat /tmp/words | wc');
      expect(rWcFull.first, contains('2  5  24')); // 2 lines, 5 words, 24 chars
    });

    test('ls variants', () {
      final r1 = shell.execute('ls -l /etc/hostname');
      expect(r1.first, contains('-rw-r--r--'));

      final r2 = shell.execute('ls /nonexistent');
      expect(r2.first, contains('cannot access'));
    });

    test('cd variants', () {
      shell.execute('cd /tmp');
      expect(shell.execute('pwd').first, '/tmp');
    });

    test('mkdir and rm variants', () {
      final rMkdir = shell.execute('mkdir /etc');
      expect(rMkdir.isEmpty || rMkdir.first.contains('exists'), isTrue);

      final rRm = shell.execute('rm /nonexistent');
      expect(rRm.isEmpty || rRm.first.contains('No such file'), isTrue);

      final rTouch = shell.execute('touch /etc');
      expect(rTouch.isEmpty || rTouch.first.contains('cannot touch'), isTrue);
    });

    test('ps without aux', () {
      final r = shell.execute('ps');
      expect(r.isNotEmpty, true);
    });

    test('kill invalid', () {
      expect(shell.execute('kill nonum').first,
          contains('arguments must be process'));
      expect(shell.execute('kill 99999').first, contains('No such process'));
    });

    test('ping with count', () {
      final r = shell.execute('ping -c 2 localhost');
      expect(r.length, lessThan(20));
    });

    test('unset', () {
      shell.execute('export TEST=1');
      shell.execute('unset TEST');
      expect(shell.execute('env').any((l) => l.startsWith('TEST=')), false);

      final rUnset = shell.execute('unset');
      expect(rUnset.isEmpty || rUnset.first.contains('not enough arguments'),
          isTrue);
    });
  });

  test('awk : colonnes, NF, séparateur, motif', () {
    final sh = VirtualShell();
    sh.fs.write('/home/admin/l', 'a b c d\nx:y:z\n');
    expect(sh.execute(r"awk '{print $2, $NF}' l"), ['b d', ' x:y:z']);
    expect(sh.execute(r"awk -F: '{print $(NF-1)}' l"), ['a b c d', 'y']);
    expect(sh.execute(r"cat l | awk '/a/ {print NF}'"), ['4']);
  });

  test('sed : substitution, -i, suppression', () {
    final sh = VirtualShell();
    sh.fs.write('/home/admin/c', 'pass=abc\nabc abc\n');
    expect(sh.execute("sed 's/abc/X/g' c"), ['pass=X', 'X X']);
    expect(sh.execute("sed '/pass/d' c"), ['abc abc']);
    sh.execute("sed -i 's/abc/Y/' c");
    expect(sh.fs.readFile('/home/admin/c'), 'pass=Y\nY abc\n');
  });

  test('enchaînements ; && ||', () {
    final sh = VirtualShell();
    expect(sh.execute('mkdir -p x; ls').join(' '), contains(' x'));
    expect(
        sh.execute('grep -q zzz /etc/hosts && echo oui || echo non'), ['non']);
    expect(sh.execute('cat /nulle && echo oui'), hasLength(1));
    expect(sh.execute("echo 'a;b && c'"), ['a;b && c']);
  });

  test('tar : créer, lister, extraire en gardant les droits', () {
    final sh = VirtualShell();
    sh.fs.write('/home/admin/d/f', 'x');
    sh.fs.setPermissions('/home/admin/d/f', 0x180);
    sh.execute('tar czf a.tar.gz d');
    expect(sh.execute('tar tzf a.tar.gz'), ['d', 'd/f']);
    sh.execute('mkdir r && tar -xzf a.tar.gz -C r');
    expect(sh.fs.readFile('/home/admin/r/d/f'), 'x');
    expect(sh.fs.permissions('/home/admin/r/d/f'), 0x180);
  });

  test('scripts, ping -c et /etc/hosts, dig +short, find -perm, grep -o', () {
    final sh = VirtualShell();
    sh.fs
        .write('/home/admin/s.sh', '#!/bin/bash\n# note\necho un\necho deux\n');
    expect(sh.execute('./s.sh').single, contains('Permission denied'));
    expect(sh.execute('bash s.sh'), ['un', 'deux']);
    sh.execute('chmod +x s.sh');
    expect(sh.execute('./s.sh'), ['un', 'deux']);
    sh.execute("echo '10.0.0.5 intra' >> /etc/hosts");
    final ping = sh.execute('ping -c 2 intra');
    expect(ping.first, contains('10.0.0.5'));
    expect(ping.where((l) => l.startsWith('64 bytes')), hasLength(2));
    expect(sh.execute('dig +short intra').single, isNot(contains('10.0.0.5')));
    expect(sh.execute('find . -type f -perm 755'), ['./s.sh']);
    expect(sh.execute("echo 'a1 b22 c333' | grep -oE '[0-9]+'"),
        ['1', '22', '333']);
  });
}
