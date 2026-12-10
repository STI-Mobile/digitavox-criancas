import 'dart:convert';
import 'dart:io';

import 'package:digitavox_criancas/src/domain/content/course_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CourseCatalogDocument', () {
    test('published audio schema accepts a11y with recorded fallback', () {
      final schema = jsonDecode(
        File('docs/course.schema.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final definitions = schema[r'$defs'] as Map<String, Object?>;
      final audioResource =
          definitions['audioResource4'] as Map<String, Object?>;
      final properties = audioResource['properties'] as Map<String, Object?>;
      final types =
          (properties['type'] as Map<String, Object?>)['enum'] as List;
      final a11yRule = (audioResource['allOf']! as List)
          .cast<Map<String, Object?>>()
          .firstWhere((rule) {
            final condition = rule['if'] as Map<String, Object?>?;
            final properties =
                condition?['properties'] as Map<String, Object?>?;
            final type = properties?['type'] as Map<String, Object?>?;
            return type?['const'] == 'a11y';
          });
      final a11yRequirements =
          (a11yRule['then']! as Map<String, Object?>)['required'] as List;

      expect(types, contains('a11y'));
      expect(a11yRequirements, containsAll(['text', 'speaker', 'fallback']));
    });

    test('parses a valid data-driven course hierarchy', () {
      final document = CourseCatalogDocument.fromJson(_validCatalog());

      expect(document.schemaVersion, 2);
      expect(document.courses.single.id, 'course-1');
      expect(document.courses.single.themeId, 'space');
      expect(
        document
            .courses
            .single
            .modules
            .single
            .lessons
            .single
            .exercises
            .single
            .type,
        ExerciseType.key,
      );
      expect(
        document
            .courses
            .single
            .modules
            .single
            .lessons
            .single
            .exercises
            .single
            .expectedInput,
        'a',
      );
      expect(
        document
            .courses
            .single
            .modules
            .single
            .lessons
            .single
            .exercises
            .single
            .audioGuidance
            ?.start
            .single
            .asset,
        'assets/audio/demo/instruction_a_demo.wav',
      );
    });

    test('parses an accessibility audio resource with text fallback', () {
      final catalog = _validCatalog();
      final course = (catalog['courses']! as List).single as Map;
      course['audioResources'] = [
        <String, Object?>{
          'id': 'btn-ouvir-apresentacao',
          'type': 'a11y',
          'text': 'Ouvir apresentação',
          'speaker': 'zero1',
          'asset': 'assets/audio/a11y/botoes/btn-ouvir-apresentacao.wav',
          'fallback': 'text',
        },
      ];

      final cue = CourseCatalogDocument.fromJson(catalog)
          .courses
          .single
          .audioResources['btn-ouvir-apresentacao']!;

      expect(cue.type, ContentAudioCueType.a11y);
      expect(cue.text, 'Ouvir apresentação');
      expect(cue.speaker, 'zero1');
      expect(cue.fallback, ContentAudioFallback.text);
    });

    test('parses lesson accuracy and speed criteria from schema 3', () {
      final catalog = _validCatalog()..['schemaVersion'] = 3;
      final lesson =
          (((catalog['courses']! as List).single
                          as Map<String, Object?>)['modules']!
                      as List)
                  .single
              as Map<String, Object?>;
      final lessonJson =
          ((lesson['lessons']! as List).single as Map<String, Object?>)
            ..['accuracy'] = 70
            ..['secChar'] = 15;

      final parsed = CourseCatalogDocument.fromJson(catalog)
          .courses
          .single
          .modules
          .single
          .lessons
          .single;

      expect(parsed.accuracy, 70);
      expect(parsed.secChar, 15);
      expect(lessonJson['accuracy'], 70);
    });

    test('rejects duplicate exercise ids', () {
      final catalog = _validCatalog();
      final courses = catalog['courses']! as List<Object?>;
      final course = courses.single! as Map<String, Object?>;
      final modules = course['modules']! as List<Object?>;
      final module = modules.single! as Map<String, Object?>;
      final lessons = module['lessons']! as List<Object?>;
      final lesson = lessons.single! as Map<String, Object?>;
      final exercises = lesson['exercises']! as List<Object?>;
      exercises.add(
        Map<String, Object?>.from(exercises.single! as Map<String, Object?>),
      );

      expect(
        () => CourseCatalogDocument.fromJson(catalog),
        throwsA(isA<CourseContentFormatException>()),
      );
    });

    test('rejects unknown exercise types', () {
      final catalog = _validCatalog();
      final courses = catalog['courses']! as List<Object?>;
      final course = courses.single! as Map<String, Object?>;
      final modules = course['modules']! as List<Object?>;
      final module = modules.single! as Map<String, Object?>;
      final lessons = module['lessons']! as List<Object?>;
      final lesson = lessons.single! as Map<String, Object?>;
      final exercises = lesson['exercises']! as List<Object?>;
      final exercise = exercises.single! as Map<String, Object?>;
      exercise['type'] = 'telepathy';

      expect(
        () => CourseCatalogDocument.fromJson(catalog),
        throwsA(isA<CourseContentFormatException>()),
      );
    });

    test('rejects a key exercise without expected input', () {
      final catalog = _validCatalog();
      final courses = catalog['courses']! as List<Object?>;
      final course = courses.single! as Map<String, Object?>;
      final modules = course['modules']! as List<Object?>;
      final module = modules.single! as Map<String, Object?>;
      final lessons = module['lessons']! as List<Object?>;
      final lesson = lessons.single! as Map<String, Object?>;
      final exercises = lesson['exercises']! as List<Object?>;
      final exercise = exercises.single! as Map<String, Object?>;
      exercise.remove('expectedInput');

      expect(
        () => CourseCatalogDocument.fromJson(catalog),
        throwsA(isA<CourseContentFormatException>()),
      );
    });

    test('rejects a key exercise with multiple expected characters', () {
      final catalog = _validCatalog();
      final exercise = _firstExercise(catalog);
      exercise['expectedInput'] = 'asdf';

      expect(
        () => CourseCatalogDocument.fromJson(catalog),
        throwsA(isA<CourseContentFormatException>()),
      );
    });

    test('accepts multiple expected characters for sequence and word', () {
      for (final (type, expectedInput) in <(String, String)>[
        ('keySequence', 'asdfg'),
        ('word', 'fala'),
      ]) {
        final catalog = _validCatalog();
        _firstExercise(catalog)
          ..['type'] = type
          ..['expectedInput'] = expectedInput;

        final parsedExercise = CourseCatalogDocument.fromJson(catalog)
            .courses
            .single
            .modules
            .single
            .lessons
            .single
            .exercises
            .single;

        expect(parsedExercise.type.name, type);
        expect(parsedExercise.expectedInput, expectedInput);
      }
    });

    test('rejects a cue asset outside the audio asset directory', () {
      final catalog = _validCatalog();
      final exercise = _firstExercise(catalog);
      exercise['audioGuidance'] = <String, Object?>{
        'start': <Object?>[
          <String, Object?>{
            'id': 'unsafe-speech',
            'type': 'speech',
            'asset': '../private/instruction.wav',
          },
        ],
      };

      expect(
        () => CourseCatalogDocument.fromJson(catalog),
        throwsA(isA<CourseContentFormatException>()),
      );
    });

    test('rejects a speech cue without text or asset', () {
      final catalog = _validCatalog();
      final exercise = _firstExercise(catalog);
      exercise['audioGuidance'] = <String, Object?>{
        'start': <Object?>[
          <String, Object?>{'id': 'empty-speech', 'type': 'speech'},
        ],
      };

      expect(
        () => CourseCatalogDocument.fromJson(catalog),
        throwsA(isA<CourseContentFormatException>()),
      );
    });
  });
}

Map<String, Object?> _validCatalog() {
  return <String, Object?>{
    'schemaVersion': 2,
    'courses': <Object?>[
      <String, Object?>{
        'id': 'course-1',
        'title': 'Curso demo',
        'version': '0.1.0',
        'isDemo': true,
        'theme': 'space',
        'modules': <Object?>[
          <String, Object?>{
            'id': 'module-1',
            'title': 'Módulo demo',
            'lessons': <Object?>[
              <String, Object?>{
                'id': 'lesson-1',
                'title': 'Lição demo',
                'exercises': <Object?>[
                  <String, Object?>{
                    'id': 'exercise-1',
                    'title': 'Tecla F',
                    'type': 'key',
                    'prompt': 'Encontre a tecla F.',
                    'expectedInput': 'a',
                    'audioGuidance': <String, Object?>{
                      'start': <Object?>[
                        <String, Object?>{
                          'id': 'exercise-start',
                          'type': 'speech',
                          'asset': 'assets/audio/demo/instruction_a_demo.wav',
                        },
                      ],
                    },
                  },
                ],
              },
            ],
          },
        ],
      },
    ],
  };
}

Map<String, Object?> _firstExercise(Map<String, Object?> catalog) {
  final courses = catalog['courses']! as List<Object?>;
  final course = courses.single! as Map<String, Object?>;
  final modules = course['modules']! as List<Object?>;
  final module = modules.single! as Map<String, Object?>;
  final lessons = module['lessons']! as List<Object?>;
  final lesson = lessons.single! as Map<String, Object?>;
  final exercises = lesson['exercises']! as List<Object?>;
  return exercises.single! as Map<String, Object?>;
}
