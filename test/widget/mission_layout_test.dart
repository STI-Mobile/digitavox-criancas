import 'dart:convert';
import 'dart:io';

import 'package:digitavox_criancas/src/application/audio/audio_cue.dart';
import 'package:digitavox_criancas/src/application/course_audio_orchestrator.dart';
import 'package:digitavox_criancas/src/application/course_catalog_view_model.dart';
import 'package:digitavox_criancas/src/application/course_journey_engine.dart';
import 'package:digitavox_criancas/src/data/persistence/in_memory_progress_repository.dart';
import 'package:digitavox_criancas/src/domain/content/course_catalog.dart';
import 'package:digitavox_criancas/src/domain/progress/student_progress.dart';
import 'package:digitavox_criancas/src/presentation/course_journey_screen.dart';
import 'package:digitavox_criancas/src/presentation/course_scene.dart';
import 'package:digitavox_criancas/src/presentation/design_system/app_theme/dvx_app_theme.dart';
import 'package:digitavox_criancas/src/presentation/design_system/components/dvx_game_components.dart';
import 'package:digitavox_criancas/src/presentation/design_system/course_theme/course_theme.dart';
import 'package:digitavox_criancas/src/presentation/keyboard_navigation.dart';
import 'package:digitavox_criancas/src/presentation/scene_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/journey_fixture.dart';
import '../support/recording_audio_guidance.dart';

void main() {
  late CourseCatalogViewModel catalog;
  late CourseJourneyEngine engine;
  late RecordingAudioGuidance audio;

  tearDown(() async {
    engine.dispose();
    catalog.dispose();
    await audio.dispose();
  });

  Future<void> pumpJourney(WidgetTester tester, {CourseCatalog? source}) async {
    catalog = CourseCatalogViewModel(
      courseCatalog: source ?? JourneyFixtureCatalog(),
      progressRepository: InMemoryProgressRepository(),
    );
    await catalog.initialize();
    audio = RecordingAudioGuidance();
    engine = CourseJourneyEngine(
      course: catalog.courses.single,
      catalog: catalog,
      courseAudio: CourseAudioOrchestrator(audioGuidance: audio),
    );

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: DvxAppTheme.resolve(AppThemePreference.standard),
        home: CourseJourneyScreen(
          engine: engine,
          onThemePreferenceChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> startMission(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Começar curso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Começar curso'));
    await tester.pumpAndSettle();
    await _continueScene(tester);
    await tester.ensureVisible(find.text('Começar missão'));
    await tester.tap(find.text('Começar missão'));
    await tester.pumpAndSettle();
  }

  testWidgets('briefing illustration disappears before practice and results', (
    tester,
  ) async {
    await pumpJourney(tester);
    await tester.tap(find.text('Começar curso'));
    await tester.pumpAndSettle();
    expect(engine.stage, JourneyStage.lesson);
    expect(find.byType(SceneScreen), findsOneWidget);
    expect(find.byType(CourseScene), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Ouvir apresentação'), findsOneWidget);
    expect(find.text('Exercícios da missão'), findsNothing);
    expect(find.text('Começar missão'), findsOneWidget);
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('Exercícios da missão'), findsOneWidget);
    await tester.ensureVisible(find.text('Começar missão'));
    await tester.tap(find.text('Começar missão'));
    await tester.pumpAndSettle();
    expect(find.byType(CourseScene), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(find.text('Exercício 1 de 3'), findsOneWidget);
    expect(find.text('Ouvir apresentação'), findsNothing);
    expect(find.byTooltip('Alterar tema visual'), findsNothing);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'entrada do exercício',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, character: 'f');
    await tester.pumpAndSettle();
    expect(engine.session!.completionError, isNull);
    expect(
      engine.session!.totalInputs,
      1,
      reason: engine.session!.announcement,
    );
    expect(find.text('Exercício concluído!'), findsOneWidget);
    expect(find.text('Exercício 1 de 3'), findsNothing);
    expect(find.byType(DvxKeyPrompt), findsNothing);
    expect(find.byType(Image), findsNothing);
    expect(_focusedLabel(), 'Próximo exercício');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mission start stays available and is announced during the scene',
    (tester) async {
      await pumpJourney(tester);
      engine.resume();
      await tester.pumpAndSettle();

      expect(find.byType(SceneScreen), findsOneWidget);
      expect(find.text('Começar missão'), findsOneWidget);
      expect(find.text('Exercícios da missão'), findsNothing);

      final visited = <String?>[];
      final cancellationsBeforeContinueFocus = audio.events
          .where((event) => event == 'cancel')
          .length;
      final continueContext = tester.element(
        find.descendant(
          of: find.byKey(const ValueKey('continue-to-course')),
          matching: find.text('Continuar'),
        ),
      );
      Focus.of(continueContext).requestFocus();
      await tester.pumpAndSettle();
      expect(_focusedLabel(), 'Continuar para os exercícios');
      expect(
        audio.events.where((event) => event == 'cancel').length,
        greaterThan(cancellationsBeforeContinueFocus),
      );
      expect(
        audio.playedCues.whereType<SpeechCue>().last.text,
        'Continuar para os exercícios',
      );
      visited.add(_focusedLabel());

      for (var attempt = 1; attempt < 6; attempt++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        visited.add(_focusedLabel());
      }

      expect(visited, [
        'Continuar para os exercícios',
        'Ouvir apresentação',
        'Parar áudio',
        'Começar missão',
        'Voltar ao módulo',
        'Alterar tema visual. Escuro',
      ]);
      expect(
        audio.playedCues.whereType<SpeechCue>().map((cue) => cue.text),
        contains('Começar missão'),
      );
      expect(find.text('Exercícios da missão'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('mission exercises announce their labels on hover', (
    tester,
  ) async {
    await pumpJourney(tester);
    engine.resume();
    await tester.pumpAndSettle();
    await _continueScene(tester);

    expect(find.text('Exercícios da missão'), findsOneWidget);
    expect(find.byType(ExpansionTile), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    for (final (index, exercise) in engine.lesson!.exercises.indexed) {
      final title = '${index + 1}. ${exercise.title}';
      final tile = find.widgetWithText(OutlinedButton, title);
      expect(tile, findsOneWidget);
      await tester.ensureVisible(tile);
      await mouse.moveTo(tester.getCenter(tile));
      await tester.pumpAndSettle();
      expect(
        audio.playedCues.whereType<SpeechCue>().last.text,
        startsWith(title),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('manual pause opens the pause dialog and resumes typing', (
    tester,
  ) async {
    await pumpJourney(tester);
    await startMission(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusedLabel(), 'Pausar prática');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(engine.session!.isPaused, isTrue);
    expect(find.text('Prática pausada'), findsOneWidget);
    expect(
      find.text(
        'Prática pausada. Pressione esc ou F1 para retomar, navegue utilizando as setas ou tab',
      ),
      findsOneWidget,
    );
    expect(find.text('Retomar'), findsOneWidget);
    expect(find.text('Retomar prática'), findsNothing);
    expect(find.text('Abrir Ajuda'), findsOneWidget);
    expect(
      audio.playedCues.whereType<SpeechCue>().last.text,
      'Prática pausada. Pressione esc ou F1 para retomar, navegue utilizando as setas ou tab',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusedLabel(), 'Abrir Ajuda');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusedLabel(), 'Retomar a prática');
    await tester.tap(find.text('Abrir Ajuda'));
    await tester.pumpAndSettle();
    expect(find.text('F1 - retomar a prática'), findsOneWidget);
    expect(find.text('Fechar Ajuda'), findsNothing);
    expect(find.text('Abrir Ajuda'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, character: 'f');
    await tester.pump();
    expect(engine.session!.typedInput, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(engine.session!.isPaused, isFalse);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'entrada do exercício',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(engine.session!.isPaused, isTrue);
    expect(find.text('Prática pausada'), findsOneWidget);
    expect(find.text('Ajuda · tempo pausado'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(engine.session!.isPaused, isFalse);
    expect(find.text('Prática pausada'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android back dismisses pause help and resumes practice', (
    tester,
  ) async {
    await pumpJourney(tester);
    await startMission(tester);
    await tester.tap(find.text('Ajuda F1'));
    await tester.pumpAndSettle();

    expect(engine.session!.isPaused, isTrue);
    expect(find.text('F1 - retomar a prática'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Prática pausada'), findsNothing);
    expect(engine.session!.isPaused, isFalse);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'entrada do exercício',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a pause dialog after an app interruption', (tester) async {
    await pumpJourney(tester);
    await startMission(tester);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(engine.session!.isPaused, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Prática pausada'), findsOneWidget);
    expect(find.text('Retomar'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Prática pausada. Pressione esc ou F1 para retomar, navegue utilizando as setas ou tab',
      ),
      findsOneWidget,
    );
    final title = tester.widget<Text>(find.text('Prática pausada'));
    expect(title.textAlign, TextAlign.center);
    expect(
      title.style,
      Theme.of(tester.element(find.text('Prática pausada')))
          .textTheme
          .titleLarge,
    );
    final resumeButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Retomar'),
    );
    expect(
      resumeButton.style?.backgroundColor?.resolve({}),
      DvxAppTheme.resolve(AppThemePreference.standard).colorScheme.tertiary,
    );
    expect(
      resumeButton.style?.shape?.resolve({}),
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          tester.element(find.text('Retomar')).courseTheme.radius.md,
        ),
      ),
    );
    final dialogShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(32),
      side: BorderSide(
        color: Theme.of(tester.element(find.byType(Dialog)))
            .colorScheme
            .tertiary,
        width: 3,
      ),
    );
    final dialogSurface = find.byWidgetPredicate(
      (widget) => widget is Material && widget.shape == dialogShape,
    );
    expect(dialogSurface, findsOneWidget);
    final dialogRect = tester.getRect(dialogSurface);
    final buttonRect = tester.getRect(
      find.widgetWithText(TextButton, 'Retomar'),
    );
    expect(buttonRect.center.dy, closeTo(dialogRect.bottom, 0.5));
    expect(buttonRect.top, lessThan(dialogRect.bottom));
    expect(buttonRect.bottom, greaterThan(dialogRect.bottom));

    await tester.tap(find.text('Retomar'));
    await tester.pumpAndSettle();
    expect(engine.session!.isPaused, isFalse);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'entrada do exercício',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('pause dialog contains actionable help shortcuts', (
    tester,
  ) async {
    await pumpJourney(tester);
    await startMission(tester);
    final box = find.widgetWithText(DvxGameCard, 'Ajuda do exercício');
    expect(box, findsOneWidget);
    expect(
      find.descendant(
        of: box,
        matching: find.text(
          'F1: ajuda e pausa · ↓: próxima tecla · ↑: exercício',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: box,
        matching: find.bySemanticsLabel(
          'F1 — pausa a prática e abre ajuda e atalhos. Seta para baixo — próxima letra e dedo. Seta para cima — repetir o exercício.',
        ),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(engine.session!.announcement, 'Próxima tecla: f.');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(engine.session!.announcement, 'Exercício: f.');
    await tester.tap(find.text('Ajuda F1'));
    await tester.pumpAndSettle();
    expect(engine.session!.isPaused, isTrue);
    expect(find.text('Prática pausada'), findsOneWidget);
    expect(find.text('Ajuda · tempo pausado'), findsNothing);
    expect(find.text('Fechar Ajuda'), findsNothing);
    expect(find.byType(TextButton), findsNWidgets(18));
    for (final (icon, label) in [
      (Icons.arrow_downward, 'Seta para baixo'),
      (Icons.arrow_upward, 'Seta para cima'),
      (Icons.arrow_forward, 'Seta para direita'),
      (Icons.arrow_back, 'Seta para esquerda'),
    ]) {
      final arrow = find.byWidgetPredicate(
        (widget) =>
            widget is Icon &&
            widget.icon == icon &&
            widget.semanticLabel == label,
      );
      expect(arrow, findsOneWidget);
    }
    expect(find.text('Seta para baixo - próxima letra e dedo'), findsNothing);
    expect(find.text('- próxima letra e dedo'), findsOneWidget);
    final firstShortcutButton = find.text('F1 - retomar a prática');
    final nextKeyButton = find.text('F2 - próxima letra e dedo');
    expect(firstShortcutButton, findsOneWidget);
    expect(nextKeyButton, findsOneWidget);
    final shortcutButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'F2 - próxima letra e dedo'),
    );
    expect(
      shortcutButton.style?.shape?.resolve({}),
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          tester.element(nextKeyButton).courseTheme.radius.md,
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      audio.playedCues.whereType<SpeechCue>().last.text,
      'Seta para baixo: próxima letra e dedo',
    );
    expect(_focusedLabel(), 'Seta para baixo: próxima letra e dedo');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusedLabel(), 'Seta para cima: repetir o exercício');
    for (var index = 0; index < 15; index++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(_focusedLabel(), 'Escape: retomar a prática');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusedLabel(), 'Retomar a prática');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusedLabel(), 'Seta para baixo: próxima letra e dedo');
    final firstRect = tester.getRect(firstShortcutButton);
    final secondRect = tester.getRect(nextKeyButton);
    expect(firstRect.top, lessThan(secondRect.top));

    await tester.ensureVisible(nextKeyButton);
    await tester.pumpAndSettle();
    await tester.tap(nextKeyButton);
    await tester.pumpAndSettle();
    expect(engine.session!.announcement, 'Próxima tecla: f.');
    expect(engine.session!.isPaused, isTrue);
    expect(find.text('Prática pausada'), findsOneWidget);

    await tester.tap(find.text('Retomar'));
    await tester.pumpAndSettle();
    expect(engine.session!.isPaused, isFalse);
    expect(engine.session!.totalInputs, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pause shortcuts and typed key echoes use declared recordings', (
    tester,
  ) async {
    await rootBundle.load('assets/audio/a11y/atalhos/atalho-seta-baixo.wav');
    final content = jsonDecode(
      File('assets/content/exploradores_espaciais.json').readAsStringSync(),
    ) as Map<String, Object?>;
    await pumpJourney(tester, source: JourneyFixtureCatalog(content));
    final module = engine.course.modules.first;
    final lesson = module.lessons.first;
    engine.openExercise(module, lesson, lesson.exercises.first);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    expect(find.text('Prática pausada'), findsOneWidget);
    audio.sequences.clear();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    var spokenCue = audio.playedCues.whereType<SpeechCue>().last;
    expect(spokenCue.id, 'atalho-seta-baixo');
    expect(
      spokenCue.audioAsset,
      'assets/audio/a11y/atalhos/atalho-seta-baixo.wav',
    );

    final presentationButton = find.text('F5 - apresentação da missão');
    await tester.ensureVisible(presentationButton);
    await tester.pumpAndSettle();
    tester
        .widget<TextButton>(
          find.widgetWithText(TextButton, 'F5 - apresentação da missão'),
        )
        .focusNode!
        .requestFocus();
    await tester.pumpAndSettle();
    spokenCue = audio.playedCues.whereType<SpeechCue>().last;
    expect(spokenCue.id, 'atalho-f5');
    expect(spokenCue.audioAsset, 'assets/audio/a11y/atalhos/atalho-f5.wav');

    await tester.ensureVisible(presentationButton);
    await tester.pumpAndSettle();
    audio.sequences.clear();
    await tester.tap(presentationButton);
    await tester.pumpAndSettle();
    final presentation = audio.playedCues.whereType<SpeechCue>();
    expect(presentation.map((cue) => cue.id), ['m1c1-stella', 'm1c1-zero1']);
    expect(presentation.map((cue) => cue.audioAsset), [
      'assets/audio/demo/stella/m1c1-stella.wav',
      'assets/audio/demo/zero1/m1c1-zero1.wav',
    ]);

    final repeatButton = find.text('F6 - repetir o exercício');
    await tester.ensureVisible(repeatButton);
    await tester.pumpAndSettle();
    audio.sequences.clear();
    await tester.tap(repeatButton);
    await tester.pumpAndSettle();
    expect(audio.playedCues.whereType<SpeechCue>().map((cue) => cue.id), [
      'ajuda-exercicio',
      'tecla-f',
      'tecla-j',
    ]);

    final resumeButton = find.text('Retomar');
    await tester.ensureVisible(resumeButton);
    await tester.pumpAndSettle();
    await tester.tap(resumeButton);
    await tester.pumpAndSettle();
    audio.sequences.clear();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, character: 'f');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ, character: 'j');
    await tester.pumpAndSettle();
    final keyEchoes = audio.playedCues.whereType<SpeechCue>().where(
      (cue) => cue.id == 'tecla-f' || cue.id == 'tecla-j',
    );
    expect(keyEchoes.map((cue) => cue.id), ['tecla-f', 'tecla-j']);
    expect(keyEchoes.map((cue) => cue.audioAsset), [
      'assets/audio/a11y/teclas/tecla-f.wav',
      'assets/audio/a11y/teclas/tecla-j.wav',
    ]);
    engine.pausePractice();
    expect(tester.takeException(), isNull);
  });

  testWidgets('arrow query brings the help box into view with enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpJourney(tester);
    await startMission(tester);
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'entrada do exercício',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final box = find.widgetWithText(DvxGameCard, 'Ajuda do exercício');
    expect(tester.getRect(box).top, greaterThanOrEqualTo(0));
    expect(tester.getRect(box).bottom, lessThanOrEqualTo(800));
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'entrada do exercício',
    );
    expect(engine.session!.totalInputs, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mission result keeps the diary behind one named action', (
    tester,
  ) async {
    final json = journeyJson();
    final course = (json['courses'] as List).single as Map<String, Object?>;
    course['rewards'] = {
      'announcementCues': {
        '3': [
          {
            'id': 'mission-complete-three-stars',
            'type': 'speech',
            'text': 'Missão cumprida, cadete! Três estrelas.',
            'speaker': 'aurora',
          },
        ],
      },
    };
    await pumpJourney(tester, source: JourneyFixtureCatalog(json));
    await startMission(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, character: 'f');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, character: 'f');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ, character: 'j');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ, character: 'j');
    await tester.pumpAndSettle();
    expect(find.text('Missão concluída!'), findsOneWidget);
    const completionMessage = 'Missão cumprida, cadete! Três estrelas.';
    expect(find.text(completionMessage), findsOneWidget);
    expect(
      audio.playedCues
          .whereType<SpeechCue>()
          .map((cue) => cue.text)
          .where((text) => text == completionMessage),
      isNotEmpty,
    );
    expect(
      find.bySemanticsLabel('Você ganhou 3 de 3 estrelas.'),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);
    expect(find.textContaining('Precisão média:'), findsNothing);
    expect(
      audio.playedCues.whereType<SpeechCue>().where(
        (cue) => cue.text.contains('teclas digitadas'),
      ),
      isEmpty,
    );
    expect(_focusedLabel(), 'Próxima missão');
    await tester.ensureVisible(find.text('Ouvir diário de bordo'));
    await tester.tap(find.text('Ouvir diário de bordo'));
    await tester.pumpAndSettle();
    expect(
      audio.playedCues.whereType<SpeechCue>().where(
        (cue) => cue.text.contains('teclas digitadas'),
      ),
      isNotEmpty,
    );
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Diário de bordo'), findsOneWidget);
    expect(find.textContaining('Precisão'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mission result shows its configured post-scene illustration', (
    tester,
  ) async {
    final json = journeyJson();
    final course = (json['courses'] as List).single as Map<String, Object?>;
    final module = (course['modules'] as List).first as Map<String, Object?>;
    final lesson = (module['lessons'] as List).first as Map<String, Object?>;
    lesson['postScene'] = {'illustrationId': 'mission-finale'};
    course['illustrations'] = [
      {
        'id': 'mission-finale',
        'title': 'Missão finalizada',
        'lines': [
          {
            'id': 'final-frame',
            'characterId': 'aurora',
            'imageAsset': 'assets/images/space/module1/aurora.png',
            'imageDescription': 'Aurora desperta após a missão.',
          },
        ],
      },
    ];
    await pumpJourney(tester, source: JourneyFixtureCatalog(json));
    await startMission(tester);
    expect(engine.module, same(engine.course.modules.first));
    expect(engine.lesson, same(engine.module!.lessons.first));
    expect(engine.postSceneIllustration?.id, 'mission-finale');

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, character: 'f');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF, character: 'f');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ, character: 'j');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ, character: 'j');
    await tester.pumpAndSettle();

    expect(find.text('Missão concluída!'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(
      tester.widget<Image>(find.byType(Image)).image,
      isA<AssetImage>().having(
        (image) => image.assetName,
        'assetName',
        'assets/images/space/module1/aurora.png',
      ),
    );
    final illustrationSemantics = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.image == true &&
          widget.properties.label ==
              'Missão finalizada. Aurora desperta após a missão.',
    );
    expect(illustrationSemantics, findsOneWidget);
    final semanticsData = tester.getSemantics(illustrationSemantics);
    expect(semanticsData.label, contains('Aurora desperta após a missão.'));
    expect(semanticsData.flagsCollection.isImage, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('canonical mission prerequisites disable future missions', (
    tester,
  ) async {
    await pumpJourney(
      tester,
      source: JourneyFixtureCatalog(
        jsonDecode(
          File('assets/content/exploradores_espaciais.json').readAsStringSync(),
        ) as Map<String, Object?>,
      ),
    );
    final module = engine.course.modules.first;
    engine.openModule(module);
    await tester.pumpAndSettle();
    final nextMission = find.widgetWithText(
      OutlinedButton,
      module.lessons[1].title,
    );
    expect(tester.widget<OutlinedButton>(nextMission).onPressed, isNull);
    expect(
      tester
          .getSemantics(nextMission)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    expect(_focusedLabel(), startsWith(module.lessons.first.title));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(_focusedLabel(), 'Voltar ao curso');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'briefing start stays visible with narrow screen and enlarged text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpJourney(
        tester,
        source: JourneyFixtureCatalog(
          jsonDecode(
            File('assets/content/exploradores_espaciais.json')
                .readAsStringSync(),
          ) as Map<String, Object?>,
        ),
      );
      engine.resume();
      await tester.pumpAndSettle();
      await _continueScene(tester);
      final start = find.widgetWithText(ElevatedButton, 'Começar missão');
      expect(tester.getRect(start).bottom, lessThanOrEqualTo(800));
      expect(tester.getRect(start).top, greaterThanOrEqualTo(0));
      expect(_focusedLabel(), 'Começar missão');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'entrada do exercício',
      );
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('long targets keep enlarged text and wrap on a narrow display', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpJourney(tester);
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: DvxAppTheme.resolve(AppThemePreference.highContrast),
        home: DvxGameScaffold(
          courseTheme: const SpaceCourseTheme().resolve(
            AppThemePreference.highContrast,
          ),
          title: 'Teste',
          body: const SingleChildScrollView(
            child: DvxKeyPrompt(
              value: 'as asas da sala',
              nextCharacter: 'a',
              inputIndex: 0,
            ),
          ),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel('Exercício: as asas da sala. Próxima tecla: a.'),
      findsOneWidget,
    );
    expect(find.byType(FittedBox), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _continueScene(WidgetTester tester) async {
  for (var attempt = 0; attempt < 8; attempt++) {
    final continueButton = find.text('Continuar');
    if (continueButton.evaluate().isEmpty) return;
    await tester.ensureVisible(continueButton);
    await tester.tap(continueButton);
    await tester.pumpAndSettle();
  }
  expect(find.text('Continuar'), findsNothing);
}

String? _focusedLabel() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<KeyboardNavigationLabel>()
    ?.label;
