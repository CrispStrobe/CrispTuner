// SPDX-License-Identifier: MPL-2.0

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' as archive;
import 'package:crisp_notation/crisp_notation.dart';
import 'package:xml/xml_events.dart' as xml;

import 'practice_reference.dart';

const referenceExtensions = [
  'mid',
  'midi',
  'musicxml',
  'xml',
  'mxl',
  'abc',
  'ly',
  'krn',
  'mei',
  'mscx',
  'mscz',
  'gp',
  'gp3',
  'gp4',
  'gp5',
  'gpif',
  'gabc',
];
const referenceByteLimit = 1024 * 1024;
const _measureLimit = 512;
const _staffLimit = 16;
const _elementLimit = 8192;
const _chordLimit = 128;

PracticeReference decodePracticeReference((String, Uint8List) input) {
  final (name, bytes) = input;
  if (bytes.isEmpty || bytes.length > referenceByteLimit) {
    throw const FormatException('Unsupported reference file size');
  }
  final extension = name.split('.').last.toLowerCase();
  String text() => utf8.decode(bytes);
  final List<Score> staves;
  switch (extension) {
    case 'mid':
    case 'midi':
      final tempo = _MidiBounds(bytes).check();
      final score = scoreFromMidi(bytes);
      staves = [if (tempo == null) score else score.copyWith(tempo: tempo)];
    case 'musicxml':
    case 'xml':
      staves = _musicXmlStaves(text());
    case 'mxl':
      if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
        _checkScoreArchive(bytes);
      }
      staves = _musicXmlStaves(readMusicXmlFromMxl(bytes));
    case 'abc':
      staves = staffSystemFromAbc(text()).staves;
    case 'ly':
      staves = multiPartFromLilyPond(text()).parts;
    case 'krn':
      staves = staffSystemFromKern(text()).staves;
    case 'mei':
      staves = staffSystemFromMei(_checkNotationXml(text())).staves;
    case 'mscx':
      staves = staffSystemFromMscx(_checkNotationXml(text())).staves;
    case 'mscz':
      _checkScoreArchive(bytes);
      staves = staffSystemFromMscx(
        _checkNotationXml(readMscxFromMscz(bytes)),
      ).staves;
    case 'gp':
      _checkScoreArchive(bytes);
      staves = multiPartScoreFromGpif(
        _checkNotationXml(readGpifFromGp(bytes)),
      ).parts;
    case 'gp3':
    case 'gp4':
    case 'gp5':
      staves = gpToMultiPart(bytes).parts;
    case 'gpif':
      staves = multiPartScoreFromGpif(_checkNotationXml(text())).parts;
    case 'gabc':
      staves = [scoreFromGabc(text())];
    default:
      throw const FormatException('Unsupported reference format');
  }
  if (staves.length > _staffLimit) {
    throw const FormatException('Reference has too many staves');
  }
  var elements = 0;
  final playable = <Score>[];
  for (final staff in staves) {
    if (staff.measures.length > _measureLimit) {
      throw const FormatException('Reference has too many measures');
    }
    var pitched = false;
    for (final measure in staff.measures) {
      for (final voice in [
        measure.elements,
        measure.voice2,
        measure.voice3,
        measure.voice4,
      ]) {
        elements += voice.length;
        for (final note in voice.whereType<NoteElement>()) {
          if (note.pitches.length > _chordLimit) {
            throw const FormatException('Reference chord is too large');
          }
          pitched = true;
        }
      }
    }
    if (pitched && !staff.metadata.isPercussion) playable.add(staff);
  }
  if (elements > _elementLimit || playable.isEmpty) {
    throw const FormatException('Unsupported reference content');
  }
  return PracticeReference(name, List.unmodifiable(playable));
}

List<Score> _musicXmlStaves(String source) {
  _checkMusicXml(source);
  return staffSystemFromMusicXml(source).staves;
}

String _checkNotationXml(String source) {
  var depth = 0;
  var events = 0;
  for (final event in xml.parseEvents(
    source,
    validateNesting: true,
    validateDocument: true,
  )) {
    if (++events > 100000) {
      throw const FormatException('Score XML is too dense');
    }
    switch (event) {
      case xml.XmlStartElementEvent(isSelfClosing: false):
        if (++depth > 32) throw const FormatException('Score XML is too deep');
      case xml.XmlEndElementEvent():
        depth--;
      default:
        break;
    }
  }
  return source;
}

/// Check the streamed output as well as each advertised ZIP size before
/// handing the original archive to the corresponding notation reader.
void _checkScoreArchive(Uint8List bytes) {
  final directory = archive.ZipDirectory()
    ..read(archive.InputMemoryStream(bytes));
  if (directory.fileHeaders.isEmpty || directory.fileHeaders.length > 128) {
    throw const FormatException('Invalid score archive');
  }
  var remaining = 4 * referenceByteLimit;
  for (final header in directory.fileHeaders) {
    final entry = header.file!;
    final size = entry.uncompressedSize;
    if (size < 0 ||
        size > referenceByteLimit ||
        size > remaining ||
        (entry.flags & 1) != 0 ||
        (entry.compressionMethod != archive.CompressionType.none &&
            entry.compressionMethod != archive.CompressionType.deflate)) {
      throw const FormatException('Unsupported score archive entry');
    }
    final output = _ScoreArchiveOutput(size);
    entry.decompress(output);
    if (output.length != size) {
      throw const FormatException('Incorrect score archive entry size');
    }
    remaining -= size;
  }
}

class _ScoreArchiveOutput extends archive.OutputMemoryStream {
  _ScoreArchiveOutput(this.limit);

  final int limit;

  void _check(int bytes) {
    if (bytes > limit - length) {
      throw const FormatException('Score archive expands past its limit');
    }
  }

  @override
  void writeByte(int value) {
    _check(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _check(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(archive.InputStream stream) {
    _check(stream.length);
    super.writeStream(stream);
  }
}

// Bound work before the notation reader expands gaps into rests or parses one
// part per staff. The XML event reader also checks the entire document.
void _checkMusicXml(String source) {
  const numericFields = {
    'divisions',
    'duration',
    'offset',
    'staves',
    'multiple-rest',
    'octave',
    'actual-notes',
    'normal-notes',
  };
  final tags = <String>[];
  var sawRoot = false;
  var events = 0;
  var divisions = 1;
  var measureWork = 0.0;
  var partMeasures = 0;
  var partStaves = 1;
  var staffCount = 0;
  var sourceNotes = 0;
  var numberText = StringBuffer();

  void close(String tag) {
    if (numericFields.contains(tag)) {
      final number = int.tryParse(numberText.toString().trim());
      if (number == null) throw const FormatException('Invalid score number');
      final withinBounds = switch (tag) {
        'divisions' => number >= 1 && number <= 65536,
        'duration' => number >= 0 && number <= divisions * 128,
        'offset' => number.abs() <= divisions * 128,
        'staves' => number >= 1 && number <= _staffLimit,
        'multiple-rest' => number >= 1 && number <= _measureLimit,
        'octave' => number >= -1 && number <= 9,
        _ => number >= 1 && number <= 64,
      };
      if (!withinBounds) throw const FormatException('Score exceeds bounds');
      if (tag == 'divisions') divisions = number;
      if (tag == 'staves' && number > partStaves) partStaves = number;
      if (tag == 'duration' || tag == 'offset') {
        measureWork += number.abs() / divisions;
        if (measureWork > 256) {
          throw const FormatException('MusicXML measure is too long');
        }
      }
      numberText = StringBuffer();
    }
    if (tag == 'part' && tags.length == 2) {
      staffCount += partStaves;
      if (staffCount > _staffLimit) {
        throw const FormatException('MusicXML has too many staves');
      }
    }
    tags.removeLast();
  }

  for (final event in xml.parseEvents(
    source,
    validateNesting: true,
    validateDocument: true,
  )) {
    if (++events > 100000) throw const FormatException('MusicXML is too dense');
    switch (event) {
      case xml.XmlStartElementEvent(:final name, :final isSelfClosing):
        if (tags.isEmpty) {
          if (sawRoot || name != 'score-partwise') {
            throw const FormatException('Expected partwise MusicXML');
          }
          sawRoot = true;
        } else if (numericFields.contains(tags.last)) {
          throw const FormatException('Invalid score number');
        }
        if ((name == 'part' && tags.length != 1) ||
            (name == 'measure' && (tags.length != 2 || tags.last != 'part'))) {
          throw const FormatException('Invalid MusicXML structure');
        }
        if (name == 'note' && ++sourceNotes > _elementLimit) {
          throw const FormatException('MusicXML has too many notes');
        }
        tags.add(name);
        if (tags.length > 32) {
          throw const FormatException('MusicXML is too deep');
        }
        if (name == 'part' && tags.length == 2) {
          divisions = 1;
          partMeasures = 0;
          partStaves = 1;
        }
        if (name == 'measure') {
          measureWork = 0;
          if (++partMeasures > _measureLimit) {
            throw const FormatException('MusicXML has too many measures');
          }
        }
        if (isSelfClosing) close(name);
      case xml.XmlEndElementEvent(:final name):
        close(name);
      case xml.XmlTextEvent(:final value) || xml.XmlCDATAEvent(:final value):
        if (tags.isNotEmpty && numericFields.contains(tags.last)) {
          if (numberText.length + value.length > 32) {
            throw const FormatException('Invalid score number');
          }
          // A numeric field can contain both text and CDATA.
          numberText.write(value);
        }
      default:
        break;
    }
  }
}

class _MidiBounds {
  _MidiBounds(Uint8List bytes)
      : data = ByteData.sublistView(bytes),
        end = bytes.length;

  final ByteData data;
  int end;
  int offset = 0;

  int _read(int count) {
    if (offset + count > end) throw const FormatException('Truncated MIDI');
    var value = 0;
    for (var i = 0; i < count; i++) {
      value = (value << 8) | data.getUint8(offset++);
    }
    return value;
  }

  int _variable() {
    var value = 0;
    for (var i = 0; i < 4; i++) {
      final byte = _read(1);
      value = (value << 7) | (byte & 127);
      if (byte < 128) return value;
    }
    throw const FormatException('Invalid MIDI delta or length');
  }

  Tempo? check() {
    if (_read(4) != 0x4d546864 || _read(4) != 6) {
      throw const FormatException('Invalid MIDI header');
    }
    final format = _read(2);
    final tracks = _read(2);
    final ppq = _read(2);
    if (format > 1 ||
        tracks < 1 ||
        tracks > 64 ||
        (format == 0 && tracks != 1) ||
        ppq < 1 ||
        ppq >= 0x8000) {
      throw const FormatException('Unsupported MIDI header');
    }
    final fileEnd = end;
    var maxTick = 0;
    var eventCount = 0;
    var noteCount = 0;
    final notesAtGridPosition = <int, int>{};
    TimeSignature? meter;
    Tempo? openingTempo;
    for (var track = 0; track < tracks; track++) {
      if (_read(4) != 0x4d54726b) {
        throw const FormatException('Invalid MIDI track');
      }
      final length = _read(4);
      if (length < 0 || length > fileEnd - offset) {
        throw const FormatException('Truncated MIDI track');
      }
      end = offset + length;
      var tick = 0;
      var runningStatus = 0;
      while (offset < end) {
        if (++eventCount > 32768) {
          throw const FormatException('MIDI is too dense');
        }
        tick += _variable();
        if (tick > ppq * _measureLimit * 4) {
          throw const FormatException('MIDI exceeds practice duration');
        }
        var status = _read(1);
        if (status < 128) {
          offset--;
          status = runningStatus;
        } else if (status < 240) {
          runningStatus = status;
        }
        if (status == 0xff || status == 0xf0 || status == 0xf7) {
          final type = status == 0xff ? _read(1) : -1;
          final size = _variable();
          if (size > end - offset) {
            throw const FormatException('Truncated MIDI event');
          }
          final next = offset + size;
          if (type == 0x58 && size >= 2 && meter == null) {
            final beats = _read(1);
            final exponent = _read(1);
            if (exponent <= 4) {
              meter = TimeSignature.tryParse(beats, 1 << exponent);
            }
          }
          if (type == 0x51 && tick == 0 && size == 3 && openingTempo == null) {
            final micros = _read(3);
            if (micros > 0) {
              openingTempo = Tempo(60000000 / micros, printed: false);
            }
          }
          offset = next;
          continue;
        }
        if (status < 0x80 || status >= 0xf0) {
          throw const FormatException('Invalid MIDI status');
        }
        final kind = status >> 4;
        final first = _read(1);
        final second = kind == 12 || kind == 13 ? 0 : _read(1);
        if (first >= 128 || second >= 128) {
          throw const FormatException('Invalid MIDI data');
        }
        if (kind == 9 && second > 0) {
          final position = (tick * 4 / ppq).round();
          final chordSize = (notesAtGridPosition[position] ?? 0) + 1;
          if (++noteCount > _elementLimit || chordSize > _chordLimit) {
            throw const FormatException('MIDI has too many notes');
          }
          notesAtGridPosition[position] = chordSize;
        }
      }
      if (tick > maxTick) maxTick = tick;
      end = fileEnd;
    }
    final signature = meter ?? TimeSignature.fourFour;
    if (offset != end ||
        maxTick * signature.beatUnit >
            ppq * _measureLimit * signature.beats * 4) {
      throw const FormatException('MIDI exceeds practice bounds');
    }
    return openingTempo;
  }
}
