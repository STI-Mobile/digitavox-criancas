import 'dart:async';

import 'package:digitavox_criancas/src/presentation/design_system/app_theme/dvx_app_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../application/course_audio_orchestrator.dart';
import '../application/course_catalog_view_model.dart';
import '../application/course_journey_engine.dart';
import '../domain/content/course_catalog.dart';
import '../domain/progress/progress_repository.dart';
import '../domain/progress/student_progress.dart';
import 'course_journey_screen.dart';

final class CourseHomeScreen extends StatefulWidget {
  const CourseHomeScreen({
    required this.courseCatalog,
    required this.progressRepository,
    required this.courseAudio,
    this.profileName = '',
    required this.onThemePreferenceChanged,
    super.key,
  });

  final CourseCatalog courseCatalog;
  final ProgressRepository progressRepository;
  final CourseAudioOrchestrator courseAudio;
  final String profileName;
  final ValueChanged<AppThemePreference> onThemePreferenceChanged;

  @override
  State<CourseHomeScreen> createState() => _CourseHomeScreenState();
}

final class _CourseHomeScreenState extends State<CourseHomeScreen>
    with WidgetsBindingObserver {
  late final CourseCatalogViewModel _catalog;
  CourseJourneyEngine? _engine;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _catalog = CourseCatalogViewModel(
      courseCatalog: widget.courseCatalog,
      progressRepository: widget.progressRepository,
    );
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    await _catalog.initialize();
    if (!mounted || _catalog.status != CourseCatalogStatus.ready) return;
    if (_catalog.courses.isEmpty) return;
    if (_catalog.courses.length == 1) {
      _openCourse(_catalog.courses.single);
    }
  }

  void _openCourse(Course course) {
    widget.onThemePreferenceChanged(_catalog.progress.settings.themePreference);
    setState(() {
      _engine = CourseJourneyEngine(
        course: course,
        catalog: _catalog,
        courseAudio: widget.courseAudio,
      );
    });
    if (!_engine!.hasCharacterIntroduction) {
      unawaited(_engine!.start());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _engine?.pausePractice();
      unawaited(_engine?.stopNarration());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _engine?.dispose();
    _catalog.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    if (engine != null) {
      return CourseJourneyScreen(
        engine: engine,
        profileName: widget.profileName,
        onThemePreferenceChanged: widget.onThemePreferenceChanged,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Digitavox')),
      body: SafeArea(
        child: Center(
          child: AnimatedBuilder(
            animation: _catalog,
            builder: (context, _) {
              if (_catalog.status == CourseCatalogStatus.failure) {
                return Padding(
                  padding: EdgeInsets.all(context.appSpacing.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(_catalog.errorMessage!),
                      ),
                      SizedBox(height: context.appSpacing.md),
                      ElevatedButton(
                        onPressed: _initialize,
                        child: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                );
              }
              if (_catalog.status == CourseCatalogStatus.ready &&
                  _catalog.courses.isEmpty) {
                return const Text('Nenhum curso disponível.');
              }
              if (_catalog.status == CourseCatalogStatus.ready &&
                  _catalog.courses.length > 1) {
                return _courseSelection();
              }
              return Semantics(
                label: 'Carregando conteúdo de demonstração',
                liveRegion: true,
                child: const CircularProgressIndicator(),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _courseSelection() => SingleChildScrollView(
    padding: EdgeInsets.all(context.appSpacing.lg),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Escolha um curso',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            SizedBox(height: context.appSpacing.md),
            for (final course in _catalog.courses) ...[
              ElevatedButton(
                onPressed: () => _openCourse(course),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: context.appSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(course.title),
                      SizedBox(height: context.appSpacing.sm),
                      Text(
                        '${course.modules.length} '
                        '${course.modules.length == 1 ? 'módulo' : 'módulos'}',
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: context.appSpacing.sm),
            ],
          ],
        ),
      ),
    ),
  );
}
