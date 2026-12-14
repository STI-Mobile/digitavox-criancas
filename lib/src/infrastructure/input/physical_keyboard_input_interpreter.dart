import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final class PhysicalKeyboardInputInterpreter {
  const PhysicalKeyboardInputInterpreter();

  String? interpret(KeyEvent event, {String? expectedCharacter}) {
    if (event is! KeyDownEvent) {
      return null;
    }

    final character = event.character;
    if (character == 'c\u0327') return 'ç';
    if (character == 'C\u0327') return 'Ç';
    // iOS can report the ABNT2 cedilla position (USB HID 0x33) as US punctuation.
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        expectedCharacter?.toLowerCase() == 'ç' &&
        event.physicalKey == PhysicalKeyboardKey.semicolon &&
        (character == null ||
            character.isEmpty ||
            character == ';' ||
            character == ':')) {
      return character == ':' || HardwareKeyboard.instance.isShiftPressed
          ? 'Ç'
          : 'ç';
    }
    if (character == null || !_isSinglePrintableCharacter(character)) {
      return null;
    }
    return character;
  }
}

bool _isSinglePrintableCharacter(String value) {
  if (value.runes.length != 1) {
    return false;
  }
  final codePoint = value.runes.single;
  return codePoint >= 0x20 && codePoint != 0x7f;
}
