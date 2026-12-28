import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/utils/csv_row_parser.dart';

void main() {
  group('CsvRowParser.splitRows', () {
    List<String>? only(String row) => CsvRowParser.splitRows(row).single;

    test('plain comma-separated fields', () {
      expect(only('a,b,c'), ['a', 'b', 'c']);
    });

    test('quoted field with embedded comma', () {
      expect(only('a,"b,c",d'), ['a', 'b,c', 'd']);
    });

    test('escaped double-quote inside a quoted field', () {
      expect(only('a,"He said ""hi""",b'), ['a', 'He said "hi"', 'b']);
      expect(only('"""",""'), ['"', '']);
    });

    test('trailing empty field', () {
      expect(only('a,b,'), ['a', 'b', '']);
      expect(only('a,b,\n'), ['a', 'b', '']);
    });

    test('decimal-comma must be quoted to stay in one field', () {
      // Documents the rule the importer error message points to.
      expect(only('1,5,g'), ['1', '5', 'g']);
      expect(only('"1,5",g'), ['1,5', 'g']);
    });

    test('rows end at LF and CRLF, and blank lines are left out', () {
      expect(CsvRowParser.splitRows('a,b\r\n\r\n  \nc,d\n\n'), [
        ['a', 'b'],
        ['c', 'd'],
      ]);
      expect(CsvRowParser.splitRows(''), isEmpty);
      expect(CsvRowParser.splitRows(' \n\r\n'), isEmpty);
    });

    test('a quoted field keeps its line breaks and outer spaces', () {
      expect(CsvRowParser.splitRows('" a\nb\r\n",c\r\nd, e \n'), [
        [' a\nb\r\n', 'c'],
        ['d', 'e'],
      ]);
    });

    test('spaces around the quotes are not part of the field', () {
      expect(only('a, "b,c" ,d'), ['a', 'b,c', 'd']);
      expect(only('\uFEFF"a" ,b'), ['a', 'b']);
    });

    test('quotes in the middle of a field on one line read as before', () {
      expect(only('a,b "c,d" e,f'), ['a', 'b c,d e', 'f']);
      expect(only('a,"b" c,d'), ['a', 'b c', 'd']);
      expect(CsvRowParser.splitRows('a,b\n1,Pizza 12"\n2,Pizza 14"'), [
        ['a', 'b'],
        ['1', 'Pizza 12'],
        ['2', 'Pizza 14'],
      ]);
      expect(CsvRowParser.splitRows('a,b\n1"x","y\nc,d'), [
        ['a', 'b'],
        ['1x', 'y'],
        ['c', 'd'],
      ]);
    });

    test('an unclosed quote costs its own row, not the ones after it', () {
      const next = ['x', 'y'];
      for (final broken in [
        'a,b\n"1,2\nx,y',
        'a,b\n1,"2\nx,y\n',
        // Closed by the quote that opens a later field.
        'a,b\n"1,2\nx,"y"\n',
        // A later field starts with a comma, so what follows looks like a
        // new cell; the row has too many of them.
        'a,b\n"1,2\nx,y\n3,",4"\n',
        'a,b\n1" x,2\nx,y\n',
      ]) {
        final rows = CsvRowParser.splitRows(broken);
        expect(rows[0], ['a', 'b'], reason: broken);
        expect(rows[1], isNull, reason: broken);
        expect(rows[2], next, reason: broken);
      }
    });

    test('an unclosed quote in the first row', () {
      expect(CsvRowParser.splitRows('"a,b\n1,2\n'), [
        null,
        ['1', '2'],
      ]);
    });

    test('reads a large file in linear time', () {
      // Ten times the rows may take about ten times as long. Quadratic time
      // would be a hundred times.
      Duration timeFor(int rows, String row) {
        final csv = 'a,b\n${row * rows}';
        final watch = Stopwatch()..start();
        expect(CsvRowParser.splitRows(csv).length, greaterThan(rows));
        return watch.elapsed;
      }

      for (final row in [
        'plain,"Soup, ""hot""\nof the day"\n',
        // Every row is broken and has to be read again from the next line.
        '"Soup,1\n',
      ]) {
        timeFor(2000, row); // Warm-up.
        final small = timeFor(10000, row);
        final large = timeFor(100000, row);
        expect(
          large.inMicroseconds,
          lessThan(small.inMicroseconds * 40 + 500000),
          reason: row,
        );
      }
    });
  });

  group('CsvRowParser.parseDoubleOrNull', () {
    test('plain double parses', () {
      expect(CsvRowParser.parseDoubleOrNull('3.14'), 3.14);
    });

    test('comma decimal parses too', () {
      expect(CsvRowParser.parseDoubleOrNull('3,14'), 3.14);
    });

    test('leading and trailing whitespace is trimmed', () {
      expect(CsvRowParser.parseDoubleOrNull('  42 '), 42.0);
    });

    test('empty and null inputs return null', () {
      expect(CsvRowParser.parseDoubleOrNull(null), isNull);
      expect(CsvRowParser.parseDoubleOrNull(''), isNull);
      expect(CsvRowParser.parseDoubleOrNull('   '), isNull);
    });

    test('non-numeric returns null', () {
      expect(CsvRowParser.parseDoubleOrNull('abc'), isNull);
    });
  });
}
