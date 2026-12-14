import 'package:digitavox_criancas/src/infrastructure/input/physical_keyboard_input_interpreter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const interpreter = PhysicalKeyboardInputInterpreter();

  test('returns the character from a key-down event', () {
    const event = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyA,
      logicalKey: LogicalKeyboardKey.keyA,
      character: 'a',
      timeStamp: Duration.zero,
    );

    expect(interpreter.interpret(event), 'a');
  });

  test(
    'recognizes the iOS ABNT2 cedilla position only for cedilla exercises',
    () {
      TestWidgetsFlutterBinding.ensureInitialized();
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      KeyDownEvent key(String? value) => KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.semicolon,
        logicalKey: LogicalKeyboardKey.semicolon,
        character: value,
        timeStamp: Duration.zero,
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      for (final value in [null, '', ';', 'ç', 'c\u0327']) {
        expect(interpreter.interpret(key(value), expectedCharacter: 'ç'), 'ç');
      }
      for (final value in [':', 'Ç', 'C\u0327']) {
        expect(interpreter.interpret(key(value), expectedCharacter: 'Ç'), 'Ç');
      }
      expect(interpreter.interpret(key(';'), expectedCharacter: ';'), ';');
      expect(interpreter.interpret(key('ñ'), expectedCharacter: 'ç'), 'ñ');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(interpreter.interpret(key(';'), expectedCharacter: 'ç'), ';');
    },
  );

  test('ignores key-up and repeated events', () {
    const keyUp = KeyUpEvent(
      physicalKey: PhysicalKeyboardKey.keyA,
      logicalKey: LogicalKeyboardKey.keyA,
      timeStamp: Duration.zero,
    );
    const keyRepeat = KeyRepeatEvent(
      physicalKey: PhysicalKeyboardKey.keyA,
      logicalKey: LogicalKeyboardKey.keyA,
      character: 'a',
      timeStamp: Duration.zero,
    );

    expect(interpreter.interpret(keyUp), isNull);
    expect(interpreter.interpret(keyRepeat), isNull);
  });

  test('ignores a key without a printable character', () {
    const event = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.arrowLeft,
      logicalKey: LogicalKeyboardKey.arrowLeft,
      timeStamp: Duration.zero,
    );

    expect(interpreter.interpret(event), isNull);
  });

  test('ignores a control character', () {
    const event = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.enter,
      logicalKey: LogicalKeyboardKey.enter,
      character: '\n',
      timeStamp: Duration.zero,
    );

    expect(interpreter.interpret(event), isNull);
  });
}
