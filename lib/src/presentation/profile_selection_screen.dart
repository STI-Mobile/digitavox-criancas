import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/progress/profile_repository.dart';
import 'keyboard_navigation.dart';

final class ProfileSelectionScreen extends StatefulWidget {
  const ProfileSelectionScreen({
    required this.profileRepository,
    required this.onProfileSelected,
    this.onAnnounce,
    super.key,
  });

  final ProfileRepository profileRepository;
  final ValueChanged<StudentProfile> onProfileSelected;
  final Future<void> Function(String)? onAnnounce;

  @override
  State<ProfileSelectionScreen> createState() => _ProfileSelectionScreenState();
}

final class _ProfileSelectionScreenState extends State<ProfileSelectionScreen> {
  final controller = TextEditingController();

  final _profileFocus = <String, FocusNode>{};
  final _createFocus = FocusNode();

  KeyEventResult _navigateProfiles(FocusNode scope, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final index = _profiles.indexWhere((p) => _profileFocus[p.id]!.hasFocus);
    if (index < 0 && !_createFocus.hasFocus) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (index >= 0) {
      final row = _profileFocus[_profiles[index].id]!;
      if (key == LogicalKeyboardKey.arrowRight && row.hasPrimaryFocus) {
        row.nextFocus();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft && !row.hasPrimaryFocus) {
        FocusManager.instance.primaryFocus?.previousFocus();
        return KeyEventResult.handled;
      }
    }
    final delta = key == LogicalKeyboardKey.arrowDown
        ? 1
        : key == LogicalKeyboardKey.arrowUp
        ? -1
        : 0;
    if (delta == 0) return KeyEventResult.ignored;
    final next = (index + delta) % (_profiles.length + 1);
    final profile = next == _profiles.length ? null : _profiles[next];
    final target = profile == null ? _createFocus : _profileFocus[profile.id]!;
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(target);
    unawaited(
      widget.onAnnounce?.call(
        profile == null ? 'Criar novo perfil' : 'Aprender com ${profile.name}',
      ),
    );
    return KeyEventResult.handled;
  }

  List<StudentProfile> _profiles = const [];
  bool _loading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadProfiles();
  }

  Future<void> _loadProfiles() async {
    try {
      final profiles = await widget.profileRepository.loadProfiles();

      if (!mounted) return;
      setState(() {
        _profiles = profiles;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = 'Não foi possível carregar os perfis.';
      });
    }
  }

  Future<void> _createProfile() async {
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Criar perfil'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nome',
            hintText: 'Digite seu nome',
          ),
          onSubmitted: (value) {
            Navigator.of(dialogContext).pop(value);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(controller.text);
            },
            child: const Text('Criar'),
          ),
        ],
      ),
    );
    if (!mounted || name == null || name.trim().isEmpty) return;

    try {
      final profile = await widget.profileRepository.createProfile(name);

      if (!mounted) return;

      setState(() {
        _profiles = [..._profiles, profile];
      });
    } on ArgumentError catch (error) {
      if (!mounted) return;

      setState(() {
        _errorMessage = error.message.toString();
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Não foi possível criar o perfil: $error';
      });
    }
  }

  Future<void> _confirmDelete(StudentProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir perfil?'),
        content: Text(
          'O perfil de ${profile.name} e seu progresso serão excluídos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    try {
      await widget.profileRepository.deleteProfile(profile.id);

      if (!mounted) return;

      setState(() {
        _profileFocus.remove(profile.id)?.dispose();
        _profiles = _profiles
            .where((item) => item.id != profile.id)
            .toList(growable: false);
      });
    } on Object {
      if (!mounted) return;

      setState(() {
        _errorMessage = 'Não foi possível excluir o perfil.';
      });
    }
  }

  @override
  void dispose() {
    _createFocus.dispose();
    for (final node in _profileFocus.values) {
      node.dispose();
    }
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardNavigation(
      onAnnounce: widget.onAnnounce,
      child: Scaffold(
        appBar: AppBar(title: const Text('Quem vai aprender?')),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Focus(
                    canRequestFocus: false,
                    onKeyEvent: _navigateProfiles,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Escolha um perfil',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_errorMessage != null)
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        for (final (index, profile) in _profiles.indexed)
                          Card(
                            child: KeyboardNavigationLabel(
                              label: 'Aprender com ${profile.name}',
                              child: Semantics(
                                container: true,
                                button: true,
                                child: ListTile(
                                  focusNode: _profileFocus.putIfAbsent(
                                    profile.id,
                                    FocusNode.new,
                                  ),
                                  autofocus: index == 0,
                                  title: Text(profile.name),
                                  onTap: () =>
                                      widget.onProfileSelected(profile),
                                  trailing: KeyboardNavigationLabel(
                                    label: 'Excluir perfil de ${profile.name}',
                                    child: IconButton(
                                      icon: Icon(
                                        Icons.delete_outline,
                                        semanticLabel:
                                            'Excluir perfil de ${profile.name}',
                                      ),
                                      tooltip:
                                          'Excluir perfil de ${profile.name}',
                                      onPressed: () => _confirmDelete(profile),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 16),
                        KeyboardNavigationLabel(
                          label: 'Criar novo perfil',
                          child: FilledButton.icon(
                            focusNode: _createFocus,
                            autofocus: _profiles.isEmpty,
                            onPressed: _createProfile,
                            icon: const Icon(Icons.person_add),
                            label: const Text('Criar novo perfil'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
