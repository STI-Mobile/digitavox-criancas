import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../application/course_journey_engine.dart';
import '../application/exercise_session_view_model.dart';
import '../infrastructure/input/physical_keyboard_input_interpreter.dart';
import 'design_system/components/dvx_game_components.dart';
import 'design_system/course_theme/course_theme.dart';
import 'keyboard_navigation.dart';
import 'lesson_completion_screen.dart';

final class ExerciseScreen extends StatefulWidget {
  const ExerciseScreen({required this.engine, super.key});

  final CourseJourneyEngine engine;

  @override
  State<ExerciseScreen> createState() => _ExerciseScreenState();
}

final class _ExerciseScreenState extends State<ExerciseScreen>
    with WidgetsBindingObserver {
  static const _inputInterpreter = PhysicalKeyboardInputInterpreter();
  static const _pauseInstruction =
      'Prática pausada. Pressione esc ou F1 para retomar, navegue utilizando as setas ou tab';
  static const _shortcutDescriptions = <String, String>{
    'help': 'ouvir ajuda',
    'nextKey': 'próxima letra e dedo',
    'spellRemaining': 'soletrar o restante',
    'remaining': 'informar o restante',
    'repeatExercise': 'repetir o exercício',
    'lessonPresentation': 'apresentação da missão',
    'currentTime': 'hora atual',
    'statistics': 'tempo e percentual de acertos',
    'accuracy': 'percentual de acertos',
    'repetition': 'repetição atual',
  };

  late final ExerciseSessionViewModel _viewModel;
  late final FocusNode _keyboardFocusNode;
  late final FocusNode _pauseHelpFocusNode;
  late final FocusNode _pauseResumeFocusNode;
  late final List<FocusNode> _pauseShortcutFocusNodes;
  Route<dynamic>? _pauseDialogRoute;
  final _guidanceKey = GlobalKey(debugLabel: 'apoio do exercício');
  var _wasInterrupted = false;
  var _showingPauseDialog = false;
  var _pauseHelpExpanded = false;
  var _pauseFocusAnnouncementGeneration = 0;

  List<({String key, String description, String? action, String? cueId})>
  get _pauseHelpShortcuts => [
    (
      key: 'Seta para baixo',
      description: 'próxima letra e dedo',
      action: 'nextKey',
      cueId: 'atalho-seta-baixo',
    ),
    (
      key: 'Seta para cima',
      description: 'repetir o exercício',
      action: 'repeatExercise',
      cueId: 'atalho-seta-cima',
    ),
    (
      key: 'Seta para direita',
      description: 'informar o restante',
      action: 'remaining',
      cueId: 'atalho-seta-direita',
    ),
    (
      key: 'Seta para esquerda',
      description: 'repetição atual',
      action: 'repetition',
      cueId: 'atalho-seta-esquerda',
    ),
    for (final entry in _shortcutActions.entries)
      (
        key: entry.key,
        description: entry.key == 'F1'
            ? 'retomar a prática'
            : _shortcutDescriptions[entry.value] ?? entry.value,
        action: entry.key == 'F1' ? 'resume' : entry.value,
        // These recordings describe the old map with a separate instruction key.
        cueId: const {'F6', 'F7', 'F8'}.contains(entry.key)
            ? null
            : 'atalho-${entry.key.toLowerCase()}',
      ),
    (
      key: 'Tab',
      description: 'acessar os controles',
      action: null,
      cueId: 'atalho-tab',
    ),
    (
      key: 'Shift + Tab',
      description: 'controle anterior',
      action: null,
      cueId: null,
    ),
    (
      key: 'Setas nos controles',
      description: 'navegar entre os controles',
      action: null,
      cueId: null,
    ),
    (
      key: 'Enter ou espaço',
      description: 'acionar o controle selecionado',
      action: null,
      cueId: null,
    ),
    (
      key: 'Escape',
      description: 'retomar a prática',
      action: 'resume',
      cueId: null,
    ),
  ];

  List<({FocusNode node, String label, String? cueId})>
  get _pauseDialogFocusOrder => [
    if (_pauseHelpExpanded)
      for (final (index, shortcut) in _pauseHelpShortcuts.indexed)
        (
          node: _pauseShortcutFocusNodes[index],
          label: '${shortcut.key}: ${shortcut.description}',
          cueId: shortcut.cueId,
        ),
    if (!_pauseHelpExpanded)
      (node: _pauseHelpFocusNode, label: 'Abrir Ajuda', cueId: 'ajuda-f1'),
    (
      node: _pauseResumeFocusNode,
      label: 'Retomar a prática',
      cueId: 'btn-retomar-pratica',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _viewModel = widget.engine.session!;
    _keyboardFocusNode = FocusNode(debugLabel: 'entrada do exercício');
    _pauseHelpFocusNode = FocusNode(debugLabel: 'abrir ajuda');
    _pauseResumeFocusNode = FocusNode(debugLabel: 'retomar prática');
    _pauseShortcutFocusNodes = [
      for (final shortcut in _pauseHelpShortcuts)
        FocusNode(debugLabel: 'atalho ${shortcut.key}'),
    ];
    for (final (index, focusNode) in _pauseShortcutFocusNodes.indexed) {
      focusNode.addListener(() {
        final generation = ++_pauseFocusAnnouncementGeneration;
        if (focusNode.hasPrimaryFocus) {
          unawaited(_narratePauseShortcutFocus(index, generation));
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _keyboardFocusNode.requestFocus();
      Scrollable.ensureVisible(_keyboardFocusNode.context!);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keyboardFocusNode.dispose();
    _pauseHelpFocusNode.dispose();
    _pauseResumeFocusNode.dispose();
    for (final focusNode in _pauseShortcutFocusNodes) {
      focusNode.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (_viewModel.status == ExerciseSessionStatus.completed) return;
      _wasInterrupted = true;
      widget.engine.pausePractice();
      unawaited(widget.engine.stopNarration());
      return;
    }

    if (!_wasInterrupted) return;
    _wasInterrupted = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_viewModel.isPaused ||
          _viewModel.status == ExerciseSessionStatus.completed ||
          _showingPauseDialog) {
        return;
      }
      unawaited(_showPauseDialog());
    });
  }

  Future<void> _showPauseDialog({bool openHelp = false}) async {
    if (_showingPauseDialog || !_viewModel.isPaused) return;
    _showingPauseDialog = true;
    _pauseHelpExpanded = openHelp;
    try {
      final dialog = showDialog<void>(
        context: context,
        builder: (dialogContext) {
          _pauseDialogRoute = ModalRoute.of(dialogContext);
          return Semantics(
            container: true,
            explicitChildNodes: true,
            liveRegion: true,
            label: _pauseInstruction,
            child: Focus(
              onKeyEvent: _handlePauseDialogKey,
              child: Dialog(
                backgroundColor: Colors.transparent,
                elevation: 0,
                shadowColor: Colors.transparent,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      child: Material(
                        color: Theme.of(dialogContext).colorScheme.surface,
                        elevation: 6,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            dialogContext.courseTheme.radius.xl,
                          ),
                          side: BorderSide(
                            color: Theme.of(dialogContext).colorScheme.tertiary,
                            width: 3,
                          ),
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(
                            dialogContext.courseTheme.spacing.xl,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Prática pausada',
                                style: Theme.of(dialogContext)
                                    .textTheme
                                    .titleLarge,
                                textAlign: TextAlign.center,
                              ),
                              SizedBox(
                                height: dialogContext.courseTheme.spacing.md,
                              ),
                              ExcludeSemantics(
                                child: Text(
                                  _pauseInstruction,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                              SizedBox(
                                height: dialogContext.courseTheme.spacing.md,
                              ),
                              StatefulBuilder(
                                builder: (context, setDialogState) => Column(
                                  children: [
                                    if (!_pauseHelpExpanded)
                                      KeyboardNavigationLabel(
                                        label: 'Abrir Ajuda',
                                        child: TextButton.icon(
                                          focusNode: _pauseHelpFocusNode,
                                          style: TextButton.styleFrom(
                                            padding: EdgeInsets.all(
                                              dialogContext
                                                  .courseTheme
                                                  .spacing
                                                  .md,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    dialogContext
                                                        .courseTheme
                                                        .radius
                                                        .md,
                                                  ),
                                            ),
                                          ),
                                          onPressed: () {
                                            setDialogState(
                                              () => _pauseHelpExpanded = true,
                                            );
                                            WidgetsBinding.instance
                                                .addPostFrameCallback((_) {
                                                  if (mounted &&
                                                      _showingPauseDialog) {
                                                    unawaited(
                                                      _focusPauseDialogControl(
                                                        _pauseDialogFocusOrder
                                                            .first,
                                                      ),
                                                    );
                                                  }
                                                });
                                          },
                                          label: const Text('Abrir Ajuda'),
                                        ),
                                      ),
                                    if (_pauseHelpExpanded)
                                      ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxHeight:
                                              MediaQuery.sizeOf(dialogContext)
                                                  .height *
                                              0.3,
                                        ),
                                        child: SingleChildScrollView(
                                          child: Column(
                                            children: [
                                              for (final (index, shortcut)
                                                  in _pauseHelpShortcuts
                                                      .indexed)
                                                _pauseHelpButton(
                                                  dialogContext,
                                                  shortcut,
                                                  _pauseShortcutFocusNodes[index],
                                                ),
                                            ],
                                          ),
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
                    FractionalTranslation(
                      translation: const Offset(0, -0.5),
                      child: Center(
                        child: KeyboardNavigationLabel(
                          label: 'Retomar a prática',
                          child: TextButton(
                            focusNode: _pauseResumeFocusNode,
                            autofocus: true,
                            style: TextButton.styleFrom(
                              backgroundColor: Theme.of(dialogContext)
                                  .colorScheme
                                  .tertiary,
                              foregroundColor: Theme.of(dialogContext)
                                  .colorScheme
                                  .onTertiary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  dialogContext.courseTheme.radius.md,
                                ),
                              ),
                            ),
                            onPressed: _resumePractice,
                            child: const Text('Retomar'),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _showingPauseDialog) {
          unawaited(
            widget.engine.narrateAccessibilityCues([
              'exercicio-pratica-pausada',
            ], fallbackText: _pauseInstruction),
          );
        }
      });
      await dialog;
      if (mounted &&
          _viewModel.isPaused &&
          _viewModel.status != ExerciseSessionStatus.completed) {
        widget.engine.resumePractice();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _keyboardFocusNode.requestFocus();
        });
      }
    } finally {
      _pauseFocusAnnouncementGeneration++;
      _showingPauseDialog = false;
      _pauseDialogRoute = null;
      _pauseHelpExpanded = false;
    }
  }

  Widget _pauseHelpButton(
    BuildContext context,
    ({String key, String description, String? action, String? cueId}) shortcut,
    FocusNode focusNode,
  ) {
    final arrowIcon = switch (shortcut.key) {
      'Seta para baixo' => Icons.arrow_downward,
      'Seta para cima' => Icons.arrow_upward,
      'Seta para direita' => Icons.arrow_forward,
      'Seta para esquerda' => Icons.arrow_back,
      _ => null,
    };

    return KeyboardNavigationLabel(
      label: '${shortcut.key}: ${shortcut.description}',
      child: TextButton(
        focusNode: focusNode,
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.courseTheme.radius.md),
          ),
        ),
        onPressed: () => unawaited(_activatePauseHelpShortcut(shortcut)),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (arrowIcon != null) Icon(arrowIcon, semanticLabel: shortcut.key),
            Text(
              arrowIcon == null
                  ? '${shortcut.key} - ${shortcut.description}'
                  : '- ${shortcut.description}',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  void _resumePractice() {
    final dialogRoute = _pauseDialogRoute;
    if (!_showingPauseDialog || dialogRoute == null || !dialogRoute.isCurrent) {
      return;
    }
    _showingPauseDialog = false;
    _pauseFocusAnnouncementGeneration++;
    widget.engine.resumePractice();
    Navigator.of(context, rootNavigator: true).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _keyboardFocusNode.requestFocus();
      unawaited(
        widget.engine.narrateAccessibilityCues([
          'ajuda-fechada',
        ], fallbackText: 'Ajuda fechada. Continue a prática.'),
      );
    });
  }

  KeyEventResult _handlePauseDialogKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape ||
        event.logicalKey == LogicalKeyboardKey.f1) {
      _resumePractice();
      return KeyEventResult.handled;
    }
    final backwards =
        event.logicalKey == LogicalKeyboardKey.arrowUp ||
        (event.logicalKey == LogicalKeyboardKey.tab && keyboard.isShiftPressed);
    final forwards =
        event.logicalKey == LogicalKeyboardKey.arrowDown ||
        (event.logicalKey == LogicalKeyboardKey.tab &&
            !keyboard.isShiftPressed);
    if (backwards || forwards) {
      _movePauseDialogFocus(backwards: backwards);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _movePauseDialogFocus({required bool backwards}) {
    final controls = _pauseDialogFocusOrder;
    final currentIndex = controls.indexWhere(
      (control) => control.node.hasPrimaryFocus,
    );
    final nextIndex = currentIndex == -1
        ? (backwards ? controls.length - 1 : 0)
        : (currentIndex + (backwards ? controls.length - 1 : 1)) %
              controls.length;
    unawaited(_focusPauseDialogControl(controls[nextIndex]));
  }

  Future<void> _focusPauseDialogControl(
    ({FocusNode node, String label, String? cueId}) control,
  ) async {
    final isShortcut = _pauseShortcutFocusNodes.contains(control.node);
    if (!isShortcut) await widget.engine.stopNarration();
    if (!mounted || !_showingPauseDialog) return;
    control.node.requestFocus();
    await widget.engine.stopNarration();
    final focusContext = control.node.context;
    if (focusContext != null && focusContext.mounted) {
      await Scrollable.ensureVisible(focusContext);
    }
    if (isShortcut) return;
    if (control.cueId == null) {
      await widget.engine.narrateAccessibilityText(control.label);
    } else {
      await widget.engine.narrateAccessibilityCues([
        control.cueId!,
      ], fallbackText: control.label);
    }
  }

  Future<void> _narratePauseShortcutFocus(int index, int generation) async {
    await widget.engine.stopNarration();
    if (!mounted ||
        !_showingPauseDialog ||
        generation != _pauseFocusAnnouncementGeneration ||
        !_pauseShortcutFocusNodes[index].hasPrimaryFocus) {
      return;
    }
    final shortcut = _pauseHelpShortcuts[index];
    final fallbackText = '${shortcut.key}: ${shortcut.description}';
    if (shortcut.cueId == null) {
      await widget.engine.narrateAccessibilityText(fallbackText);
    } else {
      await widget.engine.narrateAccessibilityCues([
        shortcut.cueId!,
      ], fallbackText: fallbackText);
    }
  }

  Future<void> _activatePauseHelpShortcut(
    ({String key, String description, String? action, String? cueId}) shortcut,
  ) async {
    _pauseFocusAnnouncementGeneration++;
    final action = shortcut.action;
    if (action == 'resume') {
      _resumePractice();
      return;
    }
    if (action == null) {
      if (shortcut.cueId == null) {
        await widget.engine.narrateAccessibilityText(shortcut.description);
      } else {
        await widget.engine.narrateAccessibilityCues([
          shortcut.cueId!,
        ], fallbackText: shortcut.description);
      }
      return;
    }
    if (action == 'help') {
      await widget.engine.narrateHelp();
      return;
    }
    final exerciseShortcut = ExerciseShortcut.values.firstWhere(
      (candidate) => candidate.name == action,
      orElse: () =>
          throw StateError('Atalho de exercício desconhecido: $action'),
    );
    await _handleShortcut(exerciseShortcut);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_viewModel.status == ExerciseSessionStatus.completed ||
        !_keyboardFocusNode.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    if (event is KeyRepeatEvent && _shortcutFor(event) != null) {
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final shortcut = _shortcutFor(event);
    if (shortcut != null) {
      unawaited(_handleShortcut(shortcut));
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final input = _inputInterpreter.interpret(
      event,
      expectedCharacter: _viewModel.expectedCharacter,
    );
    if (input == null) return KeyEventResult.ignored;
    if (_viewModel.isPaused) return KeyEventResult.handled;
    unawaited(widget.engine.stopNarration());
    unawaited(_viewModel.handleInput(input));
    return KeyEventResult.handled;
  }

  Future<void> _handleShortcut(ExerciseShortcut shortcut) async {
    if (shortcut == ExerciseShortcut.help) {
      await _openPauseDialog(openHelp: true);
      return;
    }
    await widget.engine.stopNarration();
    if (!mounted) return;
    await _viewModel.handleShortcut(
      shortcut,
      lessonPresentation: widget.engine.lesson?.scene?.text,
    );
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = _guidanceKey.currentContext;
      if (context != null) Scrollable.ensureVisible(context);
    });
    final announcement = _viewModel.announcement;
    if (announcement != null) {
      await _narrateShortcut(shortcut, announcement);
    }
  }

  Future<void> _narrateShortcut(
    ExerciseShortcut shortcut,
    String fallbackText,
  ) async {
    if (shortcut == ExerciseShortcut.lessonPresentation) {
      await widget.engine.replayLessonPresentation(fallbackText: fallbackText);
      return;
    }
    final cueIds = switch (shortcut) {
      ExerciseShortcut.nextKey => _nextKeyCueIds(),
      ExerciseShortcut.remaining ||
      ExerciseShortcut.spellRemaining => _remainingCueIds(),
      ExerciseShortcut.repeatExercise => _exerciseCueIds(),
      ExerciseShortcut.repetition => _repetitionCueIds(),
      _ => null,
    };
    if (cueIds == null || !widget.engine.hasAccessibilityCues(cueIds)) {
      await widget.engine.narrateAccessibilityText(fallbackText);
      return;
    }
    await widget.engine.narrateAccessibilityCues(
      cueIds,
      fallbackText: fallbackText,
    );
  }

  List<String>? _nextKeyCueIds() {
    final key = _viewModel.expectedCharacter;
    final keyCueIds = _inputCueIds(key);
    final finger = widget.engine.course.practice.keyFingers[key.toLowerCase()];
    final fingerCueId = switch (finger) {
      'dedo indicador esquerdo' => 'ajuda-dedo-indicador-esquerdo',
      'dedo indicador direito' => 'ajuda-dedo-indicador-direito',
      _ => null,
    };
    if (keyCueIds == null || fingerCueId == null) return null;
    return ['ajuda-proxima-tecla', ...keyCueIds, 'ajuda-de', fingerCueId];
  }

  List<String>? _inputCueIds(String input) {
    final cueIds = <String>[];
    for (final rune in input.runes) {
      final cueId = 'tecla-${String.fromCharCode(rune).toLowerCase()}';
      if (!widget.engine.hasAccessibilityCues([cueId])) return null;
      cueIds.add(cueId);
    }
    return cueIds;
  }

  List<String>? _remainingCueIds() {
    final keyCueIds = _inputCueIds(_viewModel.remainingInput);
    if (keyCueIds == null) return null;
    return ['ajuda-restante-exercicio', ...keyCueIds];
  }

  List<String>? _exerciseCueIds() {
    final keyCueIds = _inputCueIds(_viewModel.exercise.expectedInput!);
    if (keyCueIds == null) return null;
    return ['ajuda-exercicio', ...keyCueIds];
  }

  List<String>? _repetitionCueIds() {
    final repetition = _viewModel.currentRepetition;
    final total = _viewModel.totalRepetitions;
    if (repetition > 15 || total > 15) return null;
    return [
      'ajuda-repeticao',
      'num-${repetition.toString().padLeft(2, '0')}',
      'ajuda-de',
      'num-${total.toString().padLeft(2, '0')}',
    ];
  }

  void _pausePractice() {
    unawaited(_openPauseDialog());
  }

  Future<void> _openPauseDialog({bool openHelp = false}) async {
    if (!_viewModel.isPaused) widget.engine.pausePractice();
    await widget.engine.stopNarration();
    if (!mounted) return;
    await _showPauseDialog(openHelp: openHelp);
  }

  Map<String, String> get _shortcutActions =>
      widget.engine.course.practice.shortcuts.isEmpty
      ? const {
          'F1': 'help',
          'F2': 'nextKey',
          'F3': 'spellRemaining',
          'F4': 'remaining',
          'F5': 'lessonPresentation',
          'F6': 'repeatExercise',
          'F7': 'currentTime',
          'F8': 'statistics',
        }
      : widget.engine.course.practice.shortcuts;

  ExerciseShortcut? _shortcutFor(KeyEvent event) {
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed) {
      return null;
    }
    final control = keyboard.isControlPressed;
    final functionKeys = <LogicalKeyboardKey, String>{
      LogicalKeyboardKey.f1: 'F1',
      LogicalKeyboardKey.f2: 'F2',
      LogicalKeyboardKey.f3: 'F3',
      LogicalKeyboardKey.f4: 'F4',
      LogicalKeyboardKey.f5: 'F5',
      LogicalKeyboardKey.f6: 'F6',
      LogicalKeyboardKey.f7: 'F7',
      LogicalKeyboardKey.f8: 'F8',
    };
    final functionKey = functionKeys[key];
    if (functionKey != null) {
      final action = _shortcutActions[functionKey];
      for (final shortcut in ExerciseShortcut.values) {
        if (shortcut.name == action) return shortcut;
      }
      return null;
    }
    if (key == LogicalKeyboardKey.arrowDown && !control) {
      return ExerciseShortcut.nextKey;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      return control
          ? ExerciseShortcut.spellRemaining
          : ExerciseShortcut.remaining;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      return control
          ? ExerciseShortcut.lessonPresentation
          : ExerciseShortcut.repeatExercise;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      return control ? ExerciseShortcut.accuracy : ExerciseShortcut.repetition;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => KeyboardNavigationLabel(
    label: 'Entrada do exercício. ${_viewModel.exercise.prompt}',
    child: Semantics(
      label: _viewModel.status == ExerciseSessionStatus.completed
          ? null
          : 'Entrada do exercício',
      hint: _viewModel.status == ExerciseSessionStatus.completed
          ? null
          : 'Digite as teclas solicitadas. Tab para acessar os controles.',
      child: Focus(
        focusNode: _keyboardFocusNode,
        onKeyEvent: _handleKeyEvent,
        skipTraversal:
            _viewModel.status == ExerciseSessionStatus.completed ||
            _viewModel.completionError != null,
        canRequestFocus:
            _viewModel.status != ExerciseSessionStatus.completed &&
            _viewModel.completionError == null,
        child: AnimatedBuilder(
          animation: _viewModel,
          builder: (context, _) {
            final spacing = context.courseTheme.spacing;
            if (_viewModel.completionError != null) {
              return _ExerciseOutcome(
                title: 'Resultado aguardando salvamento',
                message: _viewModel.completionError!,
                actionLabel: 'Tentar salvar novamente',
                onContinue: _viewModel.retryCompletion,
              );
            }
            if (_viewModel.status == ExerciseSessionStatus.completed) {
              if (widget.engine.currentLessonAttemptFinished &&
                  !widget.engine.currentLessonCompleted) {
                return _ExerciseOutcome(
                  title: 'Vamos praticar mais',
                  message: _viewModel.timeExpired
                      ? 'O tempo desta prática terminou. Vamos praticar novamente.'
                      : 'Vamos praticar novamente para concluir esta missão. Você pode usar a ajuda.',
                  actionLabel: 'Praticar novamente',
                  onContinue: () async {
                    widget.engine.retryCurrentLesson();
                  },
                );
              }
              if (widget.engine.currentLessonCompleted) {
                final hasNextLesson = widget.engine.nextTarget != null;
                return LessonCompletionScreen(
                  earnedStars: widget.engine.currentLessonStars,
                  averageAccuracy: widget.engine.currentLessonAverageAccuracy,
                  tries: widget.engine.currentLessonTries,
                  exerciseStatistics:
                      widget.engine.currentLessonExerciseStatistics,
                  actionLabel: widget.engine.isModuleReadyForCompletion
                      ? 'Concluir módulo'
                      : hasNextLesson
                      ? 'Próxima missão'
                      : 'Voltar à missão',
                  message: widget.engine.currentLessonCompletionMessage,
                  postSceneIllustration: widget.engine.postSceneIllustration,
                  onContinue: () async {
                    widget.engine.continueAfterExercise();
                  },
                  diary: widget.engine.currentLessonDiary,
                  onDiaryNarration: widget.engine.narrateDiary,
                  onNarrate: widget.engine.courseAudio.speakText,
                  onBack: () => widget.engine.openModule(widget.engine.module!),
                );
              }

              final message =
                  'Precisão desta atividade: ${_viewModel.accuracyPercent}%. '
                  'Continue para a próxima atividade.';
              return _ExerciseOutcome(
                message: message,
                actionLabel: 'Próximo exercício',
                onContinue: () async {
                  widget.engine.continueAfterExercise();
                },
              );
            }

            final expected = _viewModel.exercise.expectedInput!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Exercício ${widget.engine.lesson!.exercises.indexOf(widget.engine.exercise!) + 1} de ${widget.engine.lesson!.exercises.length}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                SizedBox(height: spacing.sm),
                Text(_viewModel.exercise.prompt, textAlign: TextAlign.center),
                SizedBox(height: spacing.md),
                TickerMode(
                  enabled: !_viewModel.isPaused,
                  child: DvxKeyPrompt(
                    value: expected,
                    nextCharacter: _viewModel.expectedCharacter,
                    inputIndex: _viewModel.inputIndex,
                    isPaused: _viewModel.isPaused,
                  ),
                ),
                SizedBox(height: spacing.md),
                if (_viewModel.totalRepetitions > 1)
                  Text(
                    'Repetição ${_viewModel.currentRepetition} de ${_viewModel.totalRepetitions}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                SizedBox(height: spacing.md),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: spacing.sm,
                  runSpacing: spacing.sm,
                  children: [
                    if (!_viewModel.isPaused)
                      KeyboardNavigationLabel(
                        label: 'Pausar prática',
                        child: OutlinedButton.icon(
                          onPressed: _pausePractice,
                          icon: const Icon(Icons.pause),
                          label: const Text('Pausar prática'),
                        ),
                      ),
                    KeyboardNavigationLabel(
                      label: 'Ajuda F1',
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            unawaited(_openPauseDialog(openHelp: true)),
                        icon: const Icon(Icons.help_outline),
                        label: const Text('Ajuda F1'),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: spacing.md),
                Text(
                  'Ao sair, os exercícios concluídos ficam salvos. '
                  'Este exercício recomeça quando você voltar.',
                  style: Theme.of(context).textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: spacing.md),
                DvxGameCard(
                  key: _guidanceKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Ajuda do exercício',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      SizedBox(height: spacing.sm),
                      Semantics(
                        container: true,
                        label: 'F1 — pausa a prática e abre ajuda e atalhos. Seta para baixo — próxima letra e dedo. Seta para cima — repetir o exercício.',
                        child: const ExcludeSemantics(
                          child: Text(
                            'F1: ajuda e pausa · ↓: próxima tecla · ↑: exercício',
                          ),
                        ),
                      ),
                      if (_viewModel.isPaused) ...[
                        SizedBox(height: spacing.sm),
                        const Text('Prática pausada. O tempo está parado.'),
                      ],
                      SizedBox(height: spacing.md),
                      DvxFeedback(
                        kind: switch (_viewModel.status) {
                          ExerciseSessionStatus.waitingForInput =>
                            DvxFeedbackKind.waiting,
                          ExerciseSessionStatus.correctAnswer =>
                            DvxFeedbackKind.success,
                          ExerciseSessionStatus.incorrectAnswer =>
                            DvxFeedbackKind.error,
                          ExerciseSessionStatus.completed =>
                            DvxFeedbackKind.completed,
                        },
                        message:
                            _viewModel.announcement ??
                            (_viewModel.spellOut
                                ? 'Próxima tecla: ${_viewModel.nextKeyDescription}.'
                                : 'Exercício: ${_viewModel.exercise.expectedInput}.'),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

final class _ExerciseOutcome extends StatefulWidget {
  const _ExerciseOutcome({
    this.title = 'Exercício concluído!',
    required this.message,
    required this.actionLabel,
    required this.onContinue,
  });

  final String title;
  final String message;
  final String actionLabel;
  final Future<void> Function() onContinue;

  @override
  State<_ExerciseOutcome> createState() => _ExerciseOutcomeState();
}

final class _ExerciseOutcomeState extends State<_ExerciseOutcome> {
  bool _isContinuing = false;
  final _continueFocusNode = FocusNode(debugLabel: 'continuar exercício');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _continueFocusNode.requestFocus();
      Scrollable.ensureVisible(_continueFocusNode.context!);
    });
  }

  @override
  void dispose() {
    _continueFocusNode.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_isContinuing) return;
    setState(() => _isContinuing = true);
    try {
      await widget.onContinue();
    } finally {
      if (mounted) setState(() => _isContinuing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = context.courseTheme.spacing;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: EdgeInsets.all(spacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium,
                ),
              ),
              SizedBox(height: spacing.md),
              Semantics(
                liveRegion: true,
                label: widget.message,
                child: ExcludeSemantics(
                  child: Text(
                    widget.message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
              SizedBox(height: spacing.lg),
              KeyboardNavigationLabel(
                label: widget.actionLabel,
                child: FilledButton.icon(
                  focusNode: _continueFocusNode,
                  onPressed: _isContinuing ? null : _continue,
                  icon: _isContinuing
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.arrow_forward),
                  label: Text(
                    _isContinuing ? 'Carregando...' : widget.actionLabel,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
