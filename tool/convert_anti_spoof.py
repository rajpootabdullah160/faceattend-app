"""Joins the two networks of Silent-Face-Anti-Spoofing (Minivision, Apache-2.0) into assets/models/anti_spoof.onnx.

    python tool/convert_anti_spoof.py <folder with the two .pth files> assets/models

Input `image`: two RGB pictures of 80 x 80, with the face cut out 2.7 and 4 times as wide as its box.
Output `live`: the mean chance of a real face. The weights are unchanged. Needs: pip install numpy onnx
"""
import pickle, sys
from collections import OrderedDict
from pathlib import Path
import numpy as np
from onnx import TensorProto as T
from convert_models import Graph


class Weights(pickle.Unpickler):
    """Reads PyTorch's older file format. Nothing but tensors is accepted from the file."""

    def find_class(self, module, name):
        if (module, name) == ('collections', 'OrderedDict'):
            return OrderedDict
        if (module, name) == ('torch._utils', '_rebuild_tensor_v2'):
            return lambda key, at, shape, stride, *_: (key, at, shape, stride)
        if module == 'torch' and name in ('FloatStorage', 'LongStorage'):
            return {'FloatStorage': np.float32, 'LongStorage': np.int64}[name]
        raise pickle.UnpicklingError(f'{module}.{name} is not allowed')

    def persistent_load(self, item):
        _, kind, key, _, count, _ = item
        self.kinds[key] = (kind, count)
        return key


def read(path):
    with open(path, 'rb') as f:
        for _ in range(3):  # Magic number, version and system.
            Weights(f).load()
        states = Weights(f)
        states.kinds = {}
        tensors = states.load()
        data = {}
        for key in Weights(f).load():
            kind, count = states.kinds[key]
            assert int.from_bytes(f.read(8), 'little') == count
            data[key] = np.frombuffer(f.read(count * np.dtype(kind).itemsize), kind)
        assert not f.read(1)
    out = {}
    for name, (key, at, shape, stride) in tensors.items():
        size = int(np.prod(shape)) if shape else 1
        plain = tuple(int(np.prod(shape[i + 1:])) for i in range(len(shape)))
        assert tuple(stride) == plain or size == 1, name
        out[name.removeprefix('module.')] = (data[key][at:at + size].reshape(shape), None)
    return out


def network(g, w, x):
    g.w = w
    used = set()

    def weight(name, fix=lambda a: a):
        used.add(name)
        return g.weight(name, fix)

    def conv(x, name, stride=1, pad=0):
        f = w[f'{name}.weight'][0]
        return g.op('Conv', x, weight(f'{name}.weight'), kernel_shape=list(f.shape[2:]), strides=[stride] * 2,
                    pads=[pad] * 4, group=x_channels[0] if f.shape[1] == 1 and f.shape[0] == x_channels[0] else 1)

    def norm(x, name):
        x_channels[0] = w[f'{name}.weight'][0].shape[0]
        return g.op('BatchNormalization', x, *(weight(f'{name}.{k}') for k in ('weight', 'bias', 'running_mean', 'running_var')),
                    epsilon=1e-5)

    def line(x, name, stride=1, pad=0):
        return norm(conv(x, f'{name}.conv', stride, pad), f'{name}.bn')

    def block(x, name, stride=1, pad=0):
        return g.op('PRelu', line(x, name, stride, pad), weight(f'{name}.prelu.weight', lambda a: a.reshape(-1, 1, 1)))

    def deep(x, name, stride=1, residual=True):
        y = line(block(block(x, f'{name}.conv'), f'{name}.conv_dw', stride, 1), f'{name}.project')
        if f'{name}.se_module.fc1.weight' in w:
            s = f'{name}.se_module'
            e = g.op('Relu', norm(conv(g.op('GlobalAveragePool', y), f'{s}.fc1'), f'{s}.bn1'))
            y = g.op('Mul', y, g.op('Sigmoid', norm(conv(e, f'{s}.fc2'), f'{s}.bn2')))
        return g.op('Add', x, y) if residual else y

    x_channels = [3]
    x = block(block(x, 'conv1', 2, 1), 'conv2_dw', 1, 1)
    for step, stage, count in (('conv_23', 'conv_3', 4), ('conv_34', 'conv_4', 6), ('conv_45', 'conv_5', 2)):
        x = deep(x, step, 2, False)
        for i in range(count):
            x = deep(x, f'{stage}.model.{i}')
    x = g.op('Flatten', line(block(x, 'conv_6_sep'), 'conv_6_dw'), axis=1)
    x = norm(g.op('MatMul', x, weight('linear.weight', np.transpose)), 'bn')
    x = g.op('MatMul', x, weight('prob.weight', np.transpose))
    left = {k for k in w if not k.endswith('num_batches_tracked')} - used
    assert not left, left
    return g.op('Softmax', x, axis=1)


if __name__ == '__main__':
    folder, out = Path(sys.argv[1]), Path(sys.argv[2])
    g = Graph('anti_spoof', {})
    # The networks were trained on BGR values from 0 to 255.
    x = g.op('Transpose', g.op('Cast', 'image', to=T.FLOAT), perm=[0, 3, 1, 2])
    x = g.op('Gather', x, g.const([2, 1, 0], np.int64), axis=1)
    cut = lambda a, b: g.op('Slice', x, g.const([a], np.int64), g.const([b], np.int64), g.const([0], np.int64))
    near = network(g, read(folder / '2.7_80x80_MiniFASNetV2.pth'), cut(0, 1))
    far = network(g, read(folder / '4_0_0_80x80_MiniFASNetV1SE.pth'), cut(1, 2))
    mean = g.op('Mul', g.op('Add', near, far), g.const(.5))
    # Class 1 is a real face. The others are prints and screens.
    g.save(out / 'anti_spoof.onnx', [2, 80, 80, 3], [(g.op('Gather', mean, g.const([1], np.int64), axis=1), 'live', [1, 1])])
