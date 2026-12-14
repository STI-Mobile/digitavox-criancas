import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../application/course_journey_engine.dart';
import '../domain/content/course_catalog.dart';
import '../domain/progress/student_progress.dart';
import 'course_navigation_tile.dart';
import 'course_scene.dart';
import 'design_system/components/dvx_game_components.dart';
import 'design_system/course_theme/course_theme.dart';
import 'exercise_screen.dart';
import 'keyboard_navigation.dart';
import 'scene_screen.dart';

final class CourseJourneyScreen extends StatefulWidget {
  const CourseJourneyScreen({
    required this.engine,
    required this.onThemePreferenceChanged,
    this.profileName = '',
    super.key,
  });

  final CourseJourneyEngine engine;
  final String profileName;
  final ValueChanged<AppThemePreference> onThemePreferenceChanged;

  @override
  State<CourseJourneyScreen> createState() => _CourseJourneyScreenState();
}

final class _CourseJourneyScreenState extends State<CourseJourneyScreen> {
  bool _courseIntroductionComplete = false;
  bool _lessonSceneComplete = false;
  String? _testCompletionError;
  late String _observedLocationKey;

  CourseJourneyEngine get engine => widget.engine;
  bool get _canCompleteMissionForTesting =>
      widget.profileName.trim().toLowerCase() == 'felipaoao';

  @override
  void initState() {
    super.initState();
    _observedLocationKey = engine.locationKey;
    engine.addListener(_handleEngineChanged);
  }

  @override
  void didUpdateWidget(covariant CourseJourneyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.engine == widget.engine) return;
    oldWidget.engine.removeListener(_handleEngineChanged);
    _observedLocationKey = engine.locationKey;
    _lessonSceneComplete = false;
    engine.addListener(_handleEngineChanged);
  }

  @override
  void dispose() {
    engine.removeListener(_handleEngineChanged);
    super.dispose();
  }

  void _handleEngineChanged() {
    final locationKey = engine.locationKey;
    if (locationKey == _observedLocationKey) return;
    _observedLocationKey = locationKey;
    if (_lessonSceneComplete) {
      setState(() => _lessonSceneComplete = false);
    }
  }

  void _completeLessonScene() {
    if (_lessonSceneComplete || !mounted) return;
    setState(() => _lessonSceneComplete = true);
  }

  Future<void> _completeMissionForTesting() async {
    try {
      await engine.completeCurrentLessonForTesting();
      _testCompletionError = null;
    } on Object {
      if (!mounted) return;
      setState(() {
        _testCompletionError =
            'Não foi possível concluir a missão de teste. Tente novamente.';
      });
    }
  }

  CharacterLine? _characterLineFor(
    String text,
    List<ContentAudioCue> cues, {
    String? fallbackCharacterId,
    String? illustrationLineId,
  }) {
    final speechCues = cues
        .where((cue) => cue.type == ContentAudioCueType.speech)
        .toList(growable: false);
    final speaker = speechCues
        .map((cue) => cue.speaker)
        .whereType<String>()
        .firstOrNull;
    final character = widget.engine.course.characters
        .where((character) => character.id == (speaker ?? fallbackCharacterId))
        .firstOrNull;
    if (character == null) return null;
    return CharacterLine(
      character: character,
      text: text,
      cues: speechCues,
      illustrationLineId: illustrationLineId,
    );
  }

  List<CharacterLine> _characterLinesFor(
    ContentScene? scene, {
    CourseIllustration? illustration,
  }) {
    if (scene == null) return const [];
    final lines = <CharacterLine>[];
    for (var index = 0; index < scene.lines.length; index++) {
      final sceneLine = scene.lines[index];
      final illustrationLine = _illustrationLineFor(illustration, index);
      final line = _characterLineFor(
        sceneLine.text.isEmpty
            ? illustrationLine?.imageDescription ?? ''
            : sceneLine.text,
        sceneLine.audioCues,
        fallbackCharacterId: sceneLine.characterId ?? engine.character?.id,
        illustrationLineId: illustrationLine?.id,
      );
      if (line != null) lines.add(line);
    }
    return lines;
  }

  CourseIllustrationLine? _illustrationLineFor(
    CourseIllustration? illustration,
    int index,
  ) {
    if (illustration == null || index >= illustration.lines.length) {
      return null;
    }
    return illustration.lines[index];
  }

  List<CharacterLine> _postSceneCharacterLinesFor(
    ContentPostScene? postScene,
    CourseIllustration? illustration,
  ) {
    if (postScene == null) return const [];
    final lines = <CharacterLine>[];
    for (var index = 0; index < postScene.lines.length; index++) {
      final sceneLine = postScene.lines[index];
      final illustrationLine = _illustrationLineFor(illustration, index);
      final line = _characterLineFor(
        sceneLine.text.isEmpty
            ? illustrationLine?.imageDescription ??
                  illustration?.imageDescription ??
                  ''
            : sceneLine.text,
        sceneLine.audioCues,
        fallbackCharacterId: sceneLine.characterId,
        illustrationLineId: illustrationLine?.id,
      );
      if (line != null) lines.add(line);
    }
    return lines;
  }

  Widget _lessonScene({required VoidCallback onComplete}) {
    final scene = engine.scene;
    if (scene == null) return const SizedBox.shrink();
    final lines = _characterLinesFor(scene, illustration: engine.illustration);
    if (lines.isEmpty) {
      return CourseScene(
        scene: scene,
        character: engine.character,
        illustration: engine.illustration,
      );
    }

    return SceneScreen(
      key: ValueKey('${engine.locationKey}/scene'),
      engine: engine,
      lines: lines,
      illustration: engine.illustration,
      onComplete: onComplete,
      continuationLabel: 'Continuar para os exercícios',
      continuationFocusOrder: 0,
      narrationControls: ({cues}) => _narrationControls(cues: cues),
    );
  }

  Future<void> _selectTheme(AppThemePreference preference) async {
    await widget.engine.catalog.updateThemePreference(preference);
    widget.onThemePreferenceChanged(preference);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        widget.engine.canGoBack) {
      widget.engine.back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.engine,
    builder: (context, _) => KeyboardNavigation(
      key: ValueKey('keyboard-${widget.engine.locationKey}'),
      onNavigate: () => unawaited(widget.engine.stopNarration()),
      onAnnounce: widget.engine.narrateAccessibilityText,
      orderedTraversal: widget.engine.stage == JourneyStage.lesson,
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: _handleKeyEvent,
        child: PopScope(
          canPop: !widget.engine.canGoBack,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) widget.engine.back();
          },
          child: Builder(
            builder: (context) {
              final preference =
                  widget.engine.catalog.progress.settings.themePreference;
              final courseTheme = DvxCourseThemes.resolve(
                widget.engine.course.themeId,
              ).resolve(preference);
              final lessonHasNarratedScene =
                  widget.engine.stage == JourneyStage.lesson &&
                  _characterLinesFor(widget.engine.scene).isNotEmpty;
              final canShowLessonContent =
                  !lessonHasNarratedScene || _lessonSceneComplete;
              return DvxGameScaffold(
                courseTheme: courseTheme,
                bottomNavigationBar:
                    widget.engine.stage == JourneyStage.exercise ||
                        widget.engine.stage == JourneyStage.lesson
                    ? Builder(
                        builder: (context) =>
                            _missionFooter(
                              context,
                              autofocus: canShowLessonContent,
                            ) ??
                            const SizedBox.shrink(),
                      )
                    : null,
                leading: widget.engine.canGoBack
                    ? _focusOrderIfLesson(
                        5,
                        KeyboardNavigationLabel(
                          label: switch (widget.engine.stage) {
                            JourneyStage.exercise => 'Voltar à missão',
                            JourneyStage.lesson ||
                            JourneyStage.moduleCompletion => 'Voltar ao módulo',
                            _ => 'Voltar ao curso',
                          },
                          child: IconButton(
                            onPressed: widget.engine.back,
                            tooltip: switch (widget.engine.stage) {
                              JourneyStage.exercise => 'Voltar à missão',
                              JourneyStage.lesson ||
                              JourneyStage.moduleCompletion =>
                                'Voltar ao módulo',
                              _ => 'Voltar ao curso',
                            },
                            icon: const Icon(Icons.arrow_back),
                          ),
                        ),
                      )
                    : null,
                title: switch (widget.engine.stage) {
                  JourneyStage.course => 'Digitavox',
                  JourneyStage.module => 'Módulo',
                  JourneyStage.lesson => 'Missão',
                  JourneyStage.exercise =>
                    widget.engine.currentLessonCompleted
                        ? 'Missão concluída'
                        : widget.engine.lesson!.title,
                  JourneyStage.moduleCompletion => 'Conclusão do módulo',
                },
                actions: widget.engine.stage == JourneyStage.exercise
                    ? const <Widget>[]
                    : [
                        _focusOrderIfLesson(
                          6,
                          DvxThemeSelector(
                            preference: preference,
                            onSelected: _selectTheme,
                            onAnnounce: widget.engine.narrateAccessibilityText,
                          ),
                        ),
                      ],
                body: Builder(
                  builder: (context) {
                    return Semantics(
                      key: ValueKey(widget.engine.locationKey),
                      scopesRoute: true,
                      namesRoute: true,
                      label:
                          widget.engine.stage == JourneyStage.exercise &&
                              widget.engine.currentLessonCompleted
                          ? 'Missão concluída. ${widget.engine.lesson!.title}'
                          : widget.engine.title,
                      explicitChildNodes: true,
                      child: SingleChildScrollView(
                        key: PageStorageKey(widget.engine.locationKey),
                        padding: EdgeInsets.all(context.courseTheme.spacing.lg),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 760),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (widget.engine.stage !=
                                    JourneyStage.exercise) ...[
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      widget.engine.title,
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineMedium,
                                    ),
                                  ),
                                  SizedBox(
                                    height: context.courseTheme.spacing.md,
                                  ),
                                ],
                                ...switch (widget.engine.stage) {
                                  JourneyStage.course => _course(context),
                                  JourneyStage.module => _module(context),
                                  JourneyStage.lesson => [
                                    _lessonScene(
                                      onComplete: _completeLessonScene,
                                    ),
                                    if (canShowLessonContent)
                                      ..._lesson(context),
                                  ],
                                  JourneyStage.moduleCompletion => [
                                    _ModuleCompletion(
                                      engine: widget.engine,
                                      illustration:
                                          widget.engine.postSceneIllustration,
                                      lines: _postSceneCharacterLinesFor(
                                        widget.engine.module?.postScene,
                                        widget.engine.postSceneIllustration,
                                      ),
                                      narrationControls: ({cues}) =>
                                          _narrationControls(cues: cues),
                                    ),
                                  ],
                                  JourneyStage.exercise => [
                                    ExerciseScreen(
                                      key: ValueKey(widget.engine.session),
                                      engine: widget.engine,
                                    ),
                                  ],
                                },
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    ),
  );

  List<Widget> _course(BuildContext context) {
    final spacing = context.courseTheme.spacing;
    final engine = widget.engine;
    if (!_courseIntroductionComplete && engine.hasCharacterIntroduction) {
      final scene = engine.scene!;
      final lines = _characterLinesFor(
        scene,
        illustration: engine.illustration,
      );
      if (lines.length > 1) {
        return [
          SceneScreen(
            engine: engine,
            lines: lines,
            illustration: engine.illustration,
            onComplete: () =>
                setState(() => _courseIntroductionComplete = true),
            narrationControls: ({cues}) => _narrationControls(cues: cues),
          ),
        ];
      }
    }

    final target = engine.resumeTarget;
    return [
      if (engine.course.isDemo) ...[
        Semantics(
          label: 'Aviso: conteúdo de demonstração, não é conteúdo pedagógico definitivo.',
          child: const Text('DEMO'),
        ),
        SizedBox(height: spacing.md),
      ],
      Text(
        '${engine.completedMissionCount} de ${engine.missionCount} missões concluídas',
      ),
      SizedBox(height: spacing.lg),
      if (target != null || engine.hasPendingModuleCompletion) ...[
        KeyboardNavigationLabel(
          label: engine.hasPendingModuleCompletion
              ? 'Concluir módulo'
              : engine.completedCount == 0
              ? 'Começar curso'
              : 'Continuar curso',
          child: ElevatedButton.icon(
            autofocus: true,
            onPressed: engine.resume,
            icon: const Icon(Icons.play_arrow),
            label: Text(
              engine.hasPendingModuleCompletion
                  ? 'Concluir módulo'
                  : engine.completedCount == 0
                  ? 'Começar curso'
                  : 'Continuar curso',
            ),
          ),
        ),
        SizedBox(height: spacing.sm),
        if (target != null) Text('Próxima missão: ${target.lesson.title}'),
      ] else
        Text(
          engine.completedCount == engine.exerciseCount
              ? 'Curso concluído! Abra um módulo para praticar novamente.'
              : 'Nenhum exercício pendente disponível. Você pode explorar os módulos e refazer atividades concluídas.',
        ),
      SizedBox(height: spacing.lg),
      for (final (index, module) in engine.course.modules.indexed)
        CourseNavigationTile(
          autofocus:
              target == null &&
              !engine.hasPendingModuleCompletion &&
              index == 0,
          title: module.title,
          description:
              '${module.lessons.where((lesson) => !engine.isOptionalLesson(lesson)).length} missões · Abrir módulo',
          onPressed: () => engine.openModule(module),
        ),
      SizedBox(height: spacing.md),
      KeyboardNavigationLabel(
        label: 'Rever introdução do curso',
        child: OutlinedButton.icon(
          onPressed: () {
            setState(() => _courseIntroductionComplete = false);
            engine.openCourse();
          },
          icon: const Icon(Icons.replay),
          label: const Text('Rever introdução'),
        ),
      ),
    ];
  }

  Widget _narrationControls({List<ContentAudioCue>? cues}) {
    final configuration = cues == null
        ? null
        : CourseAudioConfiguration(start: cues);
    final canReplay = configuration == null
        ? engine.canReplayNarration
        : engine.courseAudio.hasCues(configuration, CourseAudioEvent.start);

    Future<void> replay() => configuration == null
        ? engine.replayNarration()
        : engine.courseAudio.play(configuration, CourseAudioEvent.start);

    return DvxNarrationControls(
      canReplay: canReplay,
      onReplay: () => unawaited(replay()),
      onStop: () => unawaited(engine.stopNarration()),
      firstFocusOrder: engine.stage == JourneyStage.lesson ? 2 : null,
    );
  }

  Widget _focusOrderIfLesson(int order, Widget child) =>
      engine.stage == JourneyStage.lesson
      ? FocusTraversalOrder(
          order: NumericFocusOrder(order.toDouble()),
          child: child,
        )
      : child;

  List<Widget> _module(BuildContext context) {
    final spacing = context.courseTheme.spacing;
    return [
      if (engine.scene != null) ...[
        Text(engine.scene!.text),
        SizedBox(height: spacing.md),
      ],
      if (engine.isModuleReadyForCompletion) ...[
        KeyboardNavigationLabel(
          label: 'Concluir módulo',
          child: FilledButton(
            autofocus: true,
            onPressed: () => engine.openModuleCompletion(engine.module!),
            child: const Text('Concluir módulo'),
          ),
        ),
        SizedBox(height: spacing.md),
      ],
      for (final (index, lesson) in engine.module!.lessons.indexed)
        CourseNavigationTile(
          autofocus:
              !engine.isModuleReadyForCompletion &&
              engine.isLessonUnlocked(lesson) &&
              index == 0,
          title: lesson.title,
          description: !engine.isLessonUnlocked(lesson)
              ? 'Bloqueada · Conclua a missão anterior para continuar.'
              : engine.completedIn(lesson) == lesson.exercises.length
              ? 'Concluída · Praticar novamente'
              : engine.isOptionalLesson(lesson)
              ? 'Opcional · Jogar quando quiser'
              : engine.completedIn(lesson) > 0
              ? 'Em andamento · Continuar missão'
              : 'Disponível · Começar missão',
          earnedStars: engine.earnedStarsFor(lesson),
          completed: engine.isLessonCompleted(lesson),
          onPressed: engine.isLessonUnlocked(lesson)
              ? () => engine.openLesson(engine.module!, lesson)
              : null,
        ),
    ];
  }

  Widget? _missionFooter(BuildContext context, {required bool autofocus}) {
    final spacing = context.courseTheme.spacing;
    final lesson = engine.lesson!;
    final pending = engine.pendingIn(lesson);
    final completed = engine.completedIn(lesson);
    final target =
        pending ??
        (engine.isLessonCompleted(lesson)
            ? lesson.exercises
                  .where(
                    (exercise) => engine.isExerciseUnlocked(lesson, exercise),
                  )
                  .firstOrNull
            : null);
    final showTestAction =
        _canCompleteMissionForTesting && !engine.isLessonCompleted(lesson);
    if (target == null && !showTestAction) return null;
    final label = pending == null
        ? 'Praticar missão novamente'
        : completed == 0
        ? 'Começar missão'
        : 'Continuar missão';
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: spacing.lg,
          vertical: spacing.sm,
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (engine.stage == JourneyStage.lesson && target != null)
                  _focusOrderIfLesson(
                    4,
                    KeyboardNavigationLabel(
                      label: label,
                      child: ElevatedButton.icon(
                        autofocus: autofocus,
                        onPressed: () =>
                            engine.openExercise(engine.module!, lesson, target),
                        icon: const Icon(Icons.play_arrow),
                        label: Text(label),
                      ),
                    ),
                  ),
                if (showTestAction) ...[
                  if (engine.stage == JourneyStage.lesson)
                    SizedBox(height: spacing.sm),
                  KeyboardNavigationLabel(
                    label: 'Concluir missão (teste)',
                    child: OutlinedButton(
                      onPressed: _completeMissionForTesting,
                      child: const Text('Concluir missão (teste)'),
                    ),
                  ),
                ],
                if (_testCompletionError case final error?)
                  Semantics(liveRegion: true, child: Text(error)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _lesson(BuildContext context) {
    final spacing = context.courseTheme.spacing;
    final lesson = engine.lesson!;
    final completed = engine.completedIn(lesson);
    final pending = engine.pendingIn(lesson);
    final following = engine.followingLesson;
    final firstAvailableIndex = lesson.exercises.indexWhere(
      (exercise) => engine.isExerciseUnlocked(lesson, exercise),
    );
    return [
      Text('${lesson.exercises.length} exercícios nesta missão'),
      SizedBox(height: spacing.sm),
      if (completed > 0) ...[
        DvxProgressIndicator(
          completed: completed,
          total: lesson.exercises.length,
        ),
        SizedBox(height: spacing.md),
      ],
      if (pending == null)
        Text(
          engine.isLessonCompleted(lesson)
              ? 'Missão concluída! Você pode praticar novamente.'
              : 'Conclua a missão anterior para liberar esta atividade.',
        ),
      SizedBox(height: spacing.md),
      Semantics(
        header: true,
        child: Text(
          'Exercícios da missão',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      SizedBox(height: spacing.sm),
      for (final (index, exercise) in lesson.exercises.indexed)
        CourseNavigationTile(
          autofocus: pending == null && index == firstAvailableIndex,
          title: '${index + 1}. ${exercise.title}',
          description: !engine.isExerciseUnlocked(lesson, exercise)
              ? 'Conclua o exercício anterior para liberar.'
              : engine.isCompleted(lesson, exercise)
              ? 'Concluído · Refazer exercício'
              : 'Iniciar exercício',
          completed: engine.isCompleted(lesson, exercise),
          onPressed: engine.isExerciseUnlocked(lesson, exercise)
              ? () => engine.openExercise(engine.module!, lesson, exercise)
              : null,
          onHover: engine.courseAudio.speakText,
        ),
      if (following != null && engine.isLessonUnlocked(following.lesson))
        KeyboardNavigationLabel(
          label: 'Próxima missão: ${following.lesson.title}',
          child: OutlinedButton(
            onPressed: () =>
                engine.openLesson(following.module, following.lesson),
            child: Text('Próxima missão: ${following.lesson.title}'),
          ),
        ),
    ];
  }
}

final class _ModuleCompletion extends StatefulWidget {
  const _ModuleCompletion({
    required this.engine,
    required this.illustration,
    required this.lines,
    required this.narrationControls,
  });

  final CourseJourneyEngine engine;
  final CourseIllustration? illustration;
  final List<CharacterLine> lines;
  final Widget Function({List<ContentAudioCue>? cues}) narrationControls;

  @override
  State<_ModuleCompletion> createState() => _ModuleCompletionState();
}

final class _ModuleCompletionState extends State<_ModuleCompletion> {
  bool _saving = false;
  bool _postSceneComplete = false;
  String? _error;

  Future<void> _continue() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.engine.completeModuleEvent();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível salvar a conclusão. Tente novamente.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.engine;
    final error = _error ?? engine.moduleCompletionError;
    final spacing = context.courseTheme.spacing;
    if (!_postSceneComplete && widget.lines.isNotEmpty) {
      return SceneScreen(
        key: ValueKey('${engine.locationKey}/post-scene'),
        engine: engine,
        lines: widget.lines,
        illustration: widget.illustration,
        onComplete: () => setState(() => _postSceneComplete = true),
        continuationLabel: 'Ver recompensas do módulo',
        narrationControls: widget.narrationControls,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CeremonyRewards(rewardLabels: engine.moduleRewardLabels),
        if (error != null) ...[
          Semantics(liveRegion: true, child: Text(error)),
          SizedBox(height: spacing.md),
        ],
        KeyboardNavigationLabel(
          label: 'Voltar ao módulo',
          child: FilledButton(
            autofocus: true,
            onPressed: _saving ? null : _continue,
            child: Text(_saving ? 'Salvando...' : 'Voltar ao módulo'),
          ),
        ),
        SizedBox(height: spacing.sm),
        KeyboardNavigationLabel(
          label: 'Rever cerimônia',
          child: OutlinedButton.icon(
            onPressed: widget.lines.isEmpty
                ? engine.replayModuleEvent
                : () => setState(() => _postSceneComplete = false),
            icon: const Icon(Icons.volume_up_outlined),
            label: const Text('Rever cerimônia'),
          ),
        ),
      ],
    );
  }
}

final class CeremonyRewards extends StatelessWidget {
  const CeremonyRewards({required this.rewardLabels, super.key});

  final List<String> rewardLabels;

  @override
  Widget build(BuildContext context) {
    final spacing = context.courseTheme.spacing;
    final badgeLabel = rewardLabels.isNotEmpty ? rewardLabels.first : null;

    return Center(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: spacing.sm),
            child: Semantics(
              label: 'Recompensas',
              child: Text('Suas Recompensas!'),
            ),
          ),
          if (badgeLabel != null)
            Padding(
              padding: EdgeInsets.only(bottom: spacing.sm),
              child: Center(child: Text(badgeLabel)),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: const [
              _CeremonyAlien(
                name: 'Zorp',
                description: 'acenando, posicionado à esquerda',
                imageAsset:
                    'assets/images/space/module1/alien_zorp_acenando.png',
              ),
              _CeremonyAlien(
                name: 'Nebulon',
                description: 'de frente, posicionado ao centro',
                imageAsset:
                    'assets/images/space/module1/alien_nebulon_frente.png',
              ),
              _CeremonyAlien(
                name: 'Blib-Blub',
                description: 'acenando à esquerda, posicionado à direita',
                imageAsset: 'assets/images/space/module1/alien_blib_blub_acenando_esquerda.png',
              ),
            ],
          ),
          SizedBox(height: spacing.md),
        ],
      ),
    );
  }
}

final class _CeremonyAlien extends StatelessWidget {
  const _CeremonyAlien({
    required this.name,
    required this.description,
    required this.imageAsset,
  });

  final String name;
  final String description;
  final String imageAsset;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      image: true,
      label: '$name, $description',
      child: ExcludeSemantics(
        child: Image.asset(imageAsset, height: 160, fit: BoxFit.contain),
      ),
    ),
  );
}
