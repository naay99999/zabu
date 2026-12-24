"""Converts Typhoon ASR Edge (encoder and CTC head) to Core ML.

  python convert.py typhoon_asr_edge.nemo OUTDIR [--golden WAVDIR GOLDENDIR]

Model: https://huggingface.co/typhoon-ai/typhoon-asr-edge, revision 292f9ef53c50c5ca7c07970dd8d7a56dc05b4e80.
Input: `mel` [1, 80, 3001], normalised per utterance over its valid frames and zero after them; `length` [1], the number
of valid frames. Output: `logp` [1, 376, 2049], log probabilities per 80 ms. The last column is the blank.
"""
import argparse, glob, os, shutil, subprocess, tarfile
import numpy as np
import torch
import coremltools as ct
import coremltools.optimize.coreml as cto

FRAMES, BINS = 3001, 80


def accept_one_element_arrays():
    """coremltools 9.0 calls int() on arrays with one element, which numpy 2.5 refuses."""
    from coremltools.converters.mil import Builder as mb
    from coremltools.converters.mil.frontend.torch import ops
    original = ops._cast

    def cast(context, node, dtype, name):
        value = context[node.inputs[0]].val
        if isinstance(value, np.ndarray) and value.size == 1:
            context.add(mb.const(val=dtype(value.item()), name=node.name), node.name)
        else:
            original(context, node, dtype, name)
    ops._cast = cast


class Export(torch.nn.Module):
    def __init__(self, model):
        super().__init__()
        self.encoder, self.head = model.encoder, model.ctc_decoder

    def forward(self, mel, length):
        encoded, _ = self.encoder(audio_signal=mel, length=length)
        return self.head(encoder_output=encoded)


def load(path):
    from nemo.collections.asr.models import EncDecHybridRNNTCTCBPEModel
    from nemo.core.classes.common import typecheck
    typecheck.set_typecheck_enabled(False)
    model = EncDecHybridRNNTCTCBPEModel.restore_from(path, map_location="cpu").eval()
    model.preprocessor.featurizer.dither = 0.0
    model.preprocessor.featurizer.pad_to = 0
    return model


def padded(mel, frames):
    out = np.zeros((1, BINS, FRAMES), np.float32)
    out[0, :, :frames] = mel[:, :frames]
    return out


def main():
    a = argparse.ArgumentParser()
    a.add_argument("nemo"); a.add_argument("out"); a.add_argument("--golden", nargs=2)
    a = a.parse_args()
    os.makedirs(a.out, exist_ok=True)
    accept_one_element_arrays()
    model, tests = load(a.nemo), {}

    if a.golden:
        import soundfile as sf
        os.makedirs(a.golden[1], exist_ok=True)
        for wav in sorted(glob.glob(a.golden[0] + "/*.wav")):
            x, _ = sf.read(wav, dtype="float32")
            with torch.no_grad():
                mel, n = model.preprocessor(input_signal=torch.tensor(x)[None], length=torch.tensor([len(x)]))
                enc, m = model.encoder(audio_signal=mel, length=n)
                logp = model.ctc_decoder(encoder_output=enc)[0, : int(m[0])].numpy()
            mel, stem = mel[0, :, : int(n[0])].numpy(), os.path.splitext(os.path.basename(wav))[0]
            mel.T.astype("<f4").tofile(f"{a.golden[1]}/{stem}.mel.f32")
            logp.astype("<f4").tofile(f"{a.golden[1]}/{stem}.logp.f32")
            tests[stem] = (mel, logp)
            print(stem, "samples", len(x), "mel", mel.shape, "logp", logp.shape, flush=True)

    export = Export(model).eval()
    model.encoder.set_max_audio_length(FRAMES)
    example = (torch.randn(1, BINS, FRAMES), torch.tensor([1500], dtype=torch.int32))
    with torch.no_grad():
        traced = torch.jit.trace(export, example, check_trace=False)
    full = ct.convert(
        traced, convert_to="mlprogram", minimum_deployment_target=ct.target.macOS15, compute_precision=ct.precision.FLOAT16,
        inputs=[ct.TensorType("mel", (1, BINS, FRAMES), np.float32), ct.TensorType("length", (1,), np.int32)],
        outputs=[ct.TensorType("logp", dtype=np.float32)])
    small = cto.linear_quantize_weights(
        full, cto.OptimizationConfig(global_config=cto.OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8")))
    for name, package in (("w16", full), ("w8", small)):
        package.author, package.license = "SCB 10X (Typhoon ASR Edge), converted for Zabu", "CC BY-SA 4.0"
        path = f"{a.out}/{name}/typhoon-edge.mlpackage"
        shutil.rmtree(os.path.dirname(path), ignore_errors=True); os.makedirs(os.path.dirname(path))
        package.save(path)
        subprocess.run(["xcrun", "coremlcompiler", "compile", path, os.path.dirname(path)], check=True, stdout=subprocess.DEVNULL)
        size = sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(path[:-9] + "mlmodelc") for f in fs)
        for units in ("CPU_ONLY", "CPU_AND_NE", "CPU_AND_GPU"):
            m = ct.models.CompiledMLModel(path[:-9] + "mlmodelc", ct.ComputeUnit[units])
            same = total = 0; worst = 0.0
            for mel, logp in tests.values():
                got = m.predict({"mel": padded(mel, mel.shape[1]), "length": np.array([mel.shape[1]], np.int32)})["logp"][0]
                got = got[: len(logp)]
                same += int((got.argmax(1) == logp.argmax(1)).sum()); total += len(logp)
                top = logp > -8
                worst = max(worst, float(np.abs(got - logp)[top].mean()))
            if total: print(f"{name} {units}: {size / 1e6:.1f} MB, same best piece {100 * same / total:.2f}%, error {worst:.3f}", flush=True)

    with tarfile.open(a.nemo) as t:
        member = next(m for m in t.getmembers() if m.name.endswith("_tokenizer.model"))
        open(f"{a.out}/typhoon-edge.model", "wb").write(t.extractfile(member).read())


if __name__ == "__main__":
    main()
