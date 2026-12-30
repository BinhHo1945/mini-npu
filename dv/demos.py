"""Purpose: Prepare deterministic Appendix B and C demo workloads.
Ports/Parameters: pass a vectors.Program, and a writable cache for MNIST.
Operation: Train in float only for quantization. Compute every acceptance byte
with the integer golden model through the same port-vector program as DV.
"""

import gzip
import struct
from pathlib import Path
from urllib.request import urlopen

import numpy as np

from golden import Dma, Gemm, Mem, Op, Vector, pack_i8, sa_parameters


MNIST_FILES = {
    "train_images": "train-images-idx3-ubyte.gz",
    "train_labels": "train-labels-idx1-ubyte.gz",
    "test_images": "t10k-images-idx3-ubyte.gz",
    "test_labels": "t10k-labels-idx1-ubyte.gz",
}
MNIST_ROOT = "https://storage.googleapis.com/cvdf-datasets/mnist/"


def dataset(cache: Path):
    """Fetch and validate MNIST IDX files before using them for training."""
    cache.mkdir(parents=True, exist_ok=True)
    arrays = {}
    for key, filename in MNIST_FILES.items():
        path = cache / filename
        if not path.is_file():
            print(f"[INFO] Downloading {filename}", flush=True)
            with urlopen(MNIST_ROOT + filename, timeout=20) as response:
                content = response.read(20_000_000)
            # Validate gzip before writing the cache so failed downloads can be retried.
            gzip.decompress(content)
            path.write_bytes(content)
        data = gzip.decompress(path.read_bytes())
        magic, count = struct.unpack_from(">II", data)
        if key.endswith("images"):
            shape = struct.unpack_from(">II", data, 8)
            if magic != 2051 or shape != (28, 28) or len(data) != 16 + count * 784:
                raise ValueError(f"invalid MNIST image file {path}")
            arrays[key] = np.frombuffer(data, dtype=np.uint8, offset=16).reshape(count, 784)
        else:
            if magic != 2049 or len(data) != 8 + count:
                raise ValueError(f"invalid MNIST label file {path}")
            arrays[key] = np.frombuffer(data, dtype=np.uint8, offset=8)
    return arrays


def train_mlp(images, labels, *, seed=62026):
    """Fit a 784-64-10 ReLU network by reproducible minibatch SGD."""
    rng = np.random.default_rng(seed)
    w1 = rng.normal(0, (2 / 784) ** 0.5, (784, 64)).astype(np.float32)
    w2 = rng.normal(0, (2 / 64) ** 0.5, (64, 10)).astype(np.float32)
    b1 = np.zeros(64, dtype=np.float32)
    b2 = np.zeros(10, dtype=np.float32)
    # Use a reproducible training subset to keep vector generation bounded.
    for epoch in range(6):
        permutation = rng.permutation(len(images))[:16000]
        for start in range(0, len(permutation), 128):
            indices = permutation[start:start + 128]
            x = images[indices].astype(np.float32) / 255
            hidden = np.maximum(x @ w1 + b1, 0)
            logits = hidden @ w2 + b2
            stable = np.exp(logits - logits.max(axis=1, keepdims=True))
            delta = stable / stable.sum(axis=1, keepdims=True)
            delta[np.arange(len(indices)), labels[indices]] -= 1
            delta /= len(indices)
            first = (delta @ w2.T) * (hidden > 0)
            rate = 0.15 / (1 + epoch * 0.12)
            w2 -= rate * (hidden.T @ delta)
            b2 -= rate * delta.sum(axis=0)
            w1 -= rate * (x.T @ first)
            b1 -= rate * first.sum(axis=0)
    return w1, b1, w2, b2


def quantize_layer(weights, bias, input_scale, output_scale):
    """Use per-column weight scales and one fixed-point SA multiplier per lane."""
    weight_scale = 127 / np.maximum(np.abs(weights).max(axis=0), 1e-8)
    quantized = np.rint(weights * weight_scale).clip(-128, 127).astype(np.int8)
    result = []
    for lane, scale in enumerate(weight_scale):
        input_weight_scale = input_scale * float(scale)
        bias_int = int(np.rint(bias[lane] * input_weight_scale))
        shift = 30
        mult = round(output_scale / input_weight_scale * (1 << shift))
        while mult >= 2**31:
            shift -= 1
            if shift < 0:
                raise ValueError("layer multiplier does not fit")
            mult = round(output_scale / input_weight_scale * (1 << shift))
        result.append((bias_int, mult, shift))
    return quantized, result


def mnist(program, cache):
    """Emit the Appendix B batch command sequence and print accuracy for context."""
    data = dataset(cache)
    w1, b1, w2, b2 = train_mlp(data["train_images"], data["train_labels"])
    calibration = data["train_images"][:1024].astype(np.float32) / 255
    hidden = np.maximum(calibration @ w1 + b1, 0)
    hidden_scale = 127 / max(float(hidden.max()), 1e-8)
    score_scale = 127 / max(float(np.abs(hidden @ w2 + b2).max()), 1e-8)
    q1, params1 = quantize_layer(w1, b1, 127, hidden_scale)
    q2, params2 = quantize_layer(w2, b2, hidden_scale, score_scale)
    x = np.rint(data["test_images"][:64].astype(np.float32) * (127 / 255)).astype(np.int8)
    arr = program.arr

    def weights(matrix):
        """Pad physical SA weight rows to 64 output columns."""
        program.load(Mem.SA_W, 0, [pack_i8(row).ljust(64, b"\0") for row in matrix],
                     rows=len(matrix), int_stride=64 // arr)

    # First layer follows the supplied P/W/A order.
    program.load(Mem.SA_P, 0, [sa_parameters(*param) for param in params1])
    weights(q1)
    program.load(Mem.SA_A, 0, [row.tobytes() for row in x], rows=64, int_stride=784 // arr)
    program.fence()
    program.push(Gemm(64, 784, 64, act_min=0))
    program.fence()
    hidden_addr = program.sa_result(64, 64)
    program.fence()
    program.push(Dma(Op.LOAD, Mem.SA_A, 0, hidden_addr, 64, 64 // arr, 64, 784 // arr))
    program.wait()
    program.load(Mem.SA_P, 0, [sa_parameters(*param) for param in params2])
    weights(q2)
    program.fence()
    program.push(Gemm(64, 64, 10, act_min=0))
    program.fence()
    scores_addr = program.sa_result(64, 10)
    stride = ((10 + arr - 1) // arr) * arr
    scores = np.array([[program.external[scores_addr + row * stride + lane] for lane in range(10)]
                       for row in range(64)], dtype=np.int8)
    expected = data["test_labels"][:64]
    accuracy = np.mean(scores.argmax(axis=1) == expected)
    program.cover(*(f"G14.step.{step}" for step in range(1, 16)))
    print(f"[INFO] Appendix B arr{arr} integer classification accuracy {accuracy:.2%} on 64 test images")


def transformer(program):
    """Emit Appendix C operation order with independently observable checkpoints."""
    rng = np.random.default_rng(64018)
    program.tensor(0, rng.integers(-32, 33, size=(64, 64)))
    program.vu_config([(64, 0)] * 64, slot=0)
    program.vu_config([(0, int(bias)) for bias in rng.integers(-64, 65, size=64)], slot=1)
    for slot in range(12):
        program.weights(slot, rng.integers(-5, 6, size=(64, 64)))
    program.fence()
    commands = [Vector(Op.LN, 64, dst=1, shift=10)]
    commands.extend(Vector(Op.LINEAR, 64, src_a=1, dst=2 + index, wsel=index,
                           psel=1, shift=6) for index in range(3))
    commands.extend([
        Vector(Op.ATTN, 64, src_a=2, src_b=3, src_c=4, dst=5, mult=32, shift=11),
        Vector(Op.LINEAR, 64, src_a=5, dst=6, wsel=3, psel=1, shift=6),
        Vector(Op.ADD, 64, src_a=0, src_b=6, dst=7),
        Vector(Op.LN, 64, src_a=7, dst=8, shift=10),
    ])
    commands.extend(Vector(Op.LINEAR, 64, src_a=8, dst=9 + index, wsel=4 + index,
                           psel=1, shift=6) for index in range(4))
    commands.extend(Vector(Op.GELU, 64, src_a=slot, dst=slot, gelu_b=80,
                           gelu_k=7092, mult=37, shift=19) for slot in range(9, 13))
    commands.extend([
        Vector(Op.LINEAR, 64, src_a=9, dst=13, kb=4, wsel=8, psel=1, shift=7),
        Vector(Op.ADD, 64, src_a=7, src_b=13, dst=14),
    ])
    for step, command in enumerate(commands, 1):
        program.push(command)
        program.fence()
        program.store(Mem.VU_T, command.dst * 64, 64)
        if command.op == Op.ATTN:
            program.store(Mem.VU_ST, 0, 64)
        program.cover(f"G15.step.{step}")
