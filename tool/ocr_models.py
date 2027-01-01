"""Makes the models in assets/ocr from PaddleOCR's (Apache 2.0).

They read the same as the originals, at half the size: the weights are stored
in 16 bits, and the readers return the best letter at each step instead of how
likely each of up to 18,000 is.

    pip install onnx pyyaml
    python3 tool/ocr_models.py
"""

import os
import urllib.request

import numpy as np
import onnx
import yaml
from onnx import TensorProto, helper, numpy_helper

OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'ocr')
READERS = {
    'main': 'PP-OCRv6_small_rec_onnx',
    'korean': 'korean_PP-OCRv5_mobile_rec_onnx',
    'thai': 'th_PP-OCRv5_mobile_rec_onnx',
    'devanagari': 'devanagari_PP-OCRv5_mobile_rec_onnx',
    'tamil': 'ta_PP-OCRv5_mobile_rec_onnx',
    'arabic': 'arabic_PP-OCRv5_mobile_rec_onnx',
}


def fetch(model, file):
    with urllib.request.urlopen(f'https://huggingface.co/PaddlePaddle/{model}/resolve/main/{file}') as r:
        return r.read()


def halve(graph):
    """Stores the weights in 16 bits and widens them again when the model loads."""
    casts = []

    def half(values):
        return np.clip(values, -65504, 65504).astype(np.float16)

    for weights in list(graph.initializer):
        values = numpy_helper.to_array(weights)
        if weights.data_type != TensorProto.FLOAT or values.size < 64:
            continue
        graph.initializer.remove(weights)
        graph.initializer.append(numpy_helper.from_array(half(values), weights.name + '_h'))
        casts.append(helper.make_node('Cast', [weights.name + '_h'], [weights.name], to=TensorProto.FLOAT))
    constants = [n for n in graph.node if n.op_type == 'Constant']
    others = [n for n in graph.node if n.op_type != 'Constant']
    for node in constants:
        for a in node.attribute:
            if a.name != 'value' or a.t.data_type != TensorProto.FLOAT:
                continue
            values = numpy_helper.to_array(a.t)
            if values.size < 64:
                continue
            a.t.CopyFrom(numpy_helper.from_array(half(values)))
            name = node.output[0]
            node.output[0] = name + '_h'
            casts.append(helper.make_node('Cast', [name + '_h'], [name], to=TensorProto.FLOAT))
    del graph.node[:]
    graph.node.extend(constants + casts + others)


def add_best_letter(model):
    graph = model.graph
    table = graph.output[0].name
    graph.node.append(helper.make_node('ArgMax', [table], ['best64'], axis=2, keepdims=0))
    graph.node.append(helper.make_node('Cast', ['best64'], ['best'], to=TensorProto.INT32))
    if model.opset_import[0].version >= 18:
        graph.initializer.append(numpy_helper.from_array(np.array([2]), 'letters'))
        graph.node.append(helper.make_node('ReduceMax', [table, 'letters'], ['sure'], keepdims=0))
    else:
        graph.node.append(helper.make_node('ReduceMax', [table], ['sure'], axes=[2], keepdims=0))
    del graph.output[:]
    graph.output.append(helper.make_tensor_value_info('best', TensorProto.INT32, None))
    graph.output.append(helper.make_tensor_value_info('sure', TensorProto.FLOAT, None))


def main():
    os.makedirs(OUT, exist_ok=True)
    finder = onnx.load_from_string(fetch('PP-OCRv6_small_det_onnx', 'inference.onnx'))
    halve(finder.graph)
    onnx.save(finder, os.path.join(OUT, 'find.onnx'))
    for name, source in READERS.items():
        model = onnx.load_from_string(fetch(source, 'inference.onnx'))
        halve(model.graph)
        add_best_letter(model)
        onnx.save(model, os.path.join(OUT, name + '.onnx'))
        letters = yaml.safe_load(fetch(source, 'inference.yml'))['PostProcess']['character_dict']
        with open(os.path.join(OUT, name + '.txt'), 'w', encoding='utf-8') as f:
            f.write('\n'.join(map(str, letters)))


if __name__ == '__main__':
    main()
