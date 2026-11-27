import 'package:elexis/services/lexico_escolar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LexicoEscolar', () {
    test('pliega tildes y eñe', () {
      expect(LexicoEscolar.plegar('niña'), 'nina');
      expect(LexicoEscolar.plegar('mamá'), 'mama');
      expect(LexicoEscolar.plegar('pingüino'), 'pinguino');
    });

    test('marca artículos y nexos como funcionales', () {
      expect(LexicoEscolar.esFuncional('el'), isTrue);
      expect(LexicoEscolar.esFuncional('casa'), isFalse);
    });

    test('reconoce palabras del aula y su plural', () {
      expect(LexicoEscolar.esPalabraCompleta('gato'), isTrue);
      expect(LexicoEscolar.pareceFormaLexica('gatos'), isTrue);
      expect(LexicoEscolar.esContenido('casa'), isTrue);
    });

    test('no trata una palabra inventada como léxico', () {
      expect(LexicoEscolar.esPalabraCompleta('xyzzy'), isFalse);
      expect(LexicoEscolar.pareceFormaLexica('xyzzy'), isFalse);
    });
  });
}
