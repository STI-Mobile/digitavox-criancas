import 'dart:convert';
import 'dart:io';

import 'package:digitavox_criancas/src/domain/content/course_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('schema 5 exige speaker em toda fala', () {
    final json = _document();
    final speech = (_course(json)['audioResources']! as List)
        .cast<Map<String, Object?>>()
        .firstWhere((resource) => resource['type'] == 'speech');
    speech.remove('speaker');

    expect(() => _parse(json), throwsA(isA<CourseContentFormatException>()));
  });

  test('schema 4 aceita fala sem speaker e infere voz nas linhas de cena', () {
    final json = _document()..['schemaVersion'] = 4;
    final lesson = _lesson(json);
    final leadingScene = lesson['leadingScene']! as Map<String, Object?>;
    final firstLine =
        (leadingScene['lines']! as List).first as Map<String, Object?>;
    lesson['leadingScene'] = {
      'narrationCueIds': firstLine['audioCueIds'],
      'instructionCueIds': <String>[],
      'characterId': firstLine['characterId'],
      'illustrationId': leadingScene['illustrationId'],
    };
    final resources = (_course(json)['audioResources']! as List)
        .cast<Map<String, Object?>>();
    for (final resource in resources) {
      if (resource['type'] == 'speech') resource.remove('speaker');
    }

    final course = _parse(json);
    final speechLine = course.modules.single.lessons
        .map((lesson) => lesson.leadingScene)
        .whereType<ContentScene>()
        .expand((scene) => scene.lines)
        .firstWhere(
          (line) => line.audioCues.any(
            (cue) => cue.type == ContentAudioCueType.speech,
          ),
        );
    final speechCue = speechLine.audioCues.firstWhere(
      (cue) => cue.type == ContentAudioCueType.speech,
    );

    expect(speechCue.speaker, speechLine.characterId);
  });

  test('schema 4 rejeita cue não speech em instructionCueIds', () {
    final json = _document()..['schemaVersion'] = 4;
    final lesson = _lesson(json);
    final leadingScene = lesson['leadingScene']! as Map<String, Object?>;
    final firstLine =
        (leadingScene['lines']! as List).first as Map<String, Object?>;
    lesson['leadingScene'] = {
      'narrationCueIds': firstLine['audioCueIds'],
      'instructionCueIds': <String>['sfx-sensor-on'],
      'characterId': firstLine['characterId'],
      'illustrationId': leadingScene['illustrationId'],
    };

    expect(() => _parse(json), throwsA(isA<CourseContentFormatException>()));
  });

  test('schema 4 separa narração entre personagens em scene lines', () {
    final json = _document()..['schemaVersion'] = 4;
    final lesson = _lesson(json);
    lesson['leadingScene'] = {
      'narrationCueIds': <String>['m1c0-stella', 'm1c0-zero1'],
      'instructionCueIds': <String>[],
      'characterId': 'stella',
      'illustrationId': 'scene-c0',
    };

    final course = _parse(json);
    final scene = course.modules.single.lessons
        .map((lesson) => lesson.leadingScene)
        .whereType<ContentScene>()
        .first;

    expect(scene.lines.map((line) => line.characterId), ['stella', 'zero1']);
    expect(scene.lines.expand((line) => line.audioCues).map((cue) => cue.id), [
      'm1c0-stella',
      'm1c0-zero1',
    ]);
  });

  test('rejeita linhas em pós-cena de lição nos schemas 4 e 5', () {
    for (final schemaVersion in [4, 5]) {
      final json = _document()..['schemaVersion'] = schemaVersion;
      final lessonPostScene = _lesson(json)['postScene']! as Map;
      lessonPostScene['lines'] = (_module(json)['postScene']! as Map)['lines'];

      expect(
        () => _parse(json),
        throwsA(isA<CourseContentFormatException>()),
        reason: 'schema $schemaVersion não oferece saída para essas linhas',
      );
    }
  });

  test('schema 5 maps all available story scenes to their image frames', () {
    final course = _parse();
    final lineCounts = {
      for (final illustration in course.illustrations)
        illustration.id: illustration.lines.length,
    };

    expect(lineCounts, {
      'scene-c0': 2,
      'scene-c1': 2,
      'post-scene-c1': 1,
      'scene-c2': 2,
      'post-scene-c2': 1,
      'scene-c3': 2,
      'post-scene-c3': 1,
      'scene-c4': 2,
      'post-scene-c4': 1,
      'scene-c5': 2,
      'post-scene-c5': 1,
      'scene-c6': 2,
      'post-scene-c6': 1,
      'scene-c7': 2,
      'post-scene-c7': 1,
      'scene-c8': 2,
      'scene-c9-launch': 5,
      'scene-c9-aliens': 3,
      'scene-c9-badge': 1,
      'scene-c10': 1,
    });

    for (final illustration in course.illustrations) {
      for (final line in illustration.lines) {
        expect(
          File(line.imageAsset).existsSync(),
          isTrue,
          reason: '${illustration.id}/${line.id}: ${line.imageAsset}',
        );
      }
    }
  });

  test('schema 5 accepts and validates illustration lines', () {
    final course = _parse();
    final openingIllustration = course.illustrations.firstWhere(
      (illustration) => illustration.id == 'scene-c0',
    );

    expect(openingIllustration.lines.map((line) => line.id), [
      'line-f1',
      'line-f2',
    ]);
    expect(openingIllustration.lines.first.characterId, 'stella');
    expect(
      openingIllustration.imageAsset,
      openingIllustration.lines.first.imageAsset,
    );
    expect(
      openingIllustration.imageDescription,
      openingIllustration.lines.first.imageDescription,
    );
    final moduleCompletion = course.modules.single;
    final postScene = moduleCompletion.postScene!;
    expect(postScene.lines.map((line) => line.characterId), [
      'stella',
      'blib-blub',
      'zorp',
      'nebulon',
      'stella',
    ]);
    expect(
      postScene.lines.map(
        (line) => line.audioCues.map((cue) => cue.id).toList(),
      ),
      [
        ['sfx-decolagem', 'm1c9-stella-a'],
        ['alien-blib-blub'],
        ['alien-zorp'],
        ['alien-nebulon'],
        ['sfx-fanfarra', 'm1c9-stella-b'],
      ],
    );
    expect(postScene.lines.first.text, contains('protocolo aprovado'));
    expect(postScene.lines[1].hasSpeech, isFalse);
    expect(
      postScene.lines.last.text,
      contains('distintivo de Cadete de Bronze'),
    );

    final json = _document();
    final courseJson = _course(json);
    final illustration = (courseJson['illustrations']! as List)
        .cast<Map<String, Object?>>()
        .firstWhere((item) => item['id'] == 'scene-c0');
    final line = (illustration['lines']! as List).first as Map<String, Object?>;
    line['characterId'] = 'unknown';
    expect(() => _parse(json), throwsA(isA<CourseContentFormatException>()));
  });
  group('schema 5 do Módulo 1', () {
    test(
      'interpreta oito missões obrigatórias, bônus e cerimônia separada',
      () {
        final course = _parse();
        final module = course.modules.single;
        expect(course.isDemo, isFalse);
        expect(
          module.lessons.where((lesson) => !lesson.optional),
          hasLength(8),
        );
        expect(module.lessons.where((lesson) => lesson.optional), hasLength(1));
        expect(
          module.lessons.any((lesson) => lesson.id == 'm1-8-cerimonia'),
          isFalse,
        );
        expect(
          module.completionEvent!.prerequisiteLessonId,
          'm1-7-prova-cadete',
        );
        expect(module.postScene!.illustrationId, 'scene-c9-launch');
        expect(module.completionEvent!.rewardIds.toSet(), {
          'cadete-bronze',
          'blib-blub',
          'zorp',
          'nebulon',
        });
        expect(
          module.lessons.last.prerequisiteEventId,
          module.completionEvent!.id,
        );
        expect(module.lessons[7].legacyLessonIds, [
          'm1-7a-prova-codigo',
          'm1-7b-prova-mensagens',
        ]);
        expect(module.vocabulary.toSet(), {
          'a',
          'da',
          'as',
          'das',
          'ah',
          'sala',
          'fala',
          'asas',
          'gfg',
          'jkj',
          'lçl',
        });
        expect(module.allowedKeys.join(), 'asdfghjklç ');
      },
    );

    test('preserva entradas, repetições e critérios do storyboard', () {
      final lessons = _parse().modules.single.lessons;
      const entries = [
        ['fj', 'jf'],
        ['asdfg', 'gfdsa'],
        ['hjklç', 'çlkjh'],
        ['asdfg hjklç', 'gfdsa çlkjh', 'fgf jhj'],
        ['a as', 'da das'],
        ['ah', 'fala', 'sala', 'asas'],
        ['a sala', 'as asas', 'a fala', 'da sala', 'das asas'],
        ['asdfg çlkjh', 'a fala', 'as asas da sala'],
        ['a as da das ah fala sala asas', 'gfg jkj lçl'],
      ];
      const repetitions = [
        [10, 10],
        [12, 12],
        [12, 12],
        [8, 8, 6],
        [8, 8],
        [8, 8, 8, 8],
        [6, 6, 6, 6, 6],
        [5, 5, 5],
        [1, 1],
      ];
      const criteria = [70, 85, 85, 85, 90, 90, 90, 90, 85];
      const seconds = [15, 12, 12, 12, 10, 10, 10, 8, 5];
      for (var index = 0; index < lessons.length; index++) {
        expect(
          lessons[index].exercises.map((exercise) => exercise.expectedInput),
          entries[index],
        );
        expect(
          lessons[index].exercises.map(
            (exercise) => exercise.minimumRepetitions,
          ),
          repetitions[index],
        );
        expect(lessons[index].accuracy, criteria[index]);
        expect(lessons[index].secChar, seconds[index]);
      }
      expect(lessons[7].exercises.map((exercise) => exercise.spellOut), [
        true,
        false,
        false,
      ]);
    });

    test('distingue ilustrações de cenas e personagens que falam', () {
      final course = _parse();
      expect(course.characters.map((character) => character.id), [
        'stella',
        'zero1',
        'aurora',
        'blib-blub',
        'zorp',
        'nebulon',
      ]);
      expect(
        course.illustrations.map((illustration) => illustration.id),
        contains('scene-c1'),
      );
      expect(
        course.modules.single.lessons.first.leadingScene!.illustrationId,
        'scene-c1',
      );
      expect(
        course
            .modules
            .single
            .lessons
            .first
            .leadingScene!
            .lines
            .first
            .characterId,
        'stella',
      );
      expect(
        course.modules.single.lessons.first.postScene!.illustrationId,
        'post-scene-c1',
      );
      expect(
        course.modules.single.lessons.every(
          (lesson) => lesson.leadingScene != null,
        ),
        isTrue,
      );
      expect(course.modules.single.lessons.first.exercises.first.scene, isNull);
    });

    test('linhas de cena resolvem fala e áudio sem cópias independentes', () {
      final json = _document();
      final courseJson = _course(json);
      final resources = (courseJson['audioResources']! as List)
          .cast<Map<String, Object?>>();
      final firstSpeech = resources.firstWhere(
        (cue) => cue['id'] == 'm1c1-stella',
      );
      firstSpeech['text'] = 'Texto revisto da apresentação.';
      final scene = CourseCatalogDocument.fromJson(json)
          .courses
          .single
          .modules
          .single
          .lessons
          .first
          .leadingScene!;
      expect(scene.lines.first.text, 'Texto revisto da apresentação.');
      expect(scene.audioGuidance!.start.first.text, scene.lines.first.text);
      expect(scene.lines.last.characterId, 'zero1');
      expect(scene.text, contains('Indicador esquerdo... no F'));
    });

    test(
      'mídia pronta aponta para asset e as demais mantêm fallback explícito',
      () {
        final resources = _parse().audioResources.values;
        expect(resources, isNotEmpty);
        const readyAssets = {
          'm1c0-stella': 'assets/audio/demo/stella/m1c0-stella.wav',
          'm1c0-zero1': 'assets/audio/demo/zero1/m1c0-zero1.wav',
          'm1c1-stella': 'assets/audio/demo/stella/m1c1-stella.wav',
          'm1c1-zero1': 'assets/audio/demo/zero1/m1c1-zero1.wav',
          'sfx-sensor-on': 'assets/audio/demo/sfx/sfx-sensor-on.wav',
          'sfx-asa-esq-on': 'assets/audio/demo/sfx/sfx-asa-esq-on.wav',
          'sfx-asa-dir-on': 'assets/audio/demo/sfx/sfx-asa-dir-on.wav',
          'sfx-sincronia': 'assets/audio/demo/sfx/sfx-sincronia.wav',
          'sfx-banco-on': 'assets/audio/demo/sfx/sfx-banco-on.wav',
          'sfx-banco-completo': 'assets/audio/demo/sfx/sfx-banco-completo.wav',
          'sfx-transmissao': 'assets/audio/demo/sfx/sfx-transmissao.wav',
          'sfx-decolagem': 'assets/audio/demo/sfx/sfx-decolagem.wav',
          'alien-blib-blub': 'assets/audio/demo/aliens/alien-blib-blub.wav',
          'alien-zorp': 'assets/audio/demo/aliens/alien-zorp.wav',
          'alien-nebulon': 'assets/audio/demo/aliens/alien-nebulon.wav',
          'sfx-fanfarra': 'assets/audio/demo/sfx/sfx-fanfarra.wav',
          'stella-1estrela': 'assets/audio/demo/stella/stella-1estrela.wav',
          'zero1-ajuda-erros': 'assets/audio/demo/zero1/zero1-ajuda-erros.wav',
          'm1c10-stella': 'assets/audio/demo/stella/m1c10-stella.mp3',
          'm1c2-stella': 'assets/audio/demo/stella/m1c2-stella.mp3',
          'm1c2-zero1': 'assets/audio/demo/zero1/m1c2-zero1.mp3',
          'm1c3-stella': 'assets/audio/demo/stella/m1c3-stella.mp3',
          'm1c3-zero1': 'assets/audio/demo/zero1/m1c3-zero1.mp3',
          'm1c4-stella': 'assets/audio/demo/stella/m1c4-stella.mp3',
          'm1c4-zero1': 'assets/audio/demo/zero1/m1c4-zero1.mp3',
          'm1c5-stella': 'assets/audio/demo/stella/m1c5-stella.mp3',
          'm1c5-zero1': 'assets/audio/demo/zero1/m1c5-zero1.mp3',
          'm1c6-stella': 'assets/audio/demo/stella/m1c6-stella.mp3',
          'm1c6-zero1': 'assets/audio/demo/zero1/m1c6-zero1.mp3',
          'm1c7-stella': 'assets/audio/demo/stella/m1c7-stella.mp3',
          'm1c7-zero1': 'assets/audio/demo/zero1/m1c7-zero1.mp3',
          'm1c8-stella': 'assets/audio/demo/stella/m1c8-stella.mp3',
          'm1c8-zero1': 'assets/audio/demo/zero1/m1c8-zero1.mp3',
          'm1c9-stella-a': 'assets/audio/demo/stella/m1c9-stella-a.mp3',
          'm1c9-stella-b': 'assets/audio/demo/stella/m1c9-stella-b.mp3',
          'stella-2estrela': 'assets/audio/demo/stella/stella-2estrela.mp3',
          'stella-3estrela': 'assets/audio/demo/stella/stella-3estrela.mp3',
          'zero1-diario-intro':
              'assets/audio/demo/zero1/zero1-diario-intro.mp3',
          'sfx-tecla-incorreta':
              'assets/audio/demo/sfx/sfx-tecla-incorreta.wav',
          'musica-tema': 'assets/audio/demo/musicas/tema_A1_calma.mp3',
          'musica-corrida': 'assets/audio/demo/musicas/corrida_A1_calma.mp3',
        };
        const readyFallbacks = {
          'm1c0-stella': ContentAudioFallback.text,
          'm1c0-zero1': ContentAudioFallback.text,
          'm1c1-stella': ContentAudioFallback.text,
          'm1c1-zero1': ContentAudioFallback.text,
          'sfx-sensor-on': ContentAudioFallback.silent,
          'sfx-asa-esq-on': ContentAudioFallback.silent,
          'sfx-asa-dir-on': ContentAudioFallback.silent,
          'sfx-sincronia': ContentAudioFallback.silent,
          'sfx-banco-on': ContentAudioFallback.silent,
          'sfx-banco-completo': ContentAudioFallback.silent,
          'sfx-transmissao': ContentAudioFallback.silent,
          'sfx-decolagem': ContentAudioFallback.silent,
          'alien-blib-blub': ContentAudioFallback.silent,
          'alien-zorp': ContentAudioFallback.silent,
          'alien-nebulon': ContentAudioFallback.silent,
          'sfx-fanfarra': ContentAudioFallback.silent,
          'stella-1estrela': ContentAudioFallback.text,
          'zero1-ajuda-erros': ContentAudioFallback.text,
          'm1c10-stella': ContentAudioFallback.text,
          'm1c2-stella': ContentAudioFallback.text,
          'm1c2-zero1': ContentAudioFallback.text,
          'm1c3-stella': ContentAudioFallback.text,
          'm1c3-zero1': ContentAudioFallback.text,
          'm1c4-stella': ContentAudioFallback.text,
          'm1c4-zero1': ContentAudioFallback.text,
          'm1c5-stella': ContentAudioFallback.text,
          'm1c5-zero1': ContentAudioFallback.text,
          'm1c6-stella': ContentAudioFallback.text,
          'm1c6-zero1': ContentAudioFallback.text,
          'm1c7-stella': ContentAudioFallback.text,
          'm1c7-zero1': ContentAudioFallback.text,
          'm1c8-stella': ContentAudioFallback.text,
          'm1c8-zero1': ContentAudioFallback.text,
          'm1c9-stella-a': ContentAudioFallback.text,
          'm1c9-stella-b': ContentAudioFallback.text,
          'stella-2estrela': ContentAudioFallback.text,
          'stella-3estrela': ContentAudioFallback.text,
          'zero1-diario-intro': ContentAudioFallback.text,
          'sfx-tecla-incorreta': ContentAudioFallback.silent,
          'musica-tema': ContentAudioFallback.silent,
          'musica-corrida': ContentAudioFallback.silent,
        };
        final readyCues = resources.where(
          (cue) => !cue.pending && cue.type != ContentAudioCueType.a11y,
        );
        final accessibilityCues = resources.where(
          (cue) => cue.type == ContentAudioCueType.a11y,
        );
        expect({for (final cue in readyCues) cue.id: cue.asset}, readyAssets);
        for (final cue in readyCues) {
          expect(cue.fallback, readyFallbacks[cue.id]);
          if (cue.type == ContentAudioCueType.speech) {
            expect(cue.text, isNotEmpty);
          }
          expect(File(cue.asset!).existsSync(), isTrue);
        }

        expect(accessibilityCues, isNotEmpty);
        for (final cue in accessibilityCues) {
          expect(cue.text, isNotEmpty);
          expect(cue.speaker, 'zero1');
          expect(cue.asset, startsWith('assets/audio/a11y/'));
          expect(File(cue.asset!).existsSync(), isTrue);
          expect(cue.fallback, ContentAudioFallback.text);
        }

        for (final cue in resources.where((cue) => cue.pending)) {
          expect(cue.pending, isTrue);
          expect(cue.asset, isNull);
          expect(
            cue.fallback,
            cue.type == ContentAudioCueType.speech ||
                    cue.type == ContentAudioCueType.a11y
                ? ContentAudioFallback.text
                : cue.id == 'sfx-tecla-incorreta'
                ? ContentAudioFallback.systemClick
                : ContentAudioFallback.silent,
          );
          if (cue.type == ContentAudioCueType.speech) {
            expect(cue.text, isNotEmpty);
          }
        }
        expect(
          resources.where((cue) => cue.id.startsWith('alien-')),
          hasLength(3),
        );
      },
    );

    test('configura atalhos aprovados, convite após três erros e dedos', () {
      final practice = _parse().practice;
      expect(practice.excessiveErrorsThreshold, 3);
      expect(practice.caseSensitive, isFalse);
      expect(practice.shortcuts, {
        'F1': 'help',
        'F2': 'nextKey',
        'F3': 'spellRemaining',
        'F4': 'remaining',
        'F5': 'lessonPresentation',
        'F6': 'repeatExercise',
        'F7': 'currentTime',
        'F8': 'statistics',
      });
      expect(practice.shortcuts['F2'], 'nextKey');
      expect(practice.keyFingers['ç'], 'dedo mínimo direito');
      expect(practice.excessiveErrorsCues.single.text, contains('F1'));
      expect(practice.helpCues.single.text, contains('F6 repete o exercício'));
    });

    test(
      'aprova exatamente a média e concede duas estrelas exatamente em 95',
      () {
        final rewards = _parse().rewards;
        for (final minimum in [70, 85, 90]) {
          expect(rewards.starsForAccuracy(minimum - 0.01, minimum), 0);
          expect(rewards.starsForAccuracy(minimum.toDouble(), minimum), 1);
        }
        expect(rewards.starsForAccuracy(94.99, 90), 1);
        expect(rewards.starsForAccuracy(95, 90), 2);
        expect(rewards.starsForAccuracy(99.99, 90), 2);
        expect(rewards.starsForAccuracy(100, 90), 3);
        expect(rewards.starsForAccuracy(double.nan, 90), 0);
        expect(
          rewards.announcementCues[2]!.single.text,
          contains('Duas estrelas'),
        );
        expect(
          rewards.diaryCues.single.text,
          'Bip-bop! Relatório de voo do Zero Um... calculando... calculando... pronto!',
        );
      },
    );

    test('aplica separadores explícitos e fórmula de tempo do storyboard', () {
      final lessons = _parse().modules.single.lessons;
      final first = lessons.first.exercises.first;
      expect(first.completeExpectedInput, List.filled(10, 'fj').join());
      expect(
        first.effectiveTimeLimitSeconds(defaultSecondsPerCharacter: 15),
        449,
      );
      final code = lessons[1].exercises.first;
      expect(code.inputForRepetition(1), 'asdfg ');
      expect(code.inputForRepetition(12), 'asdfg ');
      expect(code.completeExpectedInput, List.filled(12, 'asdfg ').join());
      expect(
        code.effectiveTimeLimitSeconds(defaultSecondsPerCharacter: 12),
        863,
      );
      expect(() => code.inputForRepetition(13), throwsRangeError);
      for (final optional in lessons.last.exercises) {
        expect(optional.inputForRepetition(1).endsWith(' '), isFalse);
        expect(
          optional.effectiveTimeLimitSeconds(defaultSecondsPerCharacter: 5),
          5 * (optional.expectedInput!.runes.length + 1) - 1,
        );
      }
    });

    test('tempo explícito e tempo por caractere substituem defaults', () {
      final json = _document();
      _exercise(json)['timePerCharacterSeconds'] = 2;
      final exercise = _parse(json)
          .modules
          .single
          .lessons
          .first
          .exercises
          .first;
      expect(
        exercise.effectiveTimeLimitSeconds(defaultSecondsPerCharacter: 15),
        59,
      );
      _exercise(json)['timeLimitSeconds'] = 30;
      expect(
        _parse(json).modules.single.lessons.first.exercises.first
            .effectiveTimeLimitSeconds(defaultSecondsPerCharacter: 15),
        30,
      );
    });

    test('filho substitui apenas eventos declarados do áudio herdado', () {
      const parent = CourseAudioConfiguration(
        correctInput: [
          ContentAudioCue(
            id: 'correct',
            type: ContentAudioCueType.speech,
            text: 'Certo.',
          ),
        ],
        incorrectInput: [
          ContentAudioCue(
            id: 'wrong',
            type: ContentAudioCueType.speech,
            text: 'Continue.',
          ),
        ],
      );
      const child = CourseAudioConfiguration(
        start: [
          ContentAudioCue(
            id: 'intro',
            type: ContentAudioCueType.speech,
            text: 'Vamos.',
          ),
        ],
      );
      final resolved = child.inheritFrom(parent);
      expect(resolved.start.single.id, 'intro');
      expect(resolved.correctInput.single.id, 'correct');
      expect(resolved.incorrectInput.single.id, 'wrong');
    });

    final invalidCases = <String, void Function(Map<String, Object?>)>{
      'campo de curso desconhecido': (json) =>
          _course(json)['script'] = 'executar código',
      'campo de prática desconhecido': (json) =>
          (_course(json)['practice']! as Map)['unknown'] = true,
      'campo de cena desconhecido': (json) =>
          (_lesson(json)['leadingScene']! as Map)['text'] =
              'cópia desatualizada',
      'ilustração pós-missão desconhecida': (json) =>
          (_lesson(json)['postScene']! as Map)['illustrationId'] = 'missing',
      'campo de exercício desconhecido': (json) =>
          _exercise(json)['soletraexer'] = true,
      'recurso de áudio desconhecido': (json) =>
          (((_lesson(json)['leadingScene']! as Map)['lines']! as List).first
              as Map<String, Object?>)['audioCueIds'] = [
            'missing',
          ],
      'speaker incompatível com personagem da linha': (json) =>
          (((_lesson(json)['leadingScene']! as Map)['lines']! as List).first
                  as Map<String, Object?>)['characterId'] =
              'zero1',
      'linha sem referências de áudio': (json) =>
          (((_lesson(json)['leadingScene']! as Map)['lines']! as List).first
                  as Map<String, Object?>)['audioCueIds'] =
              <String>[],
      'voz desconhecida': (json) =>
          (_course(json)['audioResources']! as List).first['speaker'] =
              'missing',
      'ilustração desconhecida': (json) =>
          (_lesson(json)['leadingScene']! as Map)['illustrationId'] = 'missing',
      'recompensa desconhecida': (json) =>
          (_module(json)['completionEvent']! as Map)['rewardIds'] = ['missing'],
      'pós-cena de conclusão desconhecida': (json) =>
          (_module(json)['postScene']! as Map)['illustrationId'] = 'missing',
      'cue de linha de pós-cena desconhecido': (json) =>
          (((_module(json)['postScene']! as Map)['lines']! as List).first
              as Map<String, Object?>)['audioCueIds'] = [
            'missing',
          ],
      'pré-requisito desconhecido': (json) =>
          _lesson(json)['prerequisiteLessonIds'] = ['missing'],
      'evento desconhecido': (json) =>
          _lesson(json)['prerequisiteEventId'] = 'missing',
      'alias colide com lição ativa': (json) =>
          _lesson(json)['legacyLessonIds'] = ['m1-7-prova-cadete'],
      'ciclo entre lição e cerimônia': (json) =>
          _lesson(json)['prerequisiteEventId'] = 'm1-decolagem',
      'obrigatório depende de bônus': (json) =>
          _lesson(json)['prerequisiteLessonIds'] = ['m1-9-corrida'],
      'capacidade não executável': (json) => _exercise(json)['type'] = 'timed',
      'tecla fora da linha base': (json) =>
          _exercise(json)['expectedInput'] = 'fe',
      'palavra fora do corpus': (json) =>
          ((_module(json)['lessons']! as List)[4]['exercises'] as List)
                  .first['expectedInput'] =
              'gala',
      'repetições nulas': (json) =>
          _exercise(json)['minimumRepetitions'] = null,
      'tempo explícito nulo': (json) =>
          _exercise(json)['timeLimitSeconds'] = null,
      'tempo por caractere zero': (json) =>
          _exercise(json)['timePerCharacterSeconds'] = 0,
      'soletração não booleana': (json) => _exercise(json)['spellOut'] = 'sim',
      'separador não suportado': (json) =>
          _exercise(json)['repetitionSeparator'] = '\n',
      'faixas de estrelas invertidas': (json) =>
          (_course(json)['rewards']! as Map)['twoStarAccuracy'] = 100,
      'atalho não suportado': (json) =>
          ((_course(json)['practice']! as Map)['shortcuts'] as Map)['F10'] =
              'help',
      'tecla F9 removida': (json) =>
          ((_course(json)['practice']! as Map)['shortcuts'] as Map)['F9'] =
              'statistics',
      'instrução removida dos atalhos': (json) =>
          ((_course(json)['practice']! as Map)['shortcuts'] as Map)['F6'] =
              'lessonInstruction',
      'comando não suportado': (json) =>
          ((_course(json)['practice']! as Map)['shortcuts'] as Map)['F1'] =
              'runCode',
      'recurso pendente com asset pronto': (json) {
        final resources = (_course(json)['audioResources']! as List)
            .cast<Map<String, Object?>>();
        resources.firstWhere(
          (cue) => cue['id'] == 'module1-overview',
        )['asset'] = 'assets/audio/not-produced.wav';
      },
      'systemClick usado como voz': (json) =>
          (_course(json)['audioResources']! as List).first['fallback'] =
              'systemClick',
    };
    for (final invalid in invalidCases.entries) {
      test('rejeita ${invalid.key} antes de expor conteúdo à UI', () {
        final json = _document();
        invalid.value(json);
        expect(
          () => _parse(json),
          throwsA(isA<CourseContentFormatException>()),
        );
      });
    }

    test('rejeita IDs de lição repetidos em módulos diferentes', () {
      final json = _document();
      final duplicate =
          jsonDecode(jsonEncode(_module(json))) as Map<String, Object?>;
      duplicate['id'] = 'another-module';
      (_course(json)['modules']! as List).add(duplicate);
      expect(() => _parse(json), throwsA(isA<CourseContentFormatException>()));
    });
  });
}

Map<String, Object?> _document() => jsonDecode(
  File('assets/content/exploradores_espaciais.json').readAsStringSync(),
) as Map<String, Object?>;
Map<String, Object?> _course(Map<String, Object?> json) =>
    (json['courses']! as List).single as Map<String, Object?>;
Map<String, Object?> _module(Map<String, Object?> json) =>
    (_course(json)['modules']! as List).single as Map<String, Object?>;
Map<String, Object?> _lesson(Map<String, Object?> json) =>
    (_module(json)['lessons']! as List).first as Map<String, Object?>;
Map<String, Object?> _exercise(Map<String, Object?> json) =>
    (_lesson(json)['exercises']! as List).first as Map<String, Object?>;
Course _parse([Map<String, Object?>? json]) =>
    CourseCatalogDocument.fromJson(json ?? _document()).courses.single;
