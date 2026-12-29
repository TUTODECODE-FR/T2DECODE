import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tutodecode/core/security/network_policy.dart';
import 'package:tutodecode/core/services/phantom_courses_service.dart';
import 'package:tutodecode/core/services/storage_service.dart';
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

/// Issue de la dernière recherche de cours.
enum _Outcome {
  installed,
  upToDate,
  unreachable,
  badSignature,
  refused,
  failed
}

class _PhantomDiagnosticScreenState extends State<PhantomDiagnosticScreen> {
  bool _isLoading = false;

  /// null = pas encore cherché depuis l’ouverture.
  _Outcome? _outcome;
  CoursUpdate? _update;
  String _refusal = '';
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

  /// Même chemin que la vérification automatique (au lancement et toutes les
  /// 10 minutes) : http://cours.t2c/cours.tdc par le proxy de T2C Phantom,
  /// signature TUTODECODE vérifiée avant installation.
  Future<void> _searchCourses() async {
    final coursesProvider = context.read<CoursesProvider>();
    _details.clear();
    setState(() {
      _isLoading = true;
      _update = null;
    });
    _Outcome outcome;
    try {
      if (!await StorageService().getPhantomCourses()) {
        _refusal =
            'L’option « Cours depuis T2C Phantom » est désactivée dans les Réglages.';
        outcome = _Outcome.refused;
      } else {
        final port = await StorageService().getPhantomProxyPort();
        _log('Lecture de ${PhantomCoursesService.sigUrl} par le proxy local '
            '(127.0.0.1:$port).');
        final update = await PhantomCoursesService.checkForUpdates(
            proxyPort: port, reportUnreachable: true);
        if (update == null) {
          _log('La version installée est la plus récente.');
          outcome = _Outcome.upToDate;
        } else {
          _log('Signature vérifiée : ${update.total} cours, '
              '${update.changed} modifié(s).');
          await coursesProvider.reload();
          _update = update;
          outcome = _Outcome.installed;
        }
      }
    } on NetworkBlockedException catch (e) {
      _refusal = '${e.decision.message} : aucune requête n’a été faite.';
      outcome = _Outcome.refused;
    } on PhantomUnreachableException catch (e) {
      _log('$e');
      outcome = _Outcome.unreachable;
    } on FormatException catch (e) {
      _log(e.message);
      outcome = _Outcome.badSignature;
    } catch (e) {
      _log('$e');
      outcome = _Outcome.failed;
    }
    if (!mounted) return;
    setState(() {
      _outcome = outcome;
      _lastCheck = DateTime.now();
      _isLoading = false;
    });
  }

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _summary() {
    final at = _time(_lastCheck!);
    switch (_outcome!) {
      case _Outcome.installed:
        final u = _update!;
        return '${u.changed <= 0 ? 'Aucun cours modifié' : '${u.changed} cours ajouté${u.changed > 1 ? 's' : ''} ou mis à jour'} · version du ${_date(u.version)} (${u.total} cours) · vérifié à $at';
      case _Outcome.upToDate:
        return 'Vos cours sont déjà à jour · vérifié à $at';
      case _Outcome.unreachable:
        return 'T2C Phantom ne répond pas · essai à $at';
      case _Outcome.badSignature:
        return 'Fichier reçu refusé : signature invalide · essai à $at';
      case _Outcome.refused:
        return 'Recherche non faite · $at';
      case _Outcome.failed:
        return 'La recherche a échoué · essai à $at';
    }
  }

  /// Explication affichée sous le bouton quand la recherche n’a rien donné.
  String? _help() {
    switch (_outcome) {
      case _Outcome.unreachable:
        return 'Le proxy local de T2C Phantom ne répond pas. '
            'Lancez T2C Phantom, attendez qu’il soit connecté, puis relancez la recherche.';
      case _Outcome.badSignature:
        return 'Le fichier de cours reçu n’est pas signé par TUTODECODE ou a été modifié. '
            'Rien n’a été installé ; vos cours actuels sont conservés.';
      case _Outcome.refused:
        return _refusal;
      case _Outcome.failed:
        return 'T2C Phantom a répondu, mais cours.t2c n’a pas pu être lu. '
            'Réessayez dans quelques minutes.';
      default:
        return null;
    }
  }

  String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final phantom = context.watch<PhantomProvider>();
    final installed = phantom.isRunning;
    final ok = _outcome == _Outcome.installed || _outcome == _Outcome.upToDate;
    final help = _help();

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
                      pose: ok
                          ? TdcMascotPose.happy
                          : (installed
                              ? TdcMascotPose.network
                              : TdcMascotPose.offline),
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
                                : _summary(),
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
                TdcActionButton(
                  primary: true,
                  icon: TdcIcons.download,
                  label: 'Chercher de nouveaux cours',
                  doneLabel: 'Terminé',
                  confirm: false,
                  onPressed: _isLoading ? null : _searchCourses,
                ),
                if (help != null) ...[
                  const SizedBox(height: TdcSpacing.md),
                  Container(
                    padding: const EdgeInsets.all(TdcSpacing.md),
                    decoration: BoxDecoration(
                      color: TdcColors.infoDim,
                      border: Border.all(color: TdcColors.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(TdcIcons.info,
                            color: TdcColors.info, size: 20),
                        const SizedBox(width: TdcSpacing.sm),
                        Expanded(
                          child: Text(
                            help,
                            style: const TextStyle(
                                color: TdcColors.textSecondary,
                                fontSize: TdcType.sm),
                          ),
                        ),
                      ],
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
                      for (final d in _details)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: SelectableText('› $d', style: TdcType.mono),
                          ),
                        ),
                      if (_outcome == _Outcome.badSignature ||
                          _outcome == _Outcome.failed)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => showTdcBugReportSheet(
                              context,
                              TdcBugReport(
                                where: 'T2C Phantom',
                                summary: 'Cours T2C Phantom non installés',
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
