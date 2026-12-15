// SPDX-License-Identifier: MPL-2.0
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'reference_instrument.dart';

const builtInReferenceBankAsset = 'assets/sounds/reference-24.sf2.gz';
const builtInReferenceBankName = 'CrispTuner Reference 24';

ReferenceSoundFont decodeBuiltInReferenceBank(Uint8List compressed) {
  final pcm = GZipDecoder().decodeBytes(compressed, verify: true);
  return ReferenceSoundFont.parse(ByteData.sublistView(pcm));
}
