"""Purpose: Model the NPU-SPEC 1.0 command encodings, records and exact arithmetic.
Ports/Parameters: ARR and PAR are 8 or 16. A command is five unsigned 32-bit
words. A memory record is an immutable little-endian byte string.
Operation: Execute serially in an order consistent with FENCE. Report compute
T independently of DUT events. No values are assumed for undefined records.
"""

from collections import deque
from dataclasses import dataclass
from enum import IntEnum
from math import isqrt
from typing import MutableMapping, Sequence


class Op(IntEnum):
    """Command opcodes from section 6.1."""

    FENCE = 0
    LOAD = 1
    STORE = 2
    GEMM = 3
    LINEAR = 4
    ATTN = 5
    ADD = 6
    LN = 7
    GELU = 8


class Mem(IntEnum):
    """Memory codes from section 5."""

    SA_A = 0
    SA_W = 1
    SA_P = 2
    SA_Y = 3
    VU_T = 4
    VU_W = 5
    VU_P = 6
    VU_ST = 7


LOAD_MEM = frozenset((Mem.SA_A, Mem.SA_W, Mem.SA_P, Mem.VU_T, Mem.VU_W, Mem.VU_P))
STORE_MEM = frozenset((Mem.SA_Y, Mem.VU_T, Mem.VU_ST))

EXP_LUT = (
    32768, 32066, 31379, 30706, 30048, 29405, 28774, 28158,
    27554, 26964, 26386, 25821, 25268, 24726, 24196, 23678,
    23170, 22674, 22188, 21713, 21247, 20792, 20347, 19911,
    19484, 19066, 18658, 18258, 17867, 17484, 17109, 16743,
)


def field(word: int, low: int, width: int) -> int:
    """Extract an unsigned command field."""
    return (word >> low) & ((1 << width) - 1)


def signed(value: int, width: int) -> int:
    """Wrap to a signed two's complement word."""
    sign = 1 << (width - 1)
    return (value & (2 * sign - 1)) - 2 * (value & sign)


def rne(value: int, shift: int) -> int:
    """Reduce precision with exact, symmetric ties-to-even rounding."""
    unit = 1 << shift
    quotient, remainder = divmod(value, unit)
    return quotient + int(2 * remainder > unit or
                          (2 * remainder == unit and quotient % 2 == 1))


def saturate(value: int, width: int) -> int:
    """Clip to the inclusive signed range of width bits."""
    limit = 1 << (width - 1)
    return min(max(value, -limit), limit - 1)


def ceil_div(value: int, divisor: int) -> int:
    """Count tiles of a positive divisor, including a partial final tile."""
    return (value + divisor - 1) // divisor


def exp_weight(delta: int) -> int:
    """Evaluate NUM-036/037 using the specified cutoff and LUT."""
    if delta < 0:
        raise ValueError("negative attention delta")
    integer, fraction = divmod(delta, 32)
    return 0 if integer >= 17 else rne(EXP_LUT[fraction], integer)


@dataclass(frozen=True)
class Dma:
    """Decoded LOAD or STORE with geometry in bytes and records."""

    op: Op
    memory: Mem
    record: int
    address: int
    ext_stride: int
    records: int
    rows: int
    int_stride: int

    def words(self) -> tuple[int, ...]:
        """Encode the geometry into section 6.1 command words."""
        return (int(self.op) | (int(self.memory) << 4) | (self.record << 16),
                self.address, self.ext_stride, self.records | (self.rows << 16),
                self.int_stride)

    def row(self, index: int) -> tuple[int, int]:
        """Return the external byte address and internal first record."""
        return self.address + index * self.ext_stride, self.record + index * self.int_stride


@dataclass(frozen=True)
class Burst:
    """One aligned INCR burst and the effective byte mask of each beat."""

    address: int
    masks: tuple[int, ...]

    @property
    def beats(self) -> int:
        """Count the AXI beats including partially used beats."""
        return len(self.masks)


def bursts(address: int, length: int):
    """Yield the exact DMA-004 split for a nonempty row."""
    end = address + length
    cursor = address & ~7
    while cursor < end:
        count = min(16, ceil_div(end - cursor, 8), (4096 - cursor % 4096) // 8)
        masks = []
        for index in range(count):
            beat = cursor + index * 8
            # Only this intersection is allowed to change the destination.
            start_lane = max(address - beat, 0)
            end_lane = min(end - beat, 8)
            masks.append(((1 << end_lane) - 1) ^ ((1 << start_lane) - 1))
        yield Burst(cursor, tuple(masks))
        cursor += count * 8


@dataclass(frozen=True)
class Gemm:
    """Decoded GEMM dimensions and signed output controls."""

    m: int
    k: int
    n: int
    zero_point: int = 0
    act_min: int = -128
    act_max: int = 127

    def words(self) -> tuple[int, ...]:
        """Encode signed controls modulo their field width."""
        return (int(Op.GEMM), self.m | (self.k << 16),
                self.n | ((self.zero_point & 255) << 16),
                (self.act_min & 255) | ((self.act_max & 255) << 8), 0)


@dataclass(frozen=True)
class Vector:
    """Decoded VU parameters. Unused command fields have no effect."""

    op: Op
    s: int
    src_a: int = 0
    src_b: int = 0
    src_c: int = 0
    dst: int = 1
    wsel: int = 0
    kb: int = 1
    psel: int = 0
    shift: int = 0
    mult: int = 1
    mult_b: int = 1
    causal: bool = False
    gelu_b: int = 0
    gelu_k: int = 0

    def words(self) -> tuple[int, ...]:
        """Encode fields in the same layout for all VU operations."""
        return (
            int(self.op) | (self.s << 4) | (int(self.causal) << 11) |
            (self.src_a << 12) | (self.src_b << 16) | (self.src_c << 20) |
            (self.dst << 24) | (self.wsel << 28),
            self.kb | (self.psel << 4) | (self.shift << 8) | (self.mult << 16),
            self.mult_b | (self.gelu_b << 16), self.gelu_k, 0,
        )


Command = Op | Dma | Gemm | Vector


def decode(words: Sequence[int]) -> Command:
    """Decode a snapshot of CMD0–CMD4; reject reserved opcodes."""
    if len(words) != 5 or any(not 0 <= word < 2**32 for word in words):
        raise ValueError("expected five unsigned 32-bit words")
    c0, c1, c2, c3, c4 = words
    op = Op(field(c0, 0, 4))
    if op == Op.FENCE:
        return op
    if op in (Op.LOAD, Op.STORE):
        return Dma(op, Mem(field(c0, 4, 3)), field(c0, 16, 16), c1, c2,
                   field(c3, 0, 16), field(c3, 16, 16), field(c4, 0, 16))
    if op == Op.GEMM:
        return Gemm(field(c1, 0, 16), field(c1, 16, 16), field(c2, 0, 16),
                    signed(field(c2, 16, 8), 8), signed(field(c3, 0, 8), 8),
                    signed(field(c3, 8, 8), 8))
    return Vector(op, field(c0, 4, 7), field(c0, 12, 4), field(c0, 16, 4),
                  field(c0, 20, 4), field(c0, 24, 4), field(c0, 28, 4),
                  field(c1, 0, 3), field(c1, 4, 4), field(c1, 8, 6),
                  field(c1, 16, 16), field(c2, 0, 16), bool(field(c0, 11, 1)),
                  field(c2, 16, 10), field(c3, 0, 20))


def layout(memory: Mem, arr: int) -> tuple[int, int]:
    """Return bytes per record and record count, respectively."""
    return {
        Mem.SA_A: (arr, 64 * (784 // arr)),
        Mem.SA_W: (arr, 784 * (64 // arr)),
        Mem.SA_P: (16, 64),
        Mem.SA_Y: (arr, 64 * (64 // arr)),
        Mem.VU_T: (64, 1024),
        Mem.VU_W: (64, 1024),
        Mem.VU_P: (8, 1024),
        Mem.VU_ST: (8, 64),
    }[memory]


def invalid(command: Command, arr: int) -> bool:
    """Apply ERR-003 through ERR-007 to decoded field values."""
    if isinstance(command, Dma):
        width, count = layout(command.memory, arr)
        allowed = LOAD_MEM if command.op == Op.LOAD else STORE_MEM
        address, record = command.row(command.rows - 1)
        return (command.memory not in allowed or command.records == 0 or command.rows == 0
                or record + command.records > count or address + command.records * width > 2**32)
    if isinstance(command, Gemm):
        return not (1 <= command.m <= 64 and 1 <= command.k <= 784 and 1 <= command.n <= 64)
    if isinstance(command, Vector):
        if not 1 <= command.s <= 64:
            return True
        if command.op == Op.LINEAR:
            return not (1 <= command.kb <= 4 and command.src_a + command.kb <= 16
                        and command.wsel + command.kb <= 16)
        if command.op == Op.ATTN:
            return command.dst in (command.src_b, command.src_c)
    return False


def rejection(words: Sequence[int], arr: int, *, err: bool, dma: int, compute: int) -> int:
    """Predict the pre-edge PUSH rejection reason from queue occupancy."""
    if err:
        return 1
    try:
        command = decode(words)
    except ValueError:
        return 2
    if invalid(command, arr):
        return 2
    if command == Op.FENCE:
        return 3 if max(dma, compute) == 16 else 0
    level = dma if isinstance(command, Dma) else compute
    return 3 if level == 16 else 0


def latency(command: Gemm | Vector, arr: int, par: int) -> int:
    """Compute the §8.3 T value, excluding two busy bookkeeping cycles."""
    if isinstance(command, Gemm):
        kt, nt = ceil_div(command.k, arr), ceil_div(command.n, arr)
        rows = (min(16, command.m - start) for start in range(0, command.m, 16))
        return arr + 1 + sum(nt * (kt * (1 + r + 2 * arr) + r + 3) for r in rows)
    if command.op == Op.LINEAR:
        return command.s * (command.kb * (1 + 64 // par) + 2)
    if command.op == Op.ATTN:
        return sum(40 + 4 * ceil_div(row + 1 if command.causal else command.s, par)
                   for row in range(command.s))
    return command.s * {Op.ADD: 3, Op.LN: 62, Op.GELU: 4}[command.op]


def pack_i8(values: Sequence[int]) -> bytes:
    """Encode two's complement lanes without changing lane order."""
    return bytes(int(value) & 255 for value in values)


def unpack_i8(data: bytes) -> list[int]:
    """Decode each lane as a separate signed INT8."""
    return [signed(value, 8) for value in data]


def sa_parameters(bias: int, mult: int, shift: int) -> bytes:
    """Encode one SA_P record; initialize ignored bytes to zero."""
    return (bias.to_bytes(4, "little", signed=True) + mult.to_bytes(4, "little")
            + bytes([shift]) + bytes(7))


def vu_parameters(gamma: int, bias: int) -> bytes:
    """Encode one VU_P record; initialize ignored bytes to zero."""
    return gamma.to_bytes(2, "little", signed=True) + bytes(2) + bias.to_bytes(4, "little", signed=True)


def gemm(a, weights, parameters, zero_point: int, low: int, high: int):
    """Apply NUM-010 through NUM-012 to the logical, already cropped matrices."""
    columns = list(zip(*weights))
    result = []
    for row in a:
        output = []
        for column, (bias, mult, shift) in zip(columns, parameters, strict=True):
            acc = signed(sum(x * y for x, y in zip(row, column, strict=True)), 32)
            scaled = rne((acc + bias) * mult, shift) + zero_point
            output.append(min(max(saturate(scaled, 8), low), high))
        result.append(output)
    return result


def attention(q, k, v, *, par: int, causal: bool, mult: int, shift: int):
    """Execute ordered ATTN tiles and return result rows and (m,l) records."""
    result = []
    stats = []
    for row, query in enumerate(q):
        m, total = -32768, 0
        accum = [0] * 64
        valid = row + 1 if causal else len(q)
        for first in range(0, valid, par):
            last = min(first + par, valid)
            scores = [saturate(rne(sum(a * b for a, b in zip(query, key, strict=True))
                                   * mult, shift), 16) for key in k[first:last]]
            maximum = max(m, max(scores))
            rescale = exp_weight(maximum - m)
            exp = [exp_weight(maximum - score) for score in scores]
            total = rne(total * rescale, 15) + sum(exp)
            values = list(zip(*v[first:last]))
            accum = [rne(old * rescale, 15) + sum(weight * lane for weight, lane in zip(exp, column, strict=True))
                     for old, column in zip(accum, values, strict=True)]
            m = maximum
        reciprocal = (1 << 36) // total
        result.append([saturate(rne(value * reciprocal, 36), 8) for value in accum])
        stats.append((m, total))
    return result, stats


def layer_norm(row, parameters, shift: int):
    """Apply exact LN, including the specified zero-variance reciprocal."""
    total = sum(row)
    centered = [64 * value - total for value in row]
    root = isqrt(256 * sum(value * value for value in centered))
    reciprocal = (1 << 36) // root if root else 0
    return [saturate(rne(rne(value * reciprocal, 19) * gamma + bias, shift), 8)
            for value, (gamma, bias) in zip(centered, parameters, strict=True)]


def gelu(value: int, b: int, k: int, mult: int, shift: int) -> int:
    """Evaluate the signed polynomial over the complete INT8 domain."""
    polynomial = k - (b - min(abs(value), b)) ** 2
    sign = int(value > 0) - int(value < 0)
    return saturate(rne(value * (k + sign * polynomial) * mult, shift), 8)


class Model:
    """Maintain architectural records for defined serialized command sequences."""

    def __init__(self, arr: int, par: int):
        if arr not in (8, 16) or par not in (8, 16):
            raise ValueError("ARR and PAR must be 8 or 16")
        self.arr = arr
        self.par = par
        self.records: dict[tuple[Mem, int], bytes] = {}

    def reset(self, *, idle: bool):
        """Forget undefined records after a busy reset (RST-003/004)."""
        if not idle:
            self.records.clear()

    def execute(self, words: Sequence[int], external: MutableMapping[int, int]) -> None:
        """Execute a valid command, with external memory addressed by byte."""
        command = decode(words)
        if invalid(command, self.arr):
            raise ValueError("invalid command")
        if isinstance(command, Dma):
            self._dma(command, external)
        elif isinstance(command, Gemm):
            self._gemm(command)
        elif isinstance(command, Vector):
            self._vector(command)

    def _dma(self, command: Dma, external: MutableMapping[int, int]) -> None:
        """Apply row order without relying on burst padding."""
        width, _ = layout(command.memory, self.arr)
        for row in range(command.rows):
            address, record = command.row(row)
            for index in range(command.records):
                key = (command.memory, record + index)
                start = address + index * width
                if command.op == Op.LOAD:
                    self.records[key] = bytes(external[byte] for byte in range(start, start + width))
                else:
                    external.update(enumerate(self.records[key], start))

    def _gemm(self, command: Gemm) -> None:
        """Read only the required elements, then write complete Y records."""
        arr = self.arr
        a = [[signed(self.records[Mem.SA_A, m * (784 // arr) + k // arr][k % arr], 8)
              for k in range(command.k)] for m in range(command.m)]
        w = [[signed(self.records[Mem.SA_W, k * (64 // arr) + n // arr][n % arr], 8)
              for n in range(command.n)] for k in range(command.k)]
        records = [self.records[Mem.SA_P, n] for n in range(command.n)]
        params = [(int.from_bytes(p[:4], "little", signed=True),
                   int.from_bytes(p[4:8], "little") & 0x7FFFFFFF, p[8] & 63) for p in records]
        output = gemm(a, w, params, command.zero_point, command.act_min, command.act_max)
        for row, lanes in enumerate(output):
            packed = pack_i8(lanes).ljust(ceil_div(command.n, arr) * arr, b"\0")
            for offset in range(0, len(packed), arr):
                self.records[Mem.SA_Y, row * (64 // arr) + offset // arr] = packed[offset:offset + arr]

    def _tensor(self, slot: int, rows: int):
        """Snapshot a tensor prefix so legal aliases cannot change inputs."""
        return [unpack_i8(self.records[Mem.VU_T, slot * 64 + row]) for row in range(rows)]

    def _parameters(self, slot: int):
        """Decode parameters without consulting ignored bytes."""
        records = [self.records[Mem.VU_P, slot * 64 + lane] for lane in range(64)]
        return [(int.from_bytes(p[:2], "little", signed=True),
                 int.from_bytes(p[4:8], "little", signed=True)) for p in records]

    def _linear(self, command: Vector, a):
        """Combine corresponding source and weight chunks using column-major weights."""
        rows = a
        for j in range(1, command.kb):
            rows = [base + extra for base, extra in
                    zip(rows, self._tensor(command.src_a + j, command.s), strict=True)]
        columns = []
        for lane in range(64):
            data = b"".join(self.records[Mem.VU_W, (command.wsel + j) * 64 + lane]
                            for j in range(command.kb))
            columns.append(unpack_i8(data))
        params = self._parameters(command.psel)
        return [[saturate(rne((bias + sum(x * w for x, w in zip(row, column, strict=True)))
                              * command.mult, command.shift), 8)
                 for (_, bias), column in zip(params, columns, strict=True)] for row in rows]

    def _vector(self, command: Vector) -> None:
        """Dispatch each VU operation and preserve records beyond destination S."""
        a = self._tensor(command.src_a, command.s)
        if command.op == Op.LINEAR:
            result = self._linear(command, a)
        elif command.op == Op.ATTN:
            b = self._tensor(command.src_b, command.s)
            c = self._tensor(command.src_c, command.s)
            result, stats = attention(a, b, c, par=self.par, causal=command.causal,
                                      mult=command.mult, shift=command.shift)
            for row, (maximum, total) in enumerate(stats):
                self.records[Mem.VU_ST, row] = (maximum.to_bytes(2, "little", signed=True)
                                               + bytes(2) + total.to_bytes(4, "little"))
        elif command.op == Op.ADD:
            b = self._tensor(command.src_b, command.s)
            result = [[saturate(rne(x * command.mult + y * command.mult_b, command.shift), 8)
                       for x, y in zip(row, other, strict=True)]
                      for row, other in zip(a, b, strict=True)]
        elif command.op == Op.LN:
            params = self._parameters(command.psel)
            result = [layer_norm(row, params, command.shift) for row in a]
        else:
            result = [[gelu(x, command.gelu_b, command.gelu_k, command.mult, command.shift)
                       for x in row] for row in a]
        for row, output in enumerate(result):
            self.records[Mem.VU_T, command.dst * 64 + row] = pack_i8(output)

@dataclass(frozen=True)
class BusError:
    """First bad response and address of the AXI burst that just terminated."""

    response: int
    address: int
    write: bool


@dataclass(frozen=True)
class Sample:
    """Port-observable state sampled at the rising edge that ends cycle c."""

    cycle: int
    cu_busy: bool
    dma_busy: bool
    dma_level: int
    compute_level: int
    done: int
    status: int
    err_addr: int
    last_reject: int
    push_response: int | None
    compute_issued: bool
    dma_issued: bool
    fence_retired: bool


class ControlModel:
    """Architectural timing oracle for accepted transactions, SPEC §§6, 8 and 9.

    Feed the final busy cycle of an observed successful DMA to dma_done.
    Feed a failed burst's terminal handshake to fault. The model predicts
    compute and FENCE cycles independently of DUT outputs and DMA latency.
    """

    def __init__(self, arr: int, par: int):
        if arr not in (8, 16) or par not in (8, 16):
            raise ValueError("ARR and PAR must be 8 or 16")
        self.arr = arr
        self.par = par
        self.cycle = 0
        self.reset()

    def reset(self):
        """Reset architectural queue and command-retirement state."""
        self.dma_queue: deque[Dma | Op] = deque()
        self.compute_queue: deque[Gemm | Vector | Op] = deque()
        self.dma_active = False
        self.compute_left = 0
        self.done = 0
        self.reject = 0
        self.error: BusError | None = None

    def step(self, *, push: Sequence[int] | None = None, dma_done=False,
             fault: BusError | None = None, clear=False) -> Sample:
        """Return c's pre-update sample, then apply the events of edge c."""
        dma_head = self.dma_queue[0] if self.dma_queue else None
        compute_head = self.compute_queue[0] if self.compute_queue else None
        can_fence = (dma_head == Op.FENCE and compute_head == Op.FENCE
                     and not self.dma_active and not self.compute_left)
        dma_issue = not self.dma_active and isinstance(dma_head, Dma)
        compute_issue = not self.compute_left and isinstance(compute_head, (Gemm, Vector))
        cu_busy = bool(self.compute_left or compute_issue)
        dma_busy = bool(self.dma_active or dma_issue)

        if (dma_done or fault is not None) and not dma_busy:
            raise ValueError("DMA terminal event without an executing command")
        if dma_done and fault is not None:
            raise ValueError("one DMA cannot complete and fail at the same edge")

        # Admission checks use the levels before any same-edge issue or retirement.
        reason = 0
        push_response = None
        if push is not None:
            reason = rejection(push, self.arr, err=self.error is not None,
                               dma=len(self.dma_queue), compute=len(self.compute_queue))
            if fault is not None and self.error is None and reason:
                raise ValueError("unspecified ERR-014 precedence against an otherwise rejected PUSH")
            push_response = 2 if reason else 0

        idle = not (cu_busy or dma_busy or self.dma_queue or self.compute_queue)
        status = int(idle) | int(cu_busy) << 2 | int(dma_busy) << 3
        if self.error is not None:
            status |= 2 | self.error.response << 4 | int(self.error.write) << 6
        sample = Sample(self.cycle, cu_busy, dma_busy, len(self.dma_queue), len(self.compute_queue),
                        self.done, status, self.error.address if self.error else 0,
                        self.reject, push_response, compute_issue, dma_issue, can_fence)

        # A simultaneous error cancels queued work after any compute issue at c.
        if can_fence:
            self.dma_queue.popleft()
            self.compute_queue.popleft()
        if dma_issue:
            self.dma_queue.popleft()
            self.dma_active = True
        if compute_issue:
            self.compute_queue.popleft()
            self.compute_left = latency(compute_head, self.arr, self.par) + 2
        if cu_busy:
            self.compute_left -= 1
        compute_done = cu_busy and self.compute_left == 0
        self.done = (self.done + int(can_fence) + int(dma_done) + int(compute_done)) & 0xFFFFFFFF

        # The destination command of an otherwise admissible edge-e PUSH is discarded.
        if fault is not None:
            self.error = fault
            self.dma_queue.clear()
            self.compute_queue.clear()
            self.dma_active = False
        else:
            if dma_done:
                self.dma_active = False
            if clear:
                self.error = None
            if push is not None:
                if reason:
                    self.reject = reason
                else:
                    command = decode(push)
                    if command == Op.FENCE or isinstance(command, Dma):
                        self.dma_queue.append(command)
                    if command == Op.FENCE or isinstance(command, (Gemm, Vector)):
                        self.compute_queue.append(command)
        self.cycle += 1
        return sample
