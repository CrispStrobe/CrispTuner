#!/usr/bin/env python3
# SPDX-License-Identifier: MPL-2.0
"""Build a reference-tone bank from the pinned FluidR3 GM SF2.

Retains multisample zones and sustain loops. Stereo pairs are mixed to
mono, sample rates are halved, and long one-shots get a short fade.
Requires SoX. The input is the MIT-licensed FluidR3 GM bank at
https://raw.githubusercontent.com/urish/cinto/f5c3c5fb738af6a75c867cb9991900421c32a8fb/media/FluidR3%20GM.sf2
and is not included in the repository.
"""
import argparse
from array import array
import gzip
import hashlib
from pathlib import Path
import struct
import subprocess
import sys

SOURCE_SHA256 = "eebdac4b1f95625bf2902b77838769111cb478fb9d2c66aa8e9a8ae80fe7d0c0"
PROGRAMS = (
    0, 4, 6, 8, 11, 16, 19, 21, 24, 25, 32, 40,
    41, 42, 43, 46, 56, 60, 65, 68, 70, 71, 73, 74,
)


def chunks(data):
    pos = 0
    while pos < len(data):
        tag, size = struct.unpack_from("<4sI", data, pos)
        pos += 8
        yield tag, data[pos:pos + size]
        pos += size + (size & 1)


def chunk(tag, data):
    return struct.pack("<4sI", tag, len(data)) + data + b"\0" * (len(data) & 1)


def table(data, fmt):
    return list(struct.iter_unpack(fmt, data))


def pack_table(rows, fmt):
    return b"".join(struct.pack(fmt, *row) for row in rows)


def compact(source):
    lists = {data[:4]: dict(chunks(data[4:]))
             for tag, data in chunks(source[12:]) if tag == b"LIST"}
    pdta = lists[b"pdta"]
    info = lists[b"INFO"]
    sample_pcm = lists[b"sdta"][b"smpl"]
    formats = {
        b"phdr": "<20sHHHIII", b"pbag": "<HH", b"pgen": "<HH",
        b"pmod": "<HHhHH", b"inst": "<20sH", b"ibag": "<HH",
        b"igen": "<HH", b"imod": "<HHhHH", b"shdr": "<20sIIIIIBbHH",
    }
    tables = {tag: table(pdta[tag], fmt) for tag, fmt in formats.items()}
    new_tables = {tag: [] for tag in formats}
    samples = {}
    instruments = {}
    pcm = bytearray()

    def stereo_partner(index):
        row = tables[b"shdr"][index]
        _, start, end, loop_start, loop_end, rate, key, fine, link, kind = row
        if kind not in (2, 4):
            return None
        partner = tables[b"shdr"][link]
        _, other_start, other_end, other_loop_start, other_loop_end, *rest = partner
        if (rest == [rate, key, fine, index, 6 - kind]
                and (end - start, loop_start - start, loop_end - start) == (
                    other_end - other_start, other_loop_start - other_start,
                    other_loop_end - other_start,
                )):
            return link
        return None

    def canonical_sample(index):
        partner = stereo_partner(index)
        return min(index, partner) if partner is not None else index

    looping_samples = set()
    for instrument, row in enumerate(tables[b"inst"][:-1]):
        global_mode = 0
        for zone in range(row[1], tables[b"inst"][instrument + 1][1]):
            start, end = tables[b"ibag"][zone][0], tables[b"ibag"][zone + 1][0]
            generators = dict(tables[b"igen"][start:end])
            if 53 not in generators:
                global_mode = generators.get(54, 0)
            elif generators.get(54, global_mode) & 1:
                looping_samples.add(canonical_sample(generators[53]))

    def add_sample(index):
        index = canonical_sample(index)
        if index in samples:
            return samples[index]
        new_index = len(new_tables[b"shdr"])
        samples[index] = new_index
        name, start, end, loop_start, loop_end, rate, key, fine, _, _ = (
            tables[b"shdr"][index]
        )
        length = end - start
        capped = min(length, round(rate * 2.5)) if index not in looping_samples else length
        sample = sample_pcm[2 * start:2 * (start + capped)]
        partner = stereo_partner(index)
        if partner is not None or capped < length:
            mono = array("h")
            mono.frombytes(sample)
            if sys.byteorder != "little":
                mono.byteswap()
            if partner is not None:
                other_start = tables[b"shdr"][partner][1]
                other = array("h")
                other.frombytes(sample_pcm[2 * other_start:2 * (other_start + capped)])
                if sys.byteorder != "little":
                    other.byteswap()
                mono = array("h", ((left + right) // 2 for left, right in zip(mono, other)))
            if capped < length:
                fade = round(rate * .08)
                for i in range(fade):
                    mono[capped - fade + i] = mono[capped - fade + i] * (fade - 1 - i) // fade
            if sys.byteorder != "little":
                mono.byteswap()
            sample = mono.tobytes()

        target_rate = rate // 2
        filtered = subprocess.run(
            ["sox", "-D", "-t", "raw", "-r", str(rate), "-e", "signed-integer",
             "-b", "16", "-c", "1", "-L", "-", "-t", "raw", "-r",
             str(target_rate), "-e", "signed-integer", "-b", "16", "-L", "-",
             "gain", "-1", "rate", "-m"],
            input=sample, stdout=subprocess.PIPE, check=True,
        ).stdout
        target_length = len(filtered) // 2
        target_start = len(pcm) // 2
        target_loop_start = max(0, min((loop_start - start) // 2, target_length - 2))
        target_loop_end = max(target_loop_start + 1, min((loop_end - start) // 2, target_length))
        pcm.extend(filtered)
        # The zero guard after each sample is required by the SF2 format.
        pcm.extend(b"\0" * 92)
        new_tables[b"shdr"].append((
            name, target_start, target_start + target_length,
            target_start + target_loop_start, target_start + target_loop_end,
            target_rate, key, fine, 0, 1,
        ))
        return new_index

    def add_zones(prefix, start, stop, link_operator, remap):
        bag, gen, mod = (prefix + suffix for suffix in (b"bag", b"gen", b"mod"))
        seen_stereo = set()
        for index in range(start, stop):
            gen_start, mod_start = tables[bag][index]
            gen_end, mod_end = tables[bag][index + 1]
            generators = tables[gen][gen_start:gen_end]
            modulators = tables[mod][mod_start:mod_end]
            if any(operator in (0, 1, 2, 3, 4, 12, 45, 50) and amount
                   for operator, amount in generators):
                raise ValueError("Cannot resample zones with sample address offsets")
            if prefix == b"i":
                sample = dict(generators).get(53)
                if sample is not None and stereo_partner(sample) is not None:
                    generators = [
                        (operator, canonical_sample(amount) if operator == 53 else amount)
                        for operator, amount in generators if operator != 17
                    ]
                    key = (tuple(generators), tuple(modulators))
                    if key in seen_stereo:
                        continue
                    seen_stereo.add(key)
            new_tables[bag].append((len(new_tables[gen]), len(new_tables[mod])))
            for operator, amount in generators:
                if operator == link_operator:
                    amount = remap(amount)
                new_tables[gen].append((operator, amount))
            new_tables[mod].extend(modulators)

    def add_instrument(index):
        if index in instruments:
            return instruments[index]
        new_index = len(new_tables[b"inst"])
        instruments[index] = new_index
        name, start = tables[b"inst"][index]
        end = tables[b"inst"][index + 1][1]
        new_tables[b"inst"].append((name, len(new_tables[b"ibag"])))
        add_zones(b"i", start, end, 53, add_sample)
        return new_index

    for index, row in enumerate(tables[b"phdr"][:-1]):
        name, program, bank, start, *metadata = row
        if bank != 0 or program not in PROGRAMS:
            continue
        end = tables[b"phdr"][index + 1][3]
        new_tables[b"phdr"].append(
            (name, program, bank, len(new_tables[b"pbag"]), *metadata)
        )
        add_zones(b"p", start, end, 41, add_instrument)

    assert len(new_tables[b"phdr"]) == len(PROGRAMS)
    new_tables[b"phdr"].append(
        (b"EOP", 0, 0, len(new_tables[b"pbag"]), 0, 0, 0)
    )
    new_tables[b"inst"].append((b"EOI", len(new_tables[b"ibag"])))
    new_tables[b"shdr"].append((b"EOS", 0, 0, 0, 0, 0, 0, 0, 0, 0))
    for prefix in (b"p", b"i"):
        bag, gen, mod = (prefix + suffix for suffix in (b"bag", b"gen", b"mod"))
        new_tables[bag].append((len(new_tables[gen]), len(new_tables[mod])))
        new_tables[gen].append((0, 0))
        new_tables[mod].append((0, 0, 0, 0, 0))

    info[b"INAM"] = b"CrispTuner Reference 24\0"
    hydra_order = b"phdr pbag pmod pgen inst ibag imod igen shdr".split()
    output = (
        b"sfbk"
        + chunk(b"LIST", b"INFO" + b"".join(chunk(tag, value) for tag, value in info.items()))
        + chunk(b"LIST", b"sdta" + chunk(b"smpl", pcm))
        + chunk(b"LIST", b"pdta" + b"".join(
            chunk(tag, pack_table(new_tables[tag], formats[tag])) for tag in hydra_order
        ))
    )
    return chunk(b"RIFF", output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    source = memoryview(args.source.read_bytes())
    if hashlib.sha256(source).hexdigest() != SOURCE_SHA256:
        parser.error("Unexpected input SoundFont checksum")
    bank = compact(source)
    args.output.write_bytes(gzip.compress(bank, compresslevel=9, mtime=0))
    print(f"{len(PROGRAMS)} presets, {len(bank):,} bytes uncompressed, "
          f"{args.output.stat().st_size:,} bytes compressed")


if __name__ == "__main__":
    main()
