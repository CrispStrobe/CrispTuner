// SPDX-License-Identifier: MPL-2.0
import 'dart:math' as math;

import 'reference_instrument.dart';

enum ReferenceTone {
  sine,
  triangle,
  organ;

  double sample(double phase, double radiansPerSample) {
    final fundamental = math.sin(phase);
    return switch (this) {
      sine => fundamental,
      triangle => 2 / math.pi * math.asin(fundamental),
      organ => radiansPerSample * 2 < math.pi
          ? (fundamental + .35 * math.sin(2 * phase)) / 1.35
          : fundamental,
    };
  }
}

const referenceToneAttackSeconds = .018;
const referenceToneReleaseSeconds = .024;

abstract interface class ReferenceToneOutput {
  set referenceTone(ReferenceTone tone);
  set referenceInstrument(ReferenceInstrument? instrument);
}
