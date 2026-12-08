import 'package:flutter/material.dart';
import 'package:heroicons_flutter/heroicons_flutter.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/theme/app_theme.dart';
import 'package:tutodecode/features/courses/providers/courses_provider.dart';
import 'package:tutodecode/core/providers/shell_provider.dart';
import 'package:tutodecode/features/tools/providers/phantom_provider.dart';
import 'package:tutodecode/core/theme/tdc_icons.dart';
import 'package:tutodecode/core/widgets/tdc_bug_report.dart';
import 'package:tutodecode/core/widgets/tdc_feedback.dart';
import 'package:tutodecode/core/widgets/tdc_mascot.dart';

class PhantomDiagnosticScreen extends StatefulWidget {
  const PhantomDiagnosticScreen({super.key});

  @override
  State<PhantomDiagnosticScreen> createState() =>
      _PhantomDiagnosticScreenState();
}

class _PhantomDiagnosticScreenState extends State<PhantomDiagnosticScreen> {
  final TextEditingController _passphraseController = TextEditingController();

  bool _isLoading = false;
  bool _showPassphrase = false;

  /// null = not tried yet, true = vault opened, false = could not open it.
  bool? _ok;
  int _added = 0;
  DateTime? _lastCheck;
  final List<String> _details = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ShellProvider>().updateShell(
        title: 'T2C-Phantom',
        showBackButton: false,
        actions: [],
      );
    });
  }

  void _log(String message) {
    if (!mounted) return;
    setState(() => _details.add(message));
  }

  Future<void> _connectAndLoad() async {
    final passphrase = _passphraseController.text;
    final coursesProvider = context.read<CoursesProvider>();
    final before = coursesProvider.courses.length;
    _details.clear();
    _log(passphrase.isEmpty
        ? 'Clé de coffre vide : essai avec la clé de cet ordinateur.'
        : 'Essai avec la phrase secrète saisie.');
    setState(() => _isLoading = true);
    try {
      await coursesProvider.loadFromPhantomCache(passphrase);
      final error = coursesProvider.errorMessage;
      if (error != null) _log(error);
      if (!mounted) return;
      setState(() {
        _ok = error == null;
        _added = coursesProvider.courses.length - before;
        _lastCheck = DateTime.now();
        if (error != null) _showPassphrase = true;
      });
      if (error == null) {
        _log('Coffre ouvert, manifeste signé vérifié, $_added cours ajoutés.');
      }
    } catch (e) {
      _log('$e');
      if (mounted) {
        setState(() {
          _ok = false;
          _showPassphrase = true;
        });
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _passphraseController.dispose();
    super.dispose();
  }

  Future<void> _editPath(BuildContext context, PhantomProvider phantom) async {
    final TextEditingController pathCtrl =
        TextEditingController(text: phantom.activePath);
    final newPath = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TdcColors.surface,
        title: const Text('Modifier le chemin du cache',
            style: TextStyle(color: TdcColors.accent, fontFamily: 'Courier')),
        content: TextField(
          controller: pathCtrl,
          style: const TextStyle(
              color: TdcColors.textPrimary, fontFamily: 'Courier'),
          decoration: InputDecoration(
            labelText: 'Chemin absolu',
            labelStyle: const TextStyle(color: TdcColors.textSecondary),
            hintText: phantom.defaultPath,
            hintStyle: const TextStyle(color: TdcColors.textMuted),
            enabledBorder: const OutlineInputBorder(
                borderSide: BorderSide(color: TdcColors.border)),
            focusedBorder: const OutlineInputBorder(
                borderSide: BorderSide(color: TdcColors.accent)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ANNULER',
                style: TextStyle(color: TdcColors.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('PAR DÉFAUT',
                style: TextStyle(color: TdcColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, pathCtrl.text),
            style: ElevatedButton.styleFrom(
                backgroundColor: TdcColors.accent,
                foregroundColor: TdcColors.bg),
            child: const Text('SAUVEGARDER'),
          ),
        ],
      ),
    );

    if (newPath != null) {
      await phantom.updateCustomPath(newPath.isEmpty ? null : newPath);
    }
  }

  String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final phantom = context.watch<PhantomProvider>();
    final installed = phantom.isRunning;
    final path = phantom.activePath;

    return Container(
      color: TdcColors.bg,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(TdcSpacing.lg),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Cours partagés par T2C Phantom',
                    style: TextStyle(
                        color: TdcColors.textPrimary,
                        fontSize: TdcType.xl,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: TdcSpacing.sm),
                const Text(
                  'T2C Phantom est le réseau pair-à-pair de l’association. '
                  'Il reçoit des cours sur cet ordinateur ; ici, vous les ajoutez à T2DECODE. '
                  'Les mises à jour des cours officiels se font déjà toutes seules.',
                  style: TextStyle(
                      color: TdcColors.textSecondary, fontSize: TdcType.sm),
                ),
                const SizedBox(height: TdcSpacing.lg),
                Container(
                  padding: const EdgeInsets.all(TdcSpacing.md),
                  decoration: BoxDecoration(
                    color: TdcColors.surface,
                    border: Border.all(color: TdcColors.border),
                  ),
                  child: Row(children: [
                    TdcMascot(
                      pose: installed
                          ? (_ok == true
                              ? TdcMascotPose.happy
                              : TdcMascotPose.network)
                          : TdcMascotPose.offline,
                      size: 64,
                    ),
                    const SizedBox(width: TdcSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            installed
                                ? 'T2C Phantom est présent sur cet ordinateur'
                                : 'T2C Phantom n’est pas détecté',
                            style: const TextStyle(
                                color: TdcColors.textPrimary,
                                fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _lastCheck == null
                                ? (installed
                                    ? 'Aucune recherche faite depuis l’ouverture.'
                                    : 'Installez T2C Phantom pour recevoir des cours partagés. Tout le reste fonctionne sans lui.')
                                : (_ok == true
                                    ? '${_added <= 0 ? 'Aucun nouveau cours' : '$_added nouveau${_added > 1 ? 'x' : ''} cours ajouté${_added > 1 ? 's' : ''}'} · vérifié à ${_time(_lastCheck!)}'
                                    : 'Le coffre n’a pas pu être ouvert · essai à ${_time(_lastCheck!)}'),
                            style: const TextStyle(
                                color: TdcColors.textMuted,
                                fontSize: TdcType.sm),
                          ),
                        ],
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: TdcSpacing.md),
                Wrap(
                  spacing: TdcSpacing.sm,
                  runSpacing: TdcSpacing.sm,
                  children: [
                    TdcActionButton(
                      primary: true,
                      icon: TdcIcons.download,
                      label: 'Chercher de nouveaux cours',
                      doneLabel: 'Terminé',
                      confirm: false,
                      onPressed:
                          installed && !_isLoading ? _connectAndLoad : null,
                    ),
                    if (!_showPassphrase)
                      TextButton(
                        onPressed: () => setState(() => _showPassphrase = true),
                        child: const Text(
                            'J’ai protégé le coffre par une phrase secrète'),
                      ),
                  ],
                ),
                if (_ok == false) ...[
                  const SizedBox(height: TdcSpacing.md),
                  Container(
                    padding: const EdgeInsets.all(TdcSpacing.md),
                    decoration: BoxDecoration(
                      color: TdcColors.infoDim,
                      border: Border.all(color: TdcColors.border),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(TdcIcons.info, color: TdcColors.info, size: 20),
                        SizedBox(width: TdcSpacing.sm),
                        Expanded(
                          child: Text(
                            'Le coffre de T2C Phantom n’a pas pu être ouvert avec la clé de cet ordinateur. '
                            'Si vous avez choisi une phrase secrète dans T2C Phantom, saisissez-la ci-dessous, puis relancez la recherche.',
                            style: TextStyle(
                                color: TdcColors.textSecondary,
                                fontSize: TdcType.sm),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_showPassphrase) ...[
                  const SizedBox(height: TdcSpacing.md),
                  TextField(
                    controller: _passphraseController,
                    obscureText: true,
                    onSubmitted: (_) => _connectAndLoad(),
                    decoration: const InputDecoration(
                      labelText: 'Phrase secrète du coffre (facultative)',
                      helperText:
                          'Celle choisie dans T2C Phantom. Elle reste sur cet ordinateur.',
                    ),
                  ),
                ],
                const SizedBox(height: TdcSpacing.lg),
                Theme(
                  data: Theme.of(context)
                      .copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Détails techniques',
                        style: TextStyle(
                            color: TdcColors.textMuted, fontSize: TdcType.sm)),
                    children: [
                      Row(children: [
                        Expanded(
                          child: SelectableText('Dossier du coffre : $path',
                              style: TdcType.mono),
                        ),
                        IconButton(
                          icon: const Icon(HeroiconsOutline.pencilSquare,
                              size: 16),
                          color: TdcColors.textSecondary,
                          onPressed: () => _editPath(context, phantom),
                          tooltip: 'Modifier le dossier',
                        ),
                      ]),
                      for (final d in _details)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: SelectableText('› $d', style: TdcType.mono),
                          ),
                        ),
                      if (_ok == false)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => showTdcBugReportSheet(
                              context,
                              TdcBugReport(
                                where: 'T2C Phantom',
                                summary: 'Coffre Phantom illisible',
                                details: _details.join('\n'),
                              ),
                            ),
                            icon: const Icon(TdcIcons.reportBug,
                                size: TdcIconSize.badge),
                            label: const Text('Signaler ce bug à l’équipe'),
                            style: TextButton.styleFrom(
                                foregroundColor: TdcColors.textMuted),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
