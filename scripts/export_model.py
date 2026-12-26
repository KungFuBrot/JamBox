"""Turns Spotify's Basic Pitch model (nmp.onnx, Apache 2.0) into the plain list of numbers that lib/analysis/note_model.dart reads.

    python scripts/export_model.py nmp.onnx app/assets/notes.bin

The model: https://github.com/spotify/basic-pitch (basic_pitch/saved_models/icassp_2022/nmp.onnx)
"""

import sys

import numpy as np
import onnx
from onnx import numpy_helper


def main(source, target):
    graph = onnx.load(source).graph
    values = {i.name: numpy_helper.to_array(i) for i in graph.initializer}
    convs = [n for n in graph.node if n.op_type == "Conv"]

    def by_shape(*shape):
        """Weights and bias of the layer with weights of this shape."""
        names = {(n.input[1], n.input[2]) for n in convs if values[n.input[1]].shape == shape}
        assert len(names) == 1, (shape, names)
        weights, bias = names.pop()
        return [values[weights], values[bias]]

    # The two filter banks of the constant-Q transform: the one behind "Neg" is the imaginary part.
    negated = {n.input[0] for n in graph.node if n.op_type == "Neg"}
    banks = [n for n in convs if values[n.input[1]].shape == (36, 1, 1, 256)]
    assert all(not values[n.input[2]].any() for n in banks)
    real = next(values[n.input[1]] for n in banks if n.output[0] not in negated)
    imag = next(values[n.input[1]] for n in banks if n.output[0] in negated)
    lengths = next(v for v in values.values() if v.shape == (309, 1, 1))
    scale = next(v for k, v in values.items() if k.endswith("batch_normalization/FusedBatchNormV3"))
    shift = next(v for k, v in values.items() if k.endswith("batch_normalization/FusedBatchNormV31"))
    parts = [real, imag, by_shape(1, 1, 1, 256)[0], lengths, scale, shift]
    for shape in ((8, 8, 3, 39), (1, 8, 5, 5), (32, 1, 7, 7), (1, 32, 7, 3), (32, 8, 5, 5), (1, 33, 3, 3)):
        parts += by_shape(*shape)
    data = np.concatenate([p.astype("<f4").ravel() for p in parts])
    data.tofile(target)
    print(f"{data.size} numbers")


main(*sys.argv[1:])
