"""Rebuild the four bundled face-api.js networks as ONNX graphs.

The weights are the original quantized bytes, byte for byte. Nothing is retrained,
so descriptors stay comparable with templates enrolled by the Java/WebView app.

    python tool/convert_models.py <original assets/model folder> assets/models

Needs: pip install numpy onnx
"""
import json, sys
from pathlib import Path
import numpy as np
import onnx
from onnx import TensorProto as T, helper as h, numpy_helper as nh


def load(folder, name):
    out = {}
    for group in json.loads((folder / f'{name}_model-weights_manifest.json').read_text()):
        blob = b''.join((folder / p).read_bytes() for p in group['paths'])
        at = 0
        for w in group['weights']:
            n = int(np.prod(w['shape'])) if w['shape'] else 1
            q = w.get('quantization')
            kind = np.dtype(q['dtype'] if q else w['dtype'])
            raw = np.frombuffer(blob, kind, n, at).reshape(w['shape'])
            at += n * kind.itemsize
            out[w['name']] = (raw, q)
        assert at == len(blob), (name, at, len(blob))
    return out


class Graph:
    def __init__(self, name, weights):
        self.name, self.w = name, weights
        self.nodes, self.init, self.n = [], [], 0

    def op(self, kind, *inputs, **attrs):
        self.n += 1
        out = f't{self.n}'
        self.nodes.append(h.make_node(kind, list(inputs), [out], **attrs))
        return out

    def const(self, value, dtype=np.float32):
        self.n += 1
        name = f'c{self.n}'
        self.init.append(nh.from_array(np.array(value, dtype), name))
        return name

    def weight(self, name, fix=lambda a: a):
        raw, q = self.w[name]
        value = self.const(np.ascontiguousarray(fix(raw)), raw.dtype)
        if q is None:
            return value
        # Kept as bytes on disk. ONNX Runtime folds this into floats at load time.
        x = self.op('Cast', value, to=T.FLOAT)
        return self.op('Add', self.op('Mul', x, self.const(q['scale'])), self.const(q['min']))

    def bias(self, name):
        return self.weight(name)

    def channel(self, name):
        return self.weight(name, lambda a: a.reshape(1, -1, 1, 1))

    def input(self, mean, scale=255.0, shift=0.0):
        """uint8 RGB, N x S x S x 3."""
        x = self.op('Cast', 'image', to=T.FLOAT)
        if mean is not None:
            x = self.op('Sub', x, self.const(mean))
        x = self.op('Div', x, self.const(scale))
        if shift:
            x = self.op('Sub', x, self.const(shift))
        return self.op('Transpose', x, perm=[0, 3, 1, 2])

    def conv(self, x, filters, bias, stride=1, same=True, pad=0):
        k = self.w[filters][0].shape[0]
        where = dict(auto_pad='SAME_UPPER') if same else dict(pads=[pad] * 4)
        return self.op('Conv', x, self.weight(filters, lambda a: a.transpose(3, 2, 0, 1)), self.bias(bias),
                       kernel_shape=[k, k], strides=[stride] * 2, **where)

    def depthwise(self, x, filters, stride=1, same=True, pad=0):
        channels = self.w[filters][0].shape[2]
        where = dict(auto_pad='SAME_UPPER') if same else dict(pads=[pad] * 4)
        return self.op('Conv', x, self.weight(filters, lambda a: a.transpose(2, 3, 0, 1)),
                       kernel_shape=[3, 3], strides=[stride] * 2, group=channels, **where)

    def separable(self, x, name, stride=1, same=True, pad=0):
        x = self.depthwise(x, f'{name}/depthwise_filter', stride, same, pad)
        return self.conv(x, f'{name}/pointwise_filter', f'{name}/bias')

    def pool(self, x, size, stride, kind='MaxPool', same=False):
        where = dict(auto_pad='SAME_UPPER') if same else {}
        return self.op(kind, x, kernel_shape=[size] * 2, strides=[stride] * 2, **where)

    def save(self, path, shape, outputs):
        for i, (tensor, name, _) in enumerate(outputs):
            self.nodes.append(h.make_node('Identity', [tensor], [name]))
        graph = h.make_graph(self.nodes, self.name, [h.make_tensor_value_info('image', T.UINT8, shape)],
                             [h.make_tensor_value_info(n, T.FLOAT, s) for _, n, s in outputs], self.init)
        model = h.make_model(graph, opset_imports=[h.make_opsetid('', 13)], producer_name='faceattend')
        model.ir_version = 8
        onnx.checker.check_model(model, full_check=True)
        path.write_bytes(model.SerializeToString())
        print(path.name, path.stat().st_size)


def tiny(w):
    g = Graph('tiny_face_detector', w)
    leaky = lambda x: g.op('LeakyRelu', x, alpha=0.10000000149011612)
    x = g.input([117.001, 114.697, 97.404])
    x = leaky(g.conv(x, 'conv0/filters', 'conv0/bias', same=False))
    for i in range(1, 6):
        x = g.pool(x, 2, 2, same=True)
        x = leaky(g.separable(x, f'conv{i}', same=False, pad=1))
    x = g.pool(x, 2, 1, same=True)
    x = g.conv(x, 'conv8/filters', 'conv8/bias', same=False)
    return g, [1, 'S', 'S', 3], [(g.op('Transpose', x, perm=[0, 2, 3, 1]), 'grid', [1, 'G', 'G', 25])]


def landmarks(w):
    g = Graph('face_landmark_68', w)
    relu, add = lambda x: g.op('Relu', x), lambda a, b: g.op('Add', a, b)
    x = g.input([122.782, 117.001, 104.298])
    for d in range(4):
        n = f'dense{d}'
        first = g.conv(x, f'{n}/conv0/filters', f'{n}/conv0/bias', 2) if d == 0 else g.separable(x, f'{n}/conv0', 2)
        r = relu(first)
        s = g.separable(r, f'{n}/conv1')
        o = g.separable(relu(add(r, s)), f'{n}/conv2')
        u = g.separable(relu(add(r, add(s, o))), f'{n}/conv3')
        x = relu(add(r, add(s, add(o, u))))
    x = g.op('Flatten', g.pool(x, 7, 2, 'AveragePool'), axis=1)
    x = add(g.op('MatMul', x, g.weight('fc/weights')), g.weight('fc/bias'))
    return g, ['N', 112, 112, 3], [(x, 'points', ['N', 136])]


def recognition(w):
    g = Graph('face_recognition', w)
    relu = lambda x: g.op('Relu', x)

    def layer(x, n, stride=1, same=True, active=True):
        x = g.conv(x, f'{n}/conv/filters', f'{n}/conv/bias', stride, same)
        x = g.op('Add', g.op('Mul', x, g.channel(f'{n}/scale/weights')), g.channel(f'{n}/scale/biases'))
        return relu(x) if active else x

    x = layer(g.input([122.782, 117.001, 104.298]), 'conv32_down', 2, False)
    x = g.pool(x, 3, 2)
    size, depth = 35, 32
    for n in ['conv32_1', 'conv32_2', 'conv32_3', 'conv64_down', 'conv64_1', 'conv64_2', 'conv64_3', 'conv128_down',
              'conv128_1', 'conv128_2', 'conv256_down', 'conv256_1', 'conv256_2', 'conv256_down_out']:
        if 'down' not in n:
            y = layer(layer(x, f'{n}/conv1'), f'{n}/conv2', active=False)
            x = relu(g.op('Add', y, x))
            continue
        y = layer(layer(x, f'{n}/conv1', 2, False), f'{n}/conv2', active=False)
        a = g.pool(x, 2, 2, 'AveragePool')
        inner, outer = (size - 3) // 2 + 1, size // 2
        if inner != outer:
            y = g.op('Pad', y, g.const([0, 0, 0, 0, 0, 0, 1, 1], np.int64), g.const(0))
        wide = w[f'{n}/conv1/conv/filters'][0].shape[3]
        if wide != depth:
            a = g.op('Concat', a, g.op('Mul', a, g.const(0)), axis=1)
        x, size, depth = relu(g.op('Add', a, y)), outer, wide
    x = g.op('ReduceMean', x, axes=[2, 3], keepdims=0)
    return g, ['N', 150, 150, 3], [(g.op('MatMul', x, g.weight('fc')), 'descriptor', ['N', 128])]


def ssd(w):
    g = Graph('ssd_mobilenetv1', w)
    clip = lambda x: g.op('Clip', x, g.const(0), g.const(6))
    point = lambda x, n, s=1: clip(g.conv(x, f'{n}/weights', f'{n}/convolution_bn_offset', s))
    x = point(g.input(None, 127.5, 1.0), 'MobilenetV1/Conv2d_0_pointwise', 2)
    for i in range(1, 14):
        n = f'MobilenetV1/Conv2d_{i}_depthwise'
        x = g.depthwise(x, f'{n}/depthwise_weights', 2 if i in (2, 4, 6, 12) else 1)
        x = clip(g.op('BatchNormalization', x, *[g.weight(f'{n}/BatchNorm/{k}') for k in
                      ('gamma', 'beta', 'moving_mean', 'moving_variance')], epsilon=.0010000000474974513))
        x = point(x, f'MobilenetV1/Conv2d_{i}_pointwise')
        if i == 11:
            eleven = x
    levels = [eleven, x]
    for i in range(8):
        x = point(x, f'Prediction/Conv2d_{i}_pointwise', 2 if i % 2 else 1)
        if i % 2:
            levels.append(x)
    boxes, scores = [], []
    for i, level in enumerate(levels):
        for kind, last, into in (('BoxEncodingPredictor', 4, boxes), ('ClassPredictor', 3, scores)):
            n = f'Prediction/BoxPredictor_{i}/{kind}'
            y = g.op('Transpose', g.conv(level, f'{n}/weights', f'{n}/biases'), perm=[0, 2, 3, 1])
            into.append(g.op('Reshape', y, g.const([-1, last], np.int64)))
    raw, grade = g.op('Concat', *boxes, axis=0), g.op('Concat', *scores, axis=0)
    grade = g.op('Sigmoid', g.op('Gather', grade, g.const(1, np.int64), axis=1))
    prior = g.op('Reshape', g.weight('Output/extra_dim'), g.const([-1, 4], np.int64))
    col = lambda t, i: g.op('Gather', t, g.const(i, np.int64), axis=1)
    sides = []
    for axis in (0, 1):
        lo, hi = col(prior, axis), col(prior, axis + 2)
        size = g.op('Sub', hi, lo)
        middle = g.op('Add', lo, g.op('Div', size, g.const(2)))
        half = g.op('Div', g.op('Mul', g.op('Exp', g.op('Div', col(raw, axis + 2), g.const(5))), size), g.const(2))
        centre = g.op('Add', g.op('Mul', g.op('Div', col(raw, axis), g.const(10)), size), middle)
        sides.append((g.op('Sub', centre, half), g.op('Add', centre, half)))
    parts = [g.op('Unsqueeze', t, g.const([1], np.int64)) for t in (sides[0][0], sides[1][0], sides[0][1], sides[1][1])]
    return g, [1, 512, 512, 3], [(g.op('Concat', *parts, axis=1), 'boxes', ['B', 4]), (grade, 'scores', ['B'])]


if __name__ == '__main__':
    source, target = Path(sys.argv[1]), Path(sys.argv[2])
    target.mkdir(parents=True, exist_ok=True)
    for name, build in dict(tiny_face_detector=tiny, face_landmark_68=landmarks,
                            face_recognition=recognition, ssd_mobilenetv1=ssd).items():
        graph, shape, outputs = build(load(source, name))
        graph.save(target / f'{name}.onnx', shape, outputs)
