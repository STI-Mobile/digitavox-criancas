import 'package:digitavox_criancas/src/application/audio/audio_cue.dart';
import 'package:digitavox_criancas/src/application/audio/audio_guidance_services.dart';
import 'package:digitavox_criancas/src/application/course_audio_orchestrator.dart';
import 'package:digitavox_criancas/src/application/course_catalog_view_model.dart';
import 'package:digitavox_criancas/src/application/course_journey_engine.dart';
import 'package:digitavox_criancas/src/application/exercise_session_view_model.dart';
import 'package:digitavox_criancas/src/data/persistence/in_memory_progress_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/journey_fixture.dart';
import '../../support/recording_audio_guidance.dart';

void main() {
  late CourseCatalogViewModel catalog;
  late CourseJourneyEngine engine;
  late RecordingAudioGuidance audioGuidance;
  late CourseAudioOrchestrator courseAudio;
  late InMemoryProgressRepository repository;

  setUp(() async {
    repository = InMemoryProgressRepository();
    catalog = CourseCatalogViewModel(
      courseCatalog: JourneyFixtureCatalog(),
      progressRepository: repository,
    );
    await catalog.initialize();
    audioGuidance = RecordingAudioGuidance();
    courseAudio = CourseAudioOrchestrator(audioGuidance: audioGuidance);
    engine = CourseJourneyEngine(
      course: catalog.courses.single,
      catalog: catalog,
      courseAudio: courseAudio,
    );
  });

  tearDown(() async {
    engine.dispose();
    catalog.dispose();
    await audioGuidance.dispose();
  });

  test('uses matching accessibility resource instead of dynamic TTS', () async {
    final json = journeyJson();
    final courseJson = (json['courses']! as List).single as Map;
    courseJson['audioResources'] = [
      <String, Object?>{
        'id': 'btn-ouvir-apresentacao',
        'type': 'a11y',
        'text': 'Ouvir Apresentação',
        'speaker': 'zero1',
        'asset': 'assets/audio/a11y/botoes/btn-ouvir-apresentacao.wav',
        'fallback': 'text',
      },
      <String, Object?>{
        'id': 'ajuda-f1',
        'type': 'a11y',
        'text': 'Ajuda F1',
        'speaker': 'zero1',
        'asset': 'assets/audio/a11y/ajuda/ajuda-f1.wav',
        'fallback': 'text',
      },
    ];
    final a11yCatalog = CourseCatalogViewModel(
      courseCatalog: JourneyFixtureCatalog(json),
      progressRepository: InMemoryProgressRepository(),
    );
    await a11yCatalog.initialize();
    final a11yEngine = CourseJourneyEngine(
      course: a11yCatalog.courses.single,
      catalog: a11yCatalog,
      courseAudio: courseAudio,
    );
    addTearDown(() {
      a11yEngine.dispose();
      a11yCatalog.dispose();
    });

    await a11yEngine.narrateAccessibilityText('Ouvir apresentação');

    final cue = audioGuidance.playedCues.single as SpeechCue;
    expect(cue.id, 'btn-ouvir-apresentacao');
    expect(cue.text, 'Ouvir Apresentação');
    expect(
      cue.audioAsset,
      'assets/audio/a11y/botoes/btn-ouvir-apresentacao.wav',
    );

    await a11yEngine.narrateAccessibilityText('Abrir Ajuda');
    expect(audioGuidance.playedCues.map((cue) => cue.id), [
      'btn-ouvir-apresentacao',
      'ajuda-f1',
    ]);
  });

  test(
    'uses JSON accessibility instruction and key cues for exercise start',
    () async {
      final json = journeyJson();
      final courseJson = (json['courses']! as List).single as Map;
      courseJson['audioResources'] = [
        for (final (id, text) in [
          (
            'exercicio-instrucao-geral',
            'Digite as letras que serão apresentadas no exercício.',
          ),
          ('tecla-f', 'F'),
          (
            'exercicio-navegacao',
            'Use Tab para navegar e Enter para confirmar.',
          ),
        ])
          <String, Object?>{
            'id': id,
            'type': 'a11y',
            'text': text,
            'speaker': 'zero1',
            'asset': 'assets/audio/a11y/exercicios/$id.wav',
            'fallback': 'text',
          },
      ];
      final lesson =
          ((((courseJson['modules']! as List).first as Map)['lessons']! as List)
                  .first
              as Map);
      final exercise = ((lesson['exercises']! as List).first as Map);
      exercise.remove('scene');
      final a11yCatalog = CourseCatalogViewModel(
        courseCatalog: JourneyFixtureCatalog(json),
        progressRepository: InMemoryProgressRepository(),
      );
      await a11yCatalog.initialize();
      final a11yEngine = CourseJourneyEngine(
        course: a11yCatalog.courses.single,
        catalog: a11yCatalog,
        courseAudio: courseAudio,
      );
      addTearDown(() {
        a11yEngine.dispose();
        a11yCatalog.dispose();
      });

      _startPending(a11yEngine);
      await pumpEventQueue();

      expect(audioGuidance.playedCues.map((cue) => cue.id), [
        'exercicio-instrucao-geral',
        'tecla-f',
        'exercicio-navegacao',
      ]);
    },
  );

  test('follows JSON order and pauses at each new lesson', () async {
    expect(engine.exercises.map((target) => target.exercise.id), [
      'key-f',
      'sequence-fj',
      'key-j',
      'key-a',
      'key-b',
    ]);
    _startPending(engine);
    expect(engine.exercise!.id, 'key-f');
    await engine.session!.handleInput('f');
    engine.continueAfterExercise();
    await pumpEventQueue();
    expect(engine.exercise!.id, 'sequence-fj');
    await engine.session!.handleInput('f');
    await engine.session!.handleInput('j');
    engine.continueAfterExercise();
    await pumpEventQueue();
    expect(engine.exercise!.id, 'key-j');
    expect(engine.session!.status, ExerciseSessionStatus.waitingForInput);
    await engine.session!.handleInput('j');
    engine.continueAfterExercise();
    await pumpEventQueue();
    expect(engine.stage, JourneyStage.lesson);
    expect(engine.lesson!.id, 'left-hand');
    engine.openExercise(
      engine.module!,
      engine.lesson!,
      engine.pendingIn(engine.lesson!)!,
    );
    await engine.session!.handleInput('a');
    engine.continueAfterExercise();
    await pumpEventQueue();
    expect(engine.module!.id, 'exploration');
    expect(engine.lesson!.id, 'new-key');
    _startPending(engine);
    await engine.session!.handleInput('b');
    engine.continueAfterExercise();
    await pumpEventQueue();
    expect(engine.stage, JourneyStage.module);
    expect(engine.resumeTarget, isNull);
    expect(engine.completedCount, 5);
    expect(engine.exerciseCount, 5);
  });

  test(
    'uses array order rather than exercise ids or hard-coded content',
    () async {
      final json = journeyJson();
      final courseJson =
          (json['courses'] as List).single as Map<String, Object?>;
      final modules = courseJson['modules'] as List;
      courseJson['modules'] = modules.reversed.toList();
      final reorderedCatalog = CourseCatalogViewModel(
        courseCatalog: JourneyFixtureCatalog(json),
        progressRepository: InMemoryProgressRepository(),
      );
      await reorderedCatalog.initialize();
      final reorderedEngine = CourseJourneyEngine(
        course: reorderedCatalog.courses.single,
        catalog: reorderedCatalog,
        courseAudio: courseAudio,
      );
      expect(reorderedEngine.resumeTarget!.exercise.id, 'key-b');
      reorderedEngine.dispose();
      reorderedCatalog.dispose();
    },
  );

  test(
    'restores the next pending exercise and does not duplicate completion',
    () async {
      _startPending(engine);
      final first = engine.exercise!;
      final lesson = engine.lesson!;
      final module = engine.module!;
      await engine.session!.handleInput('f');
      await pumpEventQueue();
      engine.openExercise(module, lesson, first);
      await engine.session!.handleInput('f');
      await pumpEventQueue();
      expect((await repository.load()).totalStars, 0);
      engine.dispose();
      catalog.dispose();
      catalog = CourseCatalogViewModel(
        courseCatalog: JourneyFixtureCatalog(),
        progressRepository: repository,
      );
      await catalog.initialize();
      engine = CourseJourneyEngine(
        course: catalog.courses.single,
        catalog: catalog,
        courseAudio: courseAudio,
      );
      _startPending(engine);
      expect(engine.exercise!.id, 'sequence-fj');
      engine.back();
      expect(engine.stage, JourneyStage.lesson);
      engine.back();
      expect(engine.stage, JourneyStage.module);
      engine.back();
      expect(engine.stage, JourneyStage.course);
    },
  );

  test(
    'plays each visited scene and resolves inherited and overridden characters',
    () async {
      await engine.start();
      expect(engine.character!.id, 'aurora');
      expect(
        (audioGuidance.playedCues.last as SpeechCue).audioAsset,
        'assets/audio/demo/welcome.wav',
      );
      engine.openModule(engine.course.modules.first);
      await pumpEventQueue();
      expect(
        (audioGuidance.playedCues.last as SpeechCue).audioAsset,
        'assets/audio/demo/preparation.wav',
      );
      engine.openLesson(engine.module!, engine.module!.lessons.first);
      await pumpEventQueue();
      expect(engine.character!.id, 'aurora');
      expect(
        (audioGuidance.playedCues.last as SpeechCue).audioAsset,
        'assets/audio/demo/sensors.wav',
      );
      _startPending(engine);
      await pumpEventQueue();
      expect(
        (audioGuidance.playedCues.last as SpeechCue).audioAsset,
        'assets/audio/demo/key_f.wav',
      );
      await engine.session!.handleInput('f');
      engine.continueAfterExercise();
      await pumpEventQueue();
      expect(engine.exercise!.id, 'sequence-fj');
      await engine.session!.handleInput('f');
      await engine.session!.handleInput('j');
      engine.continueAfterExercise();
      await pumpEventQueue();
      expect(engine.character, isNull); // No ancestor illustration in practice.
      expect(
        (audioGuidance.playedCues.last as SpeechCue).audioAsset,
        'assets/audio/demo/key_j.wav',
      );
      engine.back();
      await pumpEventQueue();
      expect(engine.character!.id, 'aurora');
      expect(
        (audioGuidance.playedCues.last as SpeechCue).audioAsset,
        'assets/audio/demo/sensors.wav',
      );
      await engine.stopNarration();
      expect(audioGuidance.events.last, 'cancel');
    },
  );

  test(
    'going back from a module does not replay the course introduction',
    () async {
      await engine.start();
      await pumpEventQueue();
      expect(
        (audioGuidance.playedCues.last as SpeechCue).audioAsset,
        'assets/audio/demo/welcome.wav',
      );

      engine.openModule(engine.course.modules.first);
      await pumpEventQueue();
      expect(
        (audioGuidance.playedCues.last as SpeechCue).audioAsset,
        'assets/audio/demo/preparation.wav',
      );
      final cueCountBeforeBack = audioGuidance.playedCues.length;

      engine.back();
      await pumpEventQueue();

      expect(engine.stage, JourneyStage.course);
      expect(audioGuidance.playedCues, hasLength(cueCountBeforeBack));
      expect(audioGuidance.events.last, 'cancel');
    },
  );

  test(
    'rapid navigation cancels stale audio and does not award progress',
    () async {
      _startPending(engine);
      final oldSession = engine.session!;
      engine.back();
      engine.back();
      engine.openModule(engine.course.modules.last); // No audio in this scene.
      await oldSession.handleInput('f');
      await pumpEventQueue();
      expect(
        audioGuidance.playedCues.where((cue) => cue.id == 'key-f-start'),
        isEmpty,
      );
      expect(engine.completedCount, 0);
      expect(audioGuidance.events.last, anyOf('stop', 'cancel'));
    },
  );

  test(
    'audio failure does not block navigation, answers or persistence',
    () async {
      audioGuidance.playFailure = const AudioServiceException(
        operation: 'playSequence',
        cause: 'falha simulada',
      );
      _startPending(engine);
      await pumpEventQueue();
      await engine.session!.handleInput('f');
      engine.continueAfterExercise();
      await pumpEventQueue();
      expect(engine.exercise!.id, 'sequence-fj');
      expect((await repository.load()).totalStars, 0);
    },
  );

  test(
    'rejects unavailable or foreign targets before changing location',
    () async {
      final json = journeyJson();
      final courses = json['courses'] as List<Object?>;
      final course = courses.single! as Map<String, Object?>;
      final modules = course['modules'] as List<Object?>;
      final moduleJson = modules.first! as Map<String, Object?>;
      final lessons = moduleJson['lessons'] as List<Object?>;
      final lessonJson = lessons.first! as Map<String, Object?>;
      final exercises = lessonJson['exercises'] as List<Object?>;
      final unavailableJson = exercises[1]! as Map<String, Object?>;
      unavailableJson['type'] = 'timed';
      final unavailableCatalog = CourseCatalogViewModel(
        courseCatalog: JourneyFixtureCatalog(json),
        progressRepository: InMemoryProgressRepository(),
      );
      await unavailableCatalog.initialize();
      final unavailableEngine = CourseJourneyEngine(
        course: unavailableCatalog.courses.single,
        catalog: unavailableCatalog,
        courseAudio: courseAudio,
      );
      addTearDown(() {
        unavailableEngine.dispose();
        unavailableCatalog.dispose();
      });
      final unavailableModule = unavailableEngine.course.modules.first;
      final unavailableLesson = unavailableModule.lessons.first;
      final module = engine.course.modules.first;
      expect(
        () => unavailableEngine.openExercise(
          unavailableModule,
          unavailableLesson,
          unavailableLesson.exercises[1],
        ),
        throwsArgumentError,
      );
      expect(
        () => engine.openLesson(
          module,
          engine.course.modules.last.lessons.single,
        ),
        throwsArgumentError,
      );
      expect(engine.stage, JourneyStage.course);
    },
  );
}

void _startPending(CourseJourneyEngine engine) {
  engine.resume();
  expect(engine.stage, JourneyStage.lesson);
  final target = engine.pendingIn(engine.lesson!);
  expect(target, isNotNull);
  engine.openExercise(engine.module!, engine.lesson!, target!);
}
