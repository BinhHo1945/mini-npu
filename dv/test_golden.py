"""Purpose: Qualify the model with Appendix A and independent exact oracles.
Ports/Parameters: pytest selects both ARR/PAR configurations and corner values.
Operation: Exercise packing, rejection, DMA, rounding and each compute opcode.
Test cases: examples A.1–A.8, bounds, alias, mask, overlap, throughput formulas and ERR-014 admission.
"""

from fractions import Fraction

import numpy as np
import pytest

from golden import (Dma, Gemm, Mem, Model, Op, Vector, attention, bursts, decode,
                    exp_weight, gelu, gemm, latency, layer_norm, pack_i8, rejection,
                    rne, sa_parameters, signed, unpack_i8, vu_parameters)


def lane(value):
    """Create a sparse 64-element row with one nonzero lane."""
    return [value] + [0] * 63


@pytest.mark.parametrize("value", range(-257, 258))
def test_rne_fraction(value):
    """Cross-check signed ties with the independent exact rational oracle."""
    for shift in (0, 1, 2, 3, 7, 15, 63):
        assert rne(value, shift) == round(Fraction(value, 1 << shift))
    assert signed(0x80000000, 32) == -(1 << 31)
    assert signed(0x1FFFFFFFF, 32) == -1


def test_a1():
    """Check the literal words, output, timing and a NumPy dot product."""
    cmd = Gemm(8, 8, 8)
    assert cmd.words()[:4] == (3, 0x00080008, 8, 0x00007F80)
    assert latency(cmd, 8, 8) == 45
    assert latency(cmd, 16, 16) == 69
    a, w = [[1] * 8] * 8, [[2] * 8] * 8
    dot = np.array(a, dtype=np.int64) @ np.array(w, dtype=np.int64)
    assert dot.tolist() == [[16] * 8] * 8
    assert gemm(a, w, [(0, 1, 1)] * 8, 0, -128, 127) == [[8] * 8] * 8


@pytest.mark.parametrize("arr", [8, 16])
def test_gemm_records(arr):
    """Mask unused storage, sign-extend parameters and preserve guard records."""
    model = Model(arr, arr)
    model.records[Mem.SA_A, 0] = pack_i8([-2] + [127] * (arr - 1))
    model.records[Mem.SA_W, 0] = pack_i8([3, 1] + [-128] * (arr - 2))
    model.records[Mem.SA_P, 0] = sa_parameters(1, 0x80000001, 0xC1)
    model.records[Mem.SA_P, 1] = sa_parameters(-3, 2, 0)
    model.records[Mem.SA_Y, 1] = bytes([0x55] * arr)
    model.execute(Gemm(1, 1, 2).words(), {})
    assert model.records[Mem.SA_Y, 0] == pack_i8([-2, -10] + [0] * (arr - 2))
    assert model.records[Mem.SA_Y, 1] == bytes([0x55] * arr)
    model.execute(Gemm(1, 1, 2, 127, 9, -17).words(), {})
    assert model.records[Mem.SA_Y, 0][:2] == pack_i8([-17, -17])
    model.reset(idle=True)
    assert (Mem.SA_Y, 0) in model.records
    model.reset(idle=False)
    assert not model.records


@pytest.mark.parametrize("par,expected_t", [(8, 11), (16, 7)])
def test_a2(par, expected_t):
    """Use actual VU records and an in-place LINEAR with ignored bytes."""
    model = Model(par, par)
    model.records[Mem.VU_T, 0] = bytes([1] * 64)
    model.records[Mem.VU_T, 1] = bytes([0x55] * 64)
    for n in range(64):
        model.records[Mem.VU_W, n] = bytes([int(n == 0)] * 64)
        model.records[Mem.VU_P, n] = vu_parameters(-1, 36 if n == 0 else 0)
    cmd = Vector(Op.LINEAR, 1, dst=0, shift=1)
    assert decode(cmd.words()) == cmd
    assert latency(cmd, par, par) == expected_t
    model.execute(cmd.words(), {})
    assert model.records[Mem.VU_T, 0] == bytes(lane(50))
    assert model.records[Mem.VU_T, 1] == bytes([0x55] * 64)


def test_a3_a4_a5():
    """Check online rescaling, causal partial tiles and the fraction lookup."""
    q = [lane(1)] * 16
    k = [lane(3)] * 8 + [lane(5)] * 8
    v = [lane(10)] * 8 + [lane(30)] * 8
    result, stats = attention(q, k, v, par=8, causal=False, mult=32, shift=0)
    assert result == [lane(26)] * 16
    assert stats == [(160, 327680)] * 16
    assert latency(Vector(Op.ATTN, 16), 8, 8) == 768
    result, stats = attention(q, k, v, par=8, causal=True, mult=32, shift=0)
    assert [row[0] for row in result] == [10] * 8 + [17, 20, 22, 23, 24, 25, 26, 26]
    assert stats[8] == (160, 98304)
    assert latency(Vector(Op.ATTN, 16, causal=True), 8, 8) == 736
    result, stats = attention(q[:2], [lane(0), lane(1)], [lane(100), lane(0)],
                              par=8, causal=False, mult=16, shift=0)
    assert result == [lane(41)] * 2
    assert stats == [(16, 55938)] * 2


@pytest.mark.parametrize("par", [8, 16])
def test_stats_and_exp(par):
    """Observe every exponential offset through stats using a two-key row."""
    previous = 32768
    for delta in range(545):
        current = exp_weight(delta)
        assert 0 <= current <= previous
        _, stats = attention([lane(1)] * 2, [lane(-1), lane(0)], [lane(0)] * 2,
                             par=par, causal=False, mult=delta, shift=0)
        assert stats == [(0, 32768 + current)] * 2
        previous = current
    assert exp_weight(16) == 23170
    assert exp_weight(32) == 16384
    assert exp_weight(65535) == 0


def test_a6_a7_a8():
    """Check LN normalization, GELU asymmetry and ADD signed ties."""
    assert layer_norm([10] * 32 + [-10] * 32, [(64, 0)] * 64, 10) == [64] * 32 + [-64] * 32
    assert layer_norm([55] * 64, [(-32768, 3)] * 64, 1) == [2] * 64
    assert [gelu(x, 80, 7092, 37, 19) for x in (32, -32, 0)] == [27, -5, 0]
    for value in range(-128, 128):
        adjustment = 7092 - max(80 - abs(value), 0) ** 2
        product = value * (7092 + np.sign(value).item() * adjustment) * 37
        assert gelu(value, 80, 7092, 37, 19) == min(127, max(-128, round(Fraction(product, 2**19))))
    model = Model(8, 8)
    model.records[Mem.VU_T, 0] = pack_i8([5, -3, 100] + [0] * 61)
    model.records[Mem.VU_T, 64] = pack_i8([2, -2, 100] + [0] * 61)
    model.execute(Vector(Op.ADD, 1, src_b=1, dst=1, shift=1).words(), {})
    assert unpack_i8(model.records[Mem.VU_T, 64])[:3] == [4, -2, 100]


@pytest.mark.parametrize("offset", range(8))
@pytest.mark.parametrize("length", [8, 16, 64, 120, 128, 136, 776, 784, 4096])
def test_burst_partition(offset, length):
    """Rebuild the selected byte addresses independently of model masks."""
    address = 0x1FF8 + offset
    observed = []
    for burst in bursts(address, length):
        assert burst.address % 8 == 0
        assert 1 <= burst.beats <= 16
        assert burst.address // 4096 == (burst.address + 8 * burst.beats - 1) // 4096
        for beat, mask in enumerate(burst.masks):
            observed.extend(burst.address + 8 * beat + lane
                            for lane in range(8) if mask >> lane & 1)
    assert observed == list(range(address, address + length))


def test_dma_overlap_and_bounds():
    """Exercise later-row-wins, untouched bytes, full queues and priority."""
    model = Model(8, 8)
    external = dict(enumerate(bytes(range(128))))
    load = Dma(Op.LOAD, Mem.VU_T, 0, 0, 64, 1, 2, 0)
    store = Dma(Op.STORE, Mem.VU_T, 0, 1025, 1, 1, 1, 0)
    assert decode(load.words()) == load
    model.execute(load.words(), external)
    model.execute(store.words(), external)
    assert bytes(external[addr] for addr in range(1025, 1089)) == bytes(range(64, 128))
    assert 1024 not in external and 1089 not in external
    assert [(b.address, b.masks) for b in bursts(0x1FFD, 16)] == [(0x1FF8, (0xE0,)), (0x2000, (0xFF, 0x1F))]
    assert rejection(load.words(), 8, err=False, dma=16, compute=0) == 3
    assert rejection((15, 0, 0, 0, 0), 8, err=False, dma=16, compute=16) == 2
    assert rejection((15, 0, 0, 0, 0), 8, err=True, dma=16, compute=16) == 1
    for addr, code in [(2**32 - 64, 0), (2**32 - 63, 2)]:
        cmd = Dma(Op.LOAD, Mem.VU_T, 1023, addr, 0, 1, 1, 0)
        assert rejection(cmd.words(), 8, err=False, dma=0, compute=0) == code


def test_demo_timing():
    """Check independently published workload T totals for arr8."""
    assert latency(Gemm(64, 784, 64), 8, 8) == 104105
    assert latency(Gemm(64, 64, 10), 8, 8) == 2273
    recipe = [Vector(op, 64) for op in [Op.LN] * 2 + [Op.LINEAR] * 8 + [Op.ATTN] + [Op.ADD] * 2 + [Op.GELU] * 4]
    recipe.append(Vector(Op.LINEAR, 64, kb=4))
    assert sum(latency(cmd, 8, 8) for cmd in recipe) == 22016

def test_control_a1_sampled_edges():
    """Check all rows of the §8.3 worked cycle sequence at sampled edges."""
    from golden import ControlModel

    model = ControlModel(8, 8)
    s0 = model.step(push=Gemm(8, 8, 8).words())
    assert not s0.cu_busy and s0.status == 1 and s0.push_response == 0
    s1 = model.step()
    assert s1.compute_level == 1 and s1.cu_busy and s1.compute_issued
    for cycle in range(2, 48):
        sample = model.step()
        assert sample.cycle == cycle and sample.cu_busy and sample.done == 0
        assert not sample.compute_issued and sample.compute_level == 0
    s48 = model.step()
    assert s48.cycle == 48 and s48.done == 1 and s48.status == 1


def test_control_fence_and_parallel_retire():
    """Finish both engines at one edge, then retire a queued barrier exactly once."""
    from golden import ControlModel

    model = ControlModel(8, 8)
    load = Dma(Op.LOAD, Mem.VU_T, 0, 0, 0, 1, 1, 0)
    model.step(push=load.words())
    assert model.step(push=Vector(Op.ADD, 1).words()).dma_issued
    assert model.step(push=(0, 0, 0, 0, 0)).compute_issued
    model.step(push=Vector(Op.GELU, 1).words())
    for _ in range(2):
        assert model.step().cu_busy
    active = model.step(dma_done=True)
    assert active.cu_busy and active.dma_busy and active.done == 0
    barrier = model.step()
    assert barrier.fence_retired and barrier.done == 2 and barrier.status == 0
    after = model.step()
    assert after.compute_issued and after.done == 3 and not after.dma_busy


def test_control_error_overlap_and_recovery():
    """Discard queued and coincident PUSH while compute issued at e finishes."""
    from golden import BusError, ControlModel

    model = ControlModel(16, 16)
    load = Dma(Op.LOAD, Mem.VU_P, 0, 0x70, 0, 1, 1, 0)
    model.step(push=load.words())
    assert model.step(push=Vector(Op.GELU, 1).words()).dma_issued
    sampled = model.step(push=(0, 0, 0, 0, 0), fault=BusError(3, 0x70, False))
    assert sampled.compute_issued and sampled.push_response == 0 and sampled.status == 12
    pending = model.step(push=(15, 0, 0, 0, 0))
    assert pending.status == 0x36 and pending.err_addr == 0x70 and pending.push_response == 2
    assert pending.compute_level == pending.dma_level == pending.done == 0
    assert model.step(clear=True).last_reject == 1
    assert model.step().status == 4
    assert model.step().status == 4
    assert model.step().status == 4
    assert model.step().done == 1


@pytest.mark.parametrize("arr", [8, 16])
@pytest.mark.parametrize(("dma_full", "compute_full", "target", "reason"), [
    (False, False, "fence", 0),
    (False, False, "invalid", 2),
    (True, False, "dma", 3),
    (False, True, "compute", 3),
    (True, False, "fence", 3),
    (False, True, "fence", 3),
    (True, True, "invalid", 2),
])
def test_control_error_push_uses_pre_edge_admission(arr, dma_full, compute_full, target, reason):
    """Check pre-edge admission, post-edge REJECT and flush, and surviving compute."""
    from golden import BusError, ControlModel

    model = ControlModel(arr, arr)
    transfer = Dma(Op.LOAD, Mem.VU_P, 64, 0x70, 0, 1, 1, 0).words()
    compute = Vector(Op.LN, 64, dst=3).words()
    model.step(push=transfer)
    assert model.step(push=compute).dma_issued
    assert model.step().compute_issued
    for full, words in [(dma_full, transfer), (compute_full, compute)]:
        for _ in range(16 if full else 0):
            assert model.step(push=words).push_response == 0

    push = {"fence": (0, 0, 0, 0, 0), "invalid": (15, 0, 0, 0, 0),
            "dma": transfer, "compute": compute}[target]
    before = model.step(push=push, fault=BusError(3, 0x70, False))
    assert (before.dma_level, before.compute_level) == (16 * dma_full, 16 * compute_full)
    assert before.status == 12 and before.last_reject == before.done == 0
    assert before.push_response == (2 if reason else 0)
    after = model.step()
    assert (after.status, after.err_addr, after.last_reject) == (0x36, 0x70, reason)
    assert after.dma_level == after.compute_level == after.done == 0
    for _ in range(latency(Vector(Op.LN, 64, dst=3), arr, arr) + 2):
        model.step()
    assert model.step().done == 1
    assert model.step(clear=True).last_reject == reason
    assert model.step().status == 1


def test_control_full_at_issue_and_wrap():
    """Reject sampled full level even on a dequeue edge, and qualify modulo DONE."""
    from golden import ControlModel

    model = ControlModel(8, 8)
    command = Vector(Op.ADD, 1).words()
    model.step(push=Vector(Op.LN, 1).words())
    for _ in range(16):
        assert model.step(push=command).push_response == 0
    for _ in range(48):
        model.step()
    boundary = model.step(push=command)
    assert boundary.compute_level == 16 and boundary.compute_issued and boundary.push_response == 2
    assert model.step().compute_level == 15
    model.reset()
    model.done = 0xFFFFFFFF
    model.step(push=(0, 0, 0, 0, 0))
    assert model.step().done == 0xFFFFFFFF
    assert model.step().done == 0
