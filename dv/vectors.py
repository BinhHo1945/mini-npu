"""Purpose: Generate top-level stimulus and byte-exact expected vector programs.
Ports/Parameters: test ID, array configuration, seed and output directory.
Operation: Emit host transactions and independent DMA checks from NPU-SPEC 1.1.
Test cases: T01–T15 correspond to the verification plan.
"""

import argparse
from pathlib import Path
from random import Random

from golden import (Dma, Gemm, Mem, Model, Op, Vector, bursts, ceil_div, latency,
                    layout, pack_i8, sa_parameters, signed, vu_parameters)


class Program:
    """Write vectors incrementally and maintain an independent memory image."""

    def __init__(self, stream, test, arr, seed):
        self.stream = stream
        self.arr = arr
        self.seed = seed
        self.rng = Random(seed)
        self.model = Model(arr, arr)
        self.external = {}
        self.covered = set()
        self.pending_coverage = set()
        self.next_address = 0x10000
        self.done = 0
        self.line("N", 1, test, f"arr{arr}", seed)

    def line(self, code, *args):
        """Write one action followed by its space-delimited arguments."""
        print(code, *args, file=self.stream)

    def cover(self, *bins):
        """Record classifications once. The merge accepts only passing test runs."""
        for coverage_bin in sorted(set(bins) - self.covered):
            self.line("K", coverage_bin)
            self.covered.add(coverage_bin)

    def block(self, op, address, data):
        """Write byte payload as fixed-width hexadecimal tokens."""
        self.line(op, f"{address:08x}", len(data))
        for start in range(0, len(data), 32):
            self.stream.write(data[start:start + 32].hex(" ") + "\n")

    def seed_bytes(self, address, data):
        """Initialize external bytes in both independent memory images."""
        self.external.update(enumerate(data, address))
        self.block("M", address, data)

    def reserve(self, length):
        """Allocate disjoint external buffers and leave guard bytes."""
        address = self.next_address
        self.next_address += (length + 255) & ~127
        return address

    def compare(self, addresses):
        """Compare resulting byte spans to exact modeled values."""
        ordered = sorted(set(addresses))
        if not ordered:
            return
        start = previous = ordered[0]
        for addr in ordered[1:] + [None]:
            if addr != previous + 1:
                self.block("V", start, bytes(self.external[i] for i in range(start, previous + 1)))
                if addr is None:
                    break
                start = addr
            previous = addr

    def read(self, address, value, response=0, mask=0xFFFFFFFF, delay=0):
        """Specify AXI4-Lite read response, data and compare mask."""
        self.line("R", f"{address:02x}", f"{value:08x}", f"{mask:08x}", response, delay)

    def write(self, address, value, response=0, strobe=15, delays=(0, 0, 0)):
        """Specify AW/W arrival and B backpressure independently."""
        self.line("W", f"{address:02x}", f"{value:08x}", f"{strobe:x}", response, *delays)

    def push_words(self, words, response=0, t=-1):
        """Write a command snapshot then issue one PUSH with expected B response."""
        self.line("P", *(f"{value:08x}" for value in words), response, t)

    def _trace(self, command, stop=None):
        """Queue expected address, direction and lane masks for DMA bursts."""
        width, _ = layout(command.memory, self.arr)
        index = 0
        for row in range(command.rows):
            address, _ = command.row(row)
            for burst in bursts(address, command.records * width):
                encoded = sum(mask << (8 * i) for i, mask in enumerate(burst.masks))
                self.line("B", int(command.op == Op.STORE), f"{burst.address:08x}",
                          burst.beats, f"{encoded:032x}")
                if stop == index:
                    return
                index += 1

    def _numeric_classes(self, command, output=False):
        """Classify the signed bytes that belong to the active compute shape."""
        chunks = []
        if isinstance(command, Gemm):
            opcode = int(Op.GEMM)
            if output:
                cols = 64 // self.arr
                blocks = ceil_div(command.n, self.arr)
                chunks = [self.model.records[Mem.SA_Y, row_index * cols + tile][:command.n - tile * self.arr]
                          for row_index in range(command.m) for tile in range(blocks)]
            else:
                cols = 784 // self.arr
                blocks = ceil_div(command.k, self.arr)
                chunks = [self.model.records[Mem.SA_A, row_index * cols + tile][:command.k - tile * self.arr]
                          for row_index in range(command.m) for tile in range(blocks)]
        elif isinstance(command, Vector):
            opcode = int(command.op)
            if output:
                slots = [command.dst]
            elif command.op == Op.LINEAR:
                slots = range(command.src_a, command.src_a + command.kb)
            elif command.op == Op.ADD:
                slots = [command.src_a, command.src_b]
            elif command.op == Op.ATTN:
                slots = [command.src_a, command.src_b, command.src_c]
            else:
                slots = [command.src_a]
            chunks = [self.model.records[Mem.VU_T, slot * 64 + row_index]
                      for slot in slots for row_index in range(command.s)]
        else:
            return
        values = set().union(*(set(record) for record in chunks))
        categories = {"neg" if signed(value, 8) < 0 else "pos" if value else "zero" for value in values}
        if 0x80 in values:
            categories.add("min")
        if 0x7F in values:
            categories.add("max")
        direction = "output" if output else "input"
        self.pending_coverage.update(f"G13.{direction}.{opcode}.{category}" for category in categories)

    def _classify(self, command):
        """Classify command arguments separately from the observed port counters."""
        if isinstance(command, Dma):
            width, _ = layout(command.memory, self.arr)
            length = command.records * width
            self.pending_coverage.add(f"G05.memory.{int(command.memory)}.{int(command.op)}")
            for row_index in range(command.rows):
                start, _ = command.row(row_index)
                end = start + length - 1
                self.pending_coverage.add(f"G05.offset.{start % 8}.{end % 8}")
                if start // 4096 != end // 4096:
                    self.pending_coverage.add("G05.4kb_split")
                if ceil_div((start % 8) + length, 8) > 16 and any(
                        burst.beats == 16 for burst in bursts(start, length)):
                    self.pending_coverage.add("G05.16_beat_split")
            if command.rows > 1:
                for name, stride, span in (("ext", command.ext_stride, length),
                                           ("int", command.int_stride, command.records)):
                    kind = "zero" if stride == 0 else "overlap" if stride < span else (
                           "adjacent" if stride == span else "gap")
                    self.pending_coverage.add(f"G05.{name}_stride.{kind}")
        elif isinstance(command, Gemm):
            self.pending_coverage.update(f"G08.{key}.{value}" for key, value in
                                         (("m", command.m), ("k", command.k), ("n", command.n)))
            if command.act_min > command.act_max:
                self.pending_coverage.add("G08.inverted_clamp")
        elif isinstance(command, Vector):
            if command.op == Op.LINEAR:
                self.pending_coverage.add(f"G09.kb.{command.kb}")
                alias = command.dst - command.src_a
                if 0 <= alias < command.kb:
                    self.pending_coverage.add(f"G09.alias.{alias}")
            if command.op == Op.ATTN:
                self.pending_coverage.add(f"G10.causal.{int(command.causal)}")
                if command.dst == command.src_a:
                    self.pending_coverage.add("G10.q_alias")
            if command.op in (Op.ADD, Op.LN, Op.GELU) and command.dst in (
                    (command.src_a, command.src_b) if command.op == Op.ADD else (command.src_a,)):
                self.pending_coverage.add(f"G11.alias.{command.op.name.lower()}")

    def push(self, command, *, check_timing=True):
        """Enqueue a valid command with scoreboard expectations."""
        if isinstance(command, Dma):
            self._trace(command)
        cycles = latency(command, self.arr, self.arr) if isinstance(command, (Gemm, Vector)) else -1
        self.push_words(command.words() if command != Op.FENCE else (0, 0, 0, 0, 0),
                        t=cycles if check_timing else -1)
        self._numeric_classes(command)
        self.model.execute(command.words() if command != Op.FENCE else (0, 0, 0, 0, 0), self.external)
        self._numeric_classes(command, output=True)
        self.done = (self.done + 1) & 0xFFFFFFFF
        self._classify(command)

    def wait(self):
        """Wait for architectural idle and check count and bytes outside STOREs."""
        self.line("D", f"{self.done:08x}")
        self.cover(*self.pending_coverage)
        self.pending_coverage.clear()

    def fence(self):
        """Insert and observe a single ordering barrier."""
        self.push(Op.FENCE)
        self.wait()

    def load(self, memory, record, records, *, rows=1, int_stride=0, offset=0):
        """Stage packed records, using one contiguous external source image."""
        width, _ = layout(memory, self.arr)
        payload = b"".join(records)
        if len(payload) % (rows * width):
            raise ValueError("incomplete LOAD rows")
        row_bytes = len(payload) // rows
        address = self.reserve(len(payload) + offset) + offset
        self.seed_bytes(address, payload)
        self.push(Dma(Op.LOAD, memory, record, address, row_bytes, row_bytes // width, rows, int_stride))
        self.wait()
        return address

    def store(self, memory, record, records, *, rows=1, int_stride=0, offset=0):
        """Store a packed destination with checked guard bytes on both sides."""
        width, _ = layout(memory, self.arr)
        row_bytes = records * width
        address = self.reserve(rows * row_bytes + offset + 16) + offset + 8
        data = bytes([0xA5] * (rows * row_bytes + 16))
        self.seed_bytes(address - 8, data)
        self.push(Dma(Op.STORE, memory, record, address, row_bytes, records, rows, int_stride))
        self.wait()
        self.compare(range(address - 8, address + rows * row_bytes + 8))
        return address

    def reset(self, *, idle, hold=2):
        """Reset DUT and responder and invalidate ambiguous internal records."""
        self.line("Z", hold)
        self.done = 0
        self.model.reset(idle=idle)
        self.pending_coverage.clear()

    def tensor(self, slot, rows):
        """Load a sequence of signed 64-lane rows."""
        self.load(Mem.VU_T, slot * 64, [pack_i8(row) for row in rows])

    def vu_config(self, params, slot=0):
        """Load one VU parameter set."""
        self.load(Mem.VU_P, slot * 64, [vu_parameters(gamma, bias) for gamma, bias in params])

    def weights(self, slot, columns):
        """Load VU_W by columns as required by MEM-003."""
        self.load(Mem.VU_W, slot * 64, [pack_i8(column) for column in columns])

    def sa_inputs(self, activations, weights, params, *, stored_cols=None, external_a=None):
        """Pack matrix rows with physical K/N record strides for the chosen ARR."""
        arr = self.arr
        rows, k = len(activations), len(weights)
        n = len(weights[0])
        padded = ceil_div(stored_cols or n, arr) * arr
        row_bytes = ceil_div(k, arr) * arr
        if external_a is None:
            records = [pack_i8(row).ljust(row_bytes, b"\xc9") for row in activations]
            self.load(Mem.SA_A, 0, records, rows=rows, int_stride=784 // arr)
        else:
            self.push(Dma(Op.LOAD, Mem.SA_A, 0, external_a, row_bytes, row_bytes // arr, rows, 784 // arr))
            self.wait()
        self.load(Mem.SA_W, 0, [pack_i8(row).ljust(padded, b"\x97") for row in weights],
                  rows=k, int_stride=64 // arr)
        self.load(Mem.SA_P, 0, [sa_parameters(*param) for param in params])

    def sa_result(self, rows, columns):
        """Store packed SA_Y slots with physical row stride."""
        return self.store(Mem.SA_Y, 0, ceil_div(columns, self.arr),
                          rows=rows, int_stride=64 // self.arr)


def row(*values):
    """Pad explicit lane values to one 64-lane input vector."""
    return list(values) + [0] * (64 - len(values))


def pattern(index):
    """Return deterministic mixed-sign data for lane- and record-order tests."""
    return (index * 73 + 19) % 256 - 128


def test_registers(p):
    """T01: Sweep all offsets, every strobe at legal targets and PUSH retention."""
    readable = {0: 0x4E505531, 8: 1, 12: 0, 16: 0, 20: 0, 24: 0,
                **{addr: 0 for addr in range(0x20, 0x34, 4)}}
    writable = {0x04, 0x34, *range(0x20, 0x34, 4)}
    for address in range(256):
        p.read(address, readable.get(address, 0), 0 if address in readable else 2)
        if address not in writable:
            p.write(address, 0xFFFFFFFF, 2)
            for register, value in readable.items():
                p.read(register, value)
    for register in range(0x20, 0x34, 4):
        readable[register] = 0x5A000000 | register
        p.write(register, readable[register])
    for strobe in range(15):
        for address in sorted(writable):
            p.write(address, 0xFFFFFFFF, 2, strobe)
            for register, value in readable.items():
                p.read(register, value)
    words = [0, 0xAAAAAAAA, 0x55555555, 0xFFFFFFFF, 0x0F0F0F0F]
    p.push_words(words)
    p.done += 1
    p.wait()
    for index, value in enumerate(words):
        p.read(0x20 + 4 * index, value)
    words[0] = 15
    p.push_words(words, 2)
    p.read(0x10, 2)
    for index, value in enumerate(words):
        p.read(0x20 + 4 * index, value)
    p.write(4, 0xFFFFFFFE)
    p.write(4, 1)
    p.wait()
    p.cover("G01.every_offset", "G01.partial_strobes", "G01.push_retention", "G06.ctrl_clear_noop")


def test_host(p):
    """T02: AW/W skew, response stalls and overlapping CSR read/update."""
    value = 0
    for index in range(64):
        new = p.rng.getrandbits(32)
        lag = p.rng.randrange(1, 8)
        aw, w = [(0, lag), (lag, 0), (0, 0)][index % 3]
        p.write(0x20, new, delays=(aw, w, p.rng.randrange(8)))
        p.read(0x20, new, delay=p.rng.randrange(8))
        value = p.rng.getrandbits(32)
        p.line("O", f"{new:08x}", f"{value:08x}", index % 8)
        p.read(0x20, value)


def simple_vu(p, count=1):
    """Initialize disjoint operand slots for embedded ADD/GELU tests."""
    p.tensor(0, [row(i, -i, 31) for i in range(count)])
    p.tensor(1, [row(2 * i, 3, -30) for i in range(count)])


def test_queues(p):
    """T03: Full DMA and compute queues, paired barriers and seamless compute."""
    simple_vu(p, 64)
    data = bytes([0x3B] * 64)
    p.seed_bytes(0x9000, data)
    transfer = Dma(Op.LOAD, Mem.VU_T, 15 * 64, 0x9000, 0, 1, 1, 0)
    p.line("H", 1)
    p.push(transfer)
    for level in range(1, 17):
        p.push(transfer)
        p.read(0x14, level)
    p.read(0x14, 16)
    p.push_words(transfer.words(), 2)
    p.push_words((0, 0, 0, 0, 0), 2)
    p.read(0x10, 3)
    p.push_words((15, 0, 0, 0, 0), 2)
    p.read(0x10, 2)
    p.cover("G06.invalid_full")
    p.line("H", 0)
    p.fence()
    long_cmd = Vector(Op.LN, 64, dst=3)
    p.vu_config([(64, 0)] * 64)
    # Block DMA while both queues fill independently under a long compute.
    p.line("H", 1)
    p.push(long_cmd)
    p.push(transfer)
    for _ in range(16):
        p.push(transfer)
    for index in range(16):
        p.push(Vector(Op.GELU, 64, dst=4 + index % 2, gelu_b=80, gelu_k=7092, mult=37, shift=19))
        p.read(0x14, ((index + 1) << 8) | 16)
    p.read(0x14, 0x1010)
    p.push_words(long_cmd.words(), 2)
    p.push_words((0, 0, 0, 0, 0), 2)
    p.read(0x10, 3)
    p.cover("G06.both_full")
    p.line("H", 0)
    p.wait()
    # Queue work behind a barrier while both engines are active, then repeat
    # with only compute active. The SVA predictor checks the actual issue edge.
    for active_dma in (True, False):
        if active_dma:
            p.line("H", 1)
            p.push(transfer)
        p.push(long_cmd)
        p.push(Op.FENCE)
        p.push(Vector(Op.ADD, 64, src_b=1, dst=6), check_timing=False)
        if active_dma:
            p.push(transfer)
            p.line("H", 0)
        p.wait()
        p.store(Mem.VU_T, 6 * 64, 64)
    p.fence()
    p.store(Mem.VU_T, 5 * 64, 64)
    p.cover("G03.paired_fence")
    # Sweep B release around compute retirement. DMA may have legal tail
    # cycles after B, so count the actual shared retirement rather than assume it.
    target = p.reserve(64)
    p.seed_bytes(target, bytes(64))
    for lead in range(17):
        p.line("J", 2)
        p.push(Dma(Op.STORE, Mem.VU_T, 0, target, 0, 1, 1, 0))
        p.push(Vector(Op.ADD, 64, src_b=1, dst=6))
        p.line("C", lead)
        p.wait()
        p.compare(range(target, target + 64))


def test_reject(p):
    """T04: Exhaust field failures and ensure no side effects before recovery."""
    bad = [((opcode, 0, 0, 0, 0), f"reserved_opcode.{opcode}") for opcode in range(9, 16)]
    for op in (Op.LOAD, Op.STORE):
        for memory in Mem:
            width, count = layout(memory, p.arr)
            legal = memory in ((Mem.SA_Y, Mem.VU_T, Mem.VU_ST) if op == Op.STORE else
                               (Mem.SA_A, Mem.SA_W, Mem.SA_P, Mem.VU_T, Mem.VU_W, Mem.VU_P))
            if not legal:
                bad.append((Dma(op, memory, 0, 0, 0, 1, 1, 0).words(), "invalid.dma_direction"))
            for predicate, rec, addr, ext, nr, rows, stride in [
                ("zero_records", 0, 0, 0, 0, 1, 0),
                ("zero_rows", 0, 0, 0, 1, 0, 0),
                ("record_overflow", count, 0, 0, 1, 1, 0),
                ("record_overflow", count - 1, 0, 0, 2, 1, 0),
                ("record_overflow", 0, 0, 0, 1, 2, count),
                ("external_overflow", 0, 2**32 - width + 1, 0, 1, 1, 0),
                ("external_overflow", 0, 0x40, 0xFFFFFFFF, 1, 2, 0),
            ]:
                words = Dma(op, memory, rec, addr, ext, nr, rows, stride).words()
                # Count an isolated invalid field only on a legal direction.
                bad.append((words, f"invalid.dma_{predicate}" if legal else None))
    for dimension, m, k, n in [("m", 0, 1, 1), ("m", 65, 1, 1), ("k", 1, 0, 1),
                                ("k", 1, 785, 1), ("n", 1, 1, 0), ("n", 1, 1, 65)]:
        bad.append((Gemm(m, k, n).words(), f"invalid.gemm_{dimension}"))
    for op in (Op.LINEAR, Op.ATTN, Op.ADD, Op.LN, Op.GELU):
        bad.extend((Vector(op, s, dst=1).words(), "invalid.vu_s") for s in (0, 65, 127))
    for kb in (0, 5, 6, 7):
        bad.append((Vector(Op.LINEAR, 1, kb=kb).words(), "invalid.linear_kb"))
    bad.extend(((Vector(Op.LINEAR, 1, src_a=13, kb=4).words(), "invalid.linear_src_span"),
                (Vector(Op.LINEAR, 1, wsel=13, kb=4).words(), "invalid.linear_w_span"),
                (Vector(Op.ATTN, 1, src_b=1).words(), "invalid.attn_alias"),
                (Vector(Op.ATTN, 1, src_c=1).words(), "invalid.attn_alias")))
    bad.extend(((Dma(Op.LOAD, Mem.VU_T, 0, 0, 0, 0xFFFF, 1, 0).words(), "invalid.dma_record_overflow"),
                (Dma(Op.LOAD, Mem.VU_T, 0, 0, 0xFFFFFFFF, 1, 0xFFFF, 0xFFFF).words(), None)))
    for words, coverage_bin in bad:
        p.push_words(words, 2)
        p.read(16, 2)
        p.read(20, 0)
        p.read(24, 0)
        if coverage_bin is not None:
            p.cover(f"G06.{coverage_bin}")
    p.fence()


def test_dma(p):
    """T05: Verify all directions, lane offsets, burst caps and row overlap."""
    simple_vu(p, 64)
    p.tensor(2, [row(1)] * 64)
    p.push(Vector(Op.ATTN, 64, src_b=1, src_c=2, dst=3))
    p.wait()
    p.line("Y", 1)
    for offset in range(8):
        start = 0x1FF8 + offset
        p.seed_bytes(start - 8, bytes((i * 37 + offset) & 255 for i in range(824)))
        for count in range(1, 17):
            p.push(Dma(Op.LOAD, Mem.VU_P, 15 * 64, start, 0, count, 1, 0))
            p.wait()
            p.store(Mem.VU_ST, 0, count, offset=offset)
        p.push(Dma(Op.LOAD, Mem.VU_T, 14 * 64, start, 71, 2, 3, 1))
        p.wait()
        p.store(Mem.VU_T, 14 * 64, 4, offset=offset)
    p.line("Y", 0)
    # The same row goes to several internal records. External STORE rows overlap.
    src = 0x9000
    dst = 0xAFFD
    p.seed_bytes(src, bytes(range(128)))
    p.seed_bytes(dst - 8, bytes([0xC2] * 160))
    p.push(Dma(Op.LOAD, Mem.VU_T, 9 * 64, src, 0, 1, 3, 2))
    p.wait()
    p.seed_bytes(src, bytes((i * 11) & 255 for i in range(222)))
    p.push(Dma(Op.LOAD, Mem.VU_T, 9 * 64, src, 73, 1, 3, 2))
    p.wait()
    p.push(Dma(Op.STORE, Mem.VU_T, 9 * 64, dst, 21, 1, 3, 2))
    p.wait()
    p.compare(range(dst - 8, dst + 152))
    # An exact 2^32 endpoint is legal. The aligned burst still fits AXI address space.
    p.seed_bytes(2**32 - 64, bytes([0x3A] * 64))
    p.push(Dma(Op.LOAD, Mem.VU_T, 1023, 2**32 - 64, 0, 1, 1, 0))
    p.wait()
    p.store(Mem.VU_T, 1023, 1)
    # Check the normative 16-byte crossing using ARR-specific record count.
    p.seed_bytes(0x1FFD, bytes(range(16)))
    p.push(Dma(Op.LOAD, Mem.SA_A, 0, 0x1FFD, 0, 16 // p.arr, 1, 0))
    p.wait()
    p.load(Mem.SA_W, 0, [pack_i8([1] * 16)])
    p.load(Mem.SA_P, 0, [sa_parameters(0, 1, 0)] * 16)
    p.push(Gemm(1, 1, 16))
    p.wait()
    p.push(Dma(Op.STORE, Mem.SA_Y, 0, 0x1FFD, 0, 16 // p.arr, 1, 0))
    p.wait()
    p.compare(range(0x1FF5, 0x2015))
    # A maximum row count is legal when both address generators repeat a record.
    if p.seed == 1:
        p.vu_config([(64, 0)] * 64)
        address = p.reserve(8)
        p.seed_bytes(address, vu_parameters(17, -29))
        p.push(Dma(Op.LOAD, Mem.VU_P, 0, address, 0, 1, 0xFFFF, 0))
        p.wait()
        p.push(Vector(Op.LN, 1, dst=6, shift=4))
        p.wait()
        p.store(Mem.VU_T, 6 * 64, 1)
        p.cover("G05.max_rows")


def test_errors(p):
    """T06: Fail bursts on both directions and recover through CTRL."""
    simple_vu(p, 64)
    for write in (False, True):
        transfer = Dma(Op.STORE if write else Op.LOAD, Mem.VU_T, 0,
                       0x7005, 0, 5, 1, 0)
        p.seed_bytes(0x6FFD, bytes([0xCE] * 352))
        geometry = list(bursts(transfer.address, 320))
        for burst_index in range(len(geometry)):
            burst = geometry[burst_index]
            for beat in ([0] if write else sorted({0, burst.beats // 2, burst.beats - 1})):
                for response in (2, 3):
                    p.line("H", 1)
                    p._trace(transfer, stop=burst_index)
                    p.line("E", burst_index, beat, response)
                    p.push_words(transfer.words())
                    # The stalled DMA cannot fail before queuing a follower and issuing compute.
                    p.push(Vector(Op.GELU, 64, src_a=1, dst=2, gelu_b=80,
                                  gelu_k=7092, mult=37, shift=19))
                    p.push_words((0, 0, 0, 0, 0))
                    p.line("H", 0)
                    p.wait()
                    p.read(8, 3 | (response << 4) | (int(write) << 6))
                    p.read(12, burst.address)
                    p.read(20, 0)
                    p.push_words((15, 0, 0, 0, 0), 2)
                    p.read(16, 1)
                    p.write(4, 1, response=2, strobe=1)
                    p.read(8, 3 | (response << 4) | (int(write) << 6))
                    p.read(12, burst.address)
                    if write:
                        p.line("U")
                    p.write(4, 1)
                    p.read(8, 1)
                    p.read(12, 0)
                    position = "first" if burst_index == 0 else "last" if burst_index == len(geometry) - 1 else "middle"
                    p.cover("G06.error_invalid", "G06.recover",
                            f"G06.response.{'write' if write else 'read'}.{response}.{position}")
                    if not write:
                        beat_position = "first" if beat == 0 else "last" if beat == burst.beats - 1 else "middle"
                        p.cover(f"G06.read_beat.{beat_position}")

                        simple_vu(p, 64)
    # A response with bit 1 clear is non-failing even when its low bit is one.
    p.line("E", 0, 0, 1)
    p.tensor(14, [row(-1, 2, -3)])
    p.line("E", 0, 0, 1)
    p.store(Mem.VU_T, 14 * 64, 1)
    p.read(8, 1)
    p.cover("G06.exokay_read", "G06.exokay_write")

    # Align one PUSH with the failing terminal beat, and issue compute on a second one.
    for compute in (False, True):
        address = 0x6FE0
        p.seed_bytes(address, bytes([0xA5] * 16))
        command = Dma(Op.LOAD, Mem.VU_P, 64, address, 0, 2, 1, 0)
        p.line("J", 1)
        p._trace(command)
        p.line("E", 0, 0, 2)
        p.line("L", 1, 3)
        p.push_words(command.words())
        if compute:
            follow = Vector(Op.ADD, 4, src_a=0, src_b=1, dst=7)
            words, t = follow.words(), latency(follow, p.arr, p.arr)
            p.model.execute(words, p.external)
            p.done += 1
        else:
            words, t = (0, 0, 0, 0, 0), -1
        p.line("X", int(compute), 0, *(f"{word:08x}" for word in words), t)
        p.wait()
        p.read(8, 0x23)
        p.read(12, address)
        p.cover("G06.first_error_wins")
        p.write(4, 1)
        if compute:
            p.store(Mem.VU_T, 7 * 64, 4)
    fault_push_admission(p)
    p.fence()


def fault_push_admission(p):
    """Exercise ERR-014 admission against each pre-edge queue state in scope."""
    invalid = (15, 0, 0, 0, 0)
    fence = (0, 0, 0, 0, 0)
    compute = Vector(Op.LN, 64, dst=3)
    p.vu_config([(64, 0)] * 64)
    p.wait()
    address = p.reserve(64)
    p.seed_bytes(address, bytes([0xA5] * 64))
    load = Dma(Op.LOAD, Mem.VU_P, 64, address, 0, 1, 1, 0)
    store = Dma(Op.STORE, Mem.VU_T, 64, address, 0, 1, 1, 0)
    invalid_load = Dma(Op.LOAD, Mem.VU_P, 64, address, 0, 0, 1, 0).words()
    cases = (
        ("admitted", False, False, fence, 0),
        ("invalid", False, False, invalid, 2),
        ("dma_full", True, False, load.words(), 3),
        ("compute_full", False, True, compute.words(), 3),
        ("fence_dma_full", True, False, fence, 3),
        ("fence_compute_full", False, True, fence, 3),
        ("invalid_full", True, True, invalid_load, 2),
    )

    # Hold the failing terminal response until command staging and CSR reads finish.
    for direction, command, error_code in (("read", load, 2), ("write", store, 3)):
        for scenario, dma_full, compute_full, words, reason in cases:
            p.line("J", 1)
            p._trace(command)
            p.line("E", 0, 0, error_code)
            p.push_words(command.words())
            p.push(compute)

            # Queued followers must be flushed. Their results and bursts are unexpected.
            for full, queued in ((dma_full, load.words()), (compute_full, compute.words())):
                for _ in range(16 if full else 0):
                    p.push_words(queued)
            p.read(0x14, (0x10 if dma_full else 0) | (0x1000 if compute_full else 0))

            # Seed a different REJECT value before every update under test.
            if reason == 2:
                if dma_full:
                    p.push_words(fence, 2)
                    previous_reject = 3
                else:
                    # The preceding admissible case leaves the reason-1 probe in REJECT.
                    previous_reject = 1
            else:
                p.push_words(invalid, 2)
                previous_reject = 2
            p.read(0x10, previous_reject)
            p.line("X", 0, reason, *(f"{word:08x}" for word in words), -1)
            p.read(0x10, reason or previous_reject)
            p.read(0x14, 0)
            p.wait()
            p.read(8, 3 | (error_code << 4) | ((direction == "write") << 6))
            p.read(12, address)
            if direction == "write":
                p.line("U")
            p.push_words(invalid, 2)
            p.read(0x10, 1)
            p.write(4, 1)
            p.read(8, 1)
            p.store(Mem.VU_T, 3 * 64, 64)
            p.cover(f"G06.err014.{scenario}.{direction}")


def test_concurrent(p):
    """T07: Run both DMA directions against every independent compute command."""
    simple_vu(p, 64)
    p.tensor(2, [row(1, 2, 3)] * 64)
    p.tensor(15, [row(7)] * 64)
    p.weights(0, [row(1)] * 64)
    p.vu_config([(64, 0)] * 64)
    p.sa_inputs([[2] * 32] * 32, [[3] * 16] * 32, [(0, 1, 1)] * 16)
    commands = [Gemm(32, 32, 16), Vector(Op.LINEAR, 64, dst=4),
                Vector(Op.ATTN, 64, src_b=1, src_c=2, dst=4),
                Vector(Op.ADD, 64, src_b=1, dst=4), Vector(Op.LN, 64, dst=4),
                Vector(Op.GELU, 64, dst=4, gelu_b=80, gelu_k=7092, mult=37, shift=19)]
    for command in commands:
        p.push(command)
        p.wait()
        if isinstance(command, Gemm):
            p.sa_result(command.m, command.n)
        else:
            p.store(Mem.VU_T, command.dst * 64, command.s)
        for write in (False, True):
            addr = p.reserve(4104) + 3
            p.seed_bytes(addr - 3, bytes([0x72] * 4104))
            # A STORE safely reads the same activation records as VU compute.
            slot = 0 if write and isinstance(command, Vector) else 15
            dma = Dma(Op.STORE if write else Op.LOAD, Mem.VU_T, slot * 64, addr, 0, 64, 1, 0)
            if write:
                p.push(command)
                p.push(dma)
            else:
                p.line("H", 1)
                p.push(dma)
                p.push(command)
                p.line("H", 0)
            p.fence()
            p.compare(range(addr - 3, addr + 4101))
            if isinstance(command, Gemm):
                p.sa_result(command.m, command.n)
            else:
                p.store(Mem.VU_T, command.dst * 64, command.s)
                if write:
                    p.cover("G07.read_only_share")
    p.cover("G07.serial_equivalence", "G07.fence_release")


def test_sa(p):
    """T08: A.1, legal extrema, tile tails, Y preservation and ordered clamp."""
    p.sa_inputs([[1] * 8] * 8, [[2] * 8] * 8, [(0, 1, 1)] * 8)
    p.push(Gemm(8, 8, 8))
    p.wait()
    p.sa_result(8, 8)
    p.cover("G08.a1")
    params = [(0, 1, 1), (2, 1, 1), (-2, 1, 1), (-4, 1, 1),
              (0, 1, 0), (0, 1, 0), (2**31 - 1, 0xFFFFFFFF, 0), (-(2**31), 0x7FFFFFFF, 0)]
    p.sa_inputs([[1]], [[1, 1, -1, 1, 127, -128, 127, -128]], params)
    p.push(Gemm(1, 1, 8))
    p.wait()
    p.sa_result(1, 8)
    p.cover("G08.signed_tie", "G08.saturation_low", "G08.saturation_high")
    for run, (m, k, n) in enumerate([(1, 1, 1), (15, p.arr - 1, p.arr - 1),
                                    (16, p.arr, p.arr), (17, p.arr + 1, p.arr + 1),
                                    (63, 783, 63), (64, 784, 64)]):
        activations = [[pattern(p.rng.randrange(256)) for _ in range(k)] for _ in range(m)]
        weights = [[pattern(i * 17 + j * 3) for j in range(n)] for i in range(k)]
        params = [(0, 1, 1), (2**31 - 1, 0xFFFFFFFF, 63), (-(2**31), 0x7FFFFFFF, 31),
                  (-5, 0, 0), (3, 1, 0)]
        p.sa_inputs(activations, weights, [params[index % len(params)] for index in range(n)])
        p.push(Gemm(m, k, n, -128 if run % 2 else 127, 21 if run == 2 else -128,
                    -19 if run == 2 else 127))
        p.wait()
        p.sa_result(m, n)
        if m > 1 and n > 1:
            p.push(Gemm(1, 1, 1))
            p.wait()
            p.sa_result(m, n)
            p.cover("G08.masked_guard")


def test_linear(p):
    """T09: A.2 and every chunk and source alias at the upper slot boundary."""
    p.tensor(0, [[1] * 64])
    p.weights(0, [[1] * 64] + [[0] * 64 for _ in range(63)])
    p.vu_config([(0, 36)] + [(0, 0)] * 63)
    p.push(Vector(Op.LINEAR, 1, dst=1, shift=1))
    p.wait()
    p.store(Mem.VU_T, 64, 1)
    p.cover("G09.a2", "G09.column_layout")
    for chunks in range(1, 5):
        base = 16 - chunks
        for slot in range(base, 16):
            rows = [[pattern(i * 64 + j + slot) for j in range(64)] for i in range(64)]
            p.tensor(slot, rows)
            p.weights(slot, [[pattern(slot + 17 * c + k) for k in range(64)] for c in range(64)])
        p.vu_config([(0, (index - 31) * 821) for index in range(64)], slot=15)
        for alias in range(chunks):
            s = [1, p.arr, p.arr + 1, 64][alias]
            p.push(Vector(Op.LINEAR, s, src_a=base, dst=base + alias, wsel=base,
                          psel=15, kb=chunks, mult=65535, shift=30 if chunks > 1 else 23))
            p.wait()
            p.store(Mem.VU_T, (base + alias) * 64, 64)
            if s < 64:
                p.cover("G09.dst_tail")


def test_attention(p):
    """T10: A.3–A.5, LUT offsets, causal tails, aliases and stats preservation."""
    p.tensor(0, [row(1)] * 16)
    p.tensor(1, [row(3)] * 8 + [row(5)] * 8)
    p.tensor(2, [row(10)] * 8 + [row(30)] * 8)
    for causal in (False, True):
        p.push(Vector(Op.ATTN, 16, src_b=1, src_c=2, dst=3, mult=32, causal=causal))
        p.wait()
        p.store(Mem.VU_T, 3 * 64, 16)
        p.store(Mem.VU_ST, 0, 16)
        p.cover("G10.a4" if causal else "G10.a3")
    for reverse in (False, True):
        p.tensor(0, [row(1)] * 32)
        p.tensor(1, [row(5 if reverse else 3)] * 16 + [row(3 if reverse else 5)] * 16)
        p.tensor(2, [row(10)] * 16 + [row(30)] * 16)
        p.push(Vector(Op.ATTN, 32, src_b=1, src_c=2, dst=3, mult=32))
        p.wait()
        p.store(Mem.VU_T, 3 * 64, 32)
        p.store(Mem.VU_ST, 0, 32)
        p.cover("G10.tile_max.fall" if reverse else "G10.tile_max.rise")
    p.tensor(1, [row(0), row(1)])
    p.tensor(2, [row(100), row(0)])
    p.push(Vector(Op.ATTN, 2, src_b=1, src_c=2, dst=0, mult=16))
    p.wait()
    p.store(Mem.VU_T, 0, 16)
    p.store(Mem.VU_ST, 0, 16)
    p.cover("G10.a5", "G10.stats_tail")
    p.tensor(1, [row(-1, -8, -64)] + [row()] * 63)
    p.tensor(2, [row(-127, 127)] + [row(50, -50)] * 63)
    for start in range(0, 545, 64):
        p.tensor(0, [row(delta % 8, (delta // 8) % 8, delta // 64)
                     for delta in range(start, start + 64)])
        p.push(Vector(Op.ATTN, 64, src_b=1, src_c=2, dst=4))
        p.wait()
        p.store(Mem.VU_T, 4 * 64, 64)
        p.store(Mem.VU_ST, 0, 64)
        p.cover(*(f"G10.exp.{delta}" for delta in range(start, min(545, start + 64))), "G10.tile_max.same")
    p.tensor(0, [row(127)] * 64)
    p.tensor(1, [row(-128), row(127)] + [row(0)] * 62)
    for s in (1, p.arr - 1, p.arr, p.arr + 1, 63, 64):
        p.push(Vector(Op.ATTN, s, src_b=1, src_c=2, dst=4, causal=True, mult=65535))
        p.wait()
        p.store(Mem.VU_T, 4 * 64, 64)
        p.store(Mem.VU_ST, 0, 64)
    p.push(Vector(Op.ADD, 64, src_b=1, dst=0))
    p.wait()
    p.store(Mem.VU_ST, 0, 64)
    p.cover("G10.exp.65535")


def test_elementwise(p):
    """T11: A.6–A.8, full signed GELU domain, LN extrema and ADD scales."""
    p.tensor(0, [[10] * 32 + [-10] * 32, [32] * 64, row(-128, 127, 126)])
    p.vu_config([(64, 0)] * 64)
    p.push(Vector(Op.LN, 3, dst=0, shift=10))
    p.wait()
    p.store(Mem.VU_T, 0, 3)
    p.cover("G11.a6", "G11.ln_variance.zero", "G11.ln_variance.nonzero", "G11.ln_exact_root", "G11.ln_floor_root")
    p.tensor(0, [row(32, -32, 0)])
    p.push(Vector(Op.GELU, 1, dst=0, gelu_b=80, gelu_k=7092, mult=37, shift=19))
    p.wait()
    p.store(Mem.VU_T, 0, 1)
    p.cover("G11.a7")
    p.tensor(0, [row(5, -3, 100)])
    p.tensor(1, [row(2, -2, 100)])
    p.push(Vector(Op.ADD, 1, src_b=1, dst=1, shift=1))
    p.wait()
    p.store(Mem.VU_T, 64, 1)
    p.cover("G11.a8")
    values = [list(range(start, start + 64)) for start in range(-128, 128, 64)]
    for b, k in [(0, 0), (80, 7092), (127, 0), (128, 100), (1023, (1 << 20) - 1)]:
        p.tensor(0, values)
        p.push(Vector(Op.GELU, 4, dst=0, gelu_b=b, gelu_k=k, mult=65535, shift=29))
        p.wait()
        p.store(Mem.VU_T, 0, 4)
    p.cover(*(f"G11.gelu_x.{value}" for value in range(-128, 128)),
            "G11.gelu_poly.neg", "G11.gelu_poly.zero", "G11.gelu_poly.pos")
    p.tensor(0, values)
    p.tensor(1, values[::-1])
    p.push(Vector(Op.ADD, 4, src_b=1, dst=0, mult=65535, mult_b=131, shift=13))
    p.wait()
    p.store(Mem.VU_T, 0, 4)
    p.vu_config([(-32768 if index % 2 else 32767, (index - 31) * 90_000)
                 for index in range(64)], slot=15)
    p.push(Vector(Op.LN, 4, dst=0, psel=15, shift=9))
    p.wait()
    p.store(Mem.VU_T, 0, 4)


def test_reset(p):
    """T12: Reset idle, with DMA outstanding and during each compute command."""
    simple_vu(p, 64)
    p.reset(idle=True)
    p.read(0, 0x4E505531)
    for address in [12, 16, 20, 24, 32, 36, 40, 44, 48]:
        p.read(address, 0)
    p.read(8, 1)
    p.store(Mem.VU_T, 0, 64)
    p.cover("G12.idle_retention")
    for token, category in enumerate(("live_host_b", "live_host_r", "live_host_aw", "live_host_w")):
        p.line("Q", token)
        p.done = 0
        p.model.reset(idle=False)
        p.wait()
        p.cover(f"G12.{category}")
    phases = ("ar_stall", "r_data", "r_wait", "aw_stall", "w_stall", "b_wait")
    for phase, name in enumerate(phases):
        write = phase >= 3
        if write:
            simple_vu(p, 8)
        address = p.reserve(512)
        p.seed_bytes(address, bytes([0x51] * 512))
        cmd = Dma(Op.STORE if write else Op.LOAD, Mem.VU_T, 0, address, 0, 8, 1, 0)
        p.line("H", int(phase in (0, 3)))
        if phase in (2, 5):
            p.line("J", 2)
        if phase == 4:
            p.line("J", 3)
        p._trace(cmd)
        p.push_words(cmd.words())
        p.line("A", phase)
        if phase == 5:
            # B is held after the first WLAST. DMA-007 prevents any later AW
            # from being offered before that response handshakes.
            complete_store = {}
            p.model.execute(cmd.words(), complete_store)
            first = next(bursts(address, cmd.records * layout(cmd.memory, p.arr)[0]))
            for beat_index, mask in enumerate(first.masks):
                for lane in range(8):
                    if mask & (1 << lane):
                        written = first.address + 8 * beat_index + lane
                        p.external[written] = complete_store[written]
        p.reset(idle=False, hold=2 + p.rng.randrange(4))
        p.wait()
        if write:
            p.compare(range(address, address + 512))
        p.cover(f"G12.dma.{name}")
    # Assert reset with a visible bus error latched.
    command = Dma(Op.LOAD, Mem.VU_P, 0, 0x3000, 0, 1, 1, 0)
    p._trace(command)
    p.line("E", 0, 0, 3)
    p.push_words(command.words())
    p.wait()
    p.read(8, 0x33)
    p.reset(idle=True)
    p.wait()
    p.read(8, 1)
    p.read(12, 0)
    p.cover("G12.live_error")
    for op in (Op.GEMM, Op.LINEAR, Op.ATTN, Op.ADD, Op.LN, Op.GELU):
        simple_vu(p, 64)
        p.tensor(2, [row(-9)] * 64)
        p.weights(0, [row(1)] * 64)
        p.vu_config([(64, 0)] * 64)
        if op == Op.GEMM:
            p.sa_inputs([[5] * 32] * 16, [[-4] * 16] * 32, [(0, 1, 0)] * 16)
            cmd = Gemm(16, 32, 16)
        else:
            cmd = Vector(op, 64, src_b=1, src_c=2, dst=3, shift=3, gelu_b=80, gelu_k=7092)
        p.push(cmd)
        p.push_words((0, 0, 0, 0, 0))
        p.line("S", p.rng.randrange(1, min(100, latency(cmd, p.arr, p.arr) - 20)))
        p.reset(idle=False)
        p.wait()
        p.cover(f"G12.live_compute.{int(op)}", "G12.live_fence")
    simple_vu(p)
    p.push(Vector(Op.ADD, 1, src_b=1, dst=3))
    p.wait()
    p.store(Mem.VU_T, 3 * 64, 1)
    p.cover("G12.recovery")


def test_soak(p):
    """T13: Mix seeded DMA/compute commands with explicit dependency barriers."""
    simple_vu(p, 16)
    p.tensor(2, [row(-i, 12, 95) for i in range(16)])
    p.weights(0, [row(1)] * 64)
    p.vu_config([(64, 0)] * 64)
    p.sa_inputs([[2] * 16] * 16, [[3] * 16] * 16, [(0, 1, 1)] * 16)
    p.line("Y", 1)
    load_address = p.reserve(64)
    store_address = p.reserve(64)
    p.seed_bytes(load_address, bytes(range(64)))
    p.seed_bytes(store_address, bytes(64))
    commands = {
        Op.FENCE: Op.FENCE,
        Op.LOAD: Dma(Op.LOAD, Mem.VU_T, 15 * 64, load_address, 0, 1, 1, 0),
        Op.STORE: Dma(Op.STORE, Mem.VU_T, 64, store_address, 0, 1, 1, 0),
        Op.GEMM: Gemm(16, 16, 16),
        **{op: Vector(op, 16, src_b=1, src_c=2, dst=4, shift=6, gelu_b=80, gelu_k=7092)
           for op in (Op.LINEAR, Op.ATTN, Op.ADD, Op.LN, Op.GELU)},
    }
    pairs = [(first, second) for first in Op for second in Op]
    p.rng.shuffle(pairs)
    for first, second in pairs:
        p.push(commands[first])
        p.push(commands[second])
        p.wait()
        if Op.STORE in (first, second):
            p.compare(range(store_address, store_address + 64))

    for _ in range(160):
        op = Op(p.rng.randrange(9))
        if op == Op.FENCE:
            p.fence()
        elif op == Op.LOAD:
            payload = bytes(p.rng.randrange(256) for _ in range(64))
            p.load(Mem.VU_T, 15 * 64, [payload], offset=p.rng.randrange(8))
            p.fence()
            p.store(Mem.VU_T, 15 * 64, 1, offset=p.rng.randrange(8))
        elif op == Op.STORE:
            p.store(Mem.VU_T, p.rng.randrange(3) * 64, p.rng.choice((1, 7, 8, 16)))
        elif op == Op.GEMM:
            m, k, n = [p.rng.choice((1, 7, 8, 15, 16)) for _ in range(3)]
            p.push(Gemm(m, k, n))
            p.fence()
            p.sa_result(m, n)
        else:
            s = p.rng.choice((1, 2, 7, 8, 9, 15, 16))
            p.push(Vector(op, s, src_b=1, src_c=2, dst=4, shift=6,
                          causal=bool(p.rng.randrange(2)), gelu_b=80, gelu_k=7092))
            p.fence()
            p.store(Mem.VU_T, 4 * 64, s)
    p.line("Y", 0)


TESTS = {
    "T01": test_registers, "T02": test_host, "T03": test_queues, "T04": test_reject,
    "T05": test_dma, "T06": test_errors, "T07": test_concurrent, "T08": test_sa,
    "T09": test_linear, "T10": test_attention, "T11": test_elementwise,
    "T12": test_reset, "T13": test_soak,
}
TEST_IDS = tuple(TESTS) + ("T14", "T15")
DIRECTED = frozenset(("T01", "T14", "T15"))


def generate(test, arr, seed, path, cache):
    """Publish only fully generated vector files using an atomic replace."""
    from demos import mnist, transformer

    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    try:
        with temporary.open("w", encoding="ascii") as stream:
            program = Program(stream, test, arr, seed)
            if test == "T14":
                mnist(program, cache)
            elif test == "T15":
                transformer(program)
            else:
                TESTS[test](program)
            program.wait()
            program.line("F")
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)


def main():
    """Generate one suite member from explicit replay parameters."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--test", choices=TEST_IDS, required=True)
    parser.add_argument("--cfg", choices=("arr8", "arr16"), required=True)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--cache", type=Path, required=True)
    args = parser.parse_args()
    generate(args.test, int(args.cfg[3:]), args.seed, args.out, args.cache)


if __name__ == "__main__":
    main()
