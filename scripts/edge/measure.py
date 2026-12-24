"""Measures and tunes word boosting. Needs the environment of requirements.txt.

  measure.py frames  --nemo M --model MLMODELC WAVDIR CACHE.npz         CTC output of every recording
  measure.py tune    --reference DIR --tokenizer T --bounds B --cache C --visai TXT   grid search on the made-up speech
  measure.py golden  (same, plus --setting and --out FILE)              reference results for the Swift tests
  measure.py check   (same, plus --sentences FILE)                      totals for one setting on real recordings

`--reference` is the `boosting` folder of github.com/warit-s/typhoon-asr-edge (Apache 2.0), whose search is used here.
`--bounds` is a program that reads lines and prints {line: [word boundaries]}, using the same code as the app.
This file chose the method of Sources/ZabuCore/WordSearch.swift and WordPlacer.swift. The app has since got rules that
protect text that is already right; `zabu-eval --boost` measures those.
"""
import argparse, glob, itertools, json, os, re, subprocess, sys, time
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = HERE + "/../.."
LATIN = re.compile("[A-Za-z]")
FOLLOW, LEAD = set("ะัาำิีึืฺุู็่้๊๋์ํๅ"), set("เแโใไ")
SAME = str.maketrans({"ร": "ล", "ฬ": "ล", "ศ": "ส", "ษ": "ส", "ซ": "ส", "ฎ": "ด", "ฏ": "ต", "ฑ": "ท", "ฒ": "ท", "ธ": "ท",
                      "ฐ": "ถ", "ณ": "น", "ภ": "พ", "ฆ": "ค", "ฅ": "ค", "ฌ": "ช", "ญ": "ย", "ฦ": "ล", "ฤ": "ล"})


def sound(t):
    t = re.sub(r"[\s\-.'’]", "", t.lower())
    t = re.sub("[ก-ฮ][ิุ]?์", "", t)
    return re.sub("[่้๊๋็ํ]", "", t).translate(SAME)


def distance(a, b):
    p = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        q = [i]
        for j, y in enumerate(b, 1): q.append(min(p[j] + 1, q[-1] + 1, p[j - 1] + (x != y)))
        p = q
    return p[-1]


def alike(a, b):
    return 1 - distance(a, b) / max(len(a), len(b)) if a and b else 0.0


def aligned(a, b):
    n, m = len(a), len(b); D = np.zeros((n + 1, m + 1), int); D[:, 0] = range(n + 1); D[0] = range(m + 1)
    for i in range(1, n + 1):
        for j in range(1, m + 1): D[i, j] = min(D[i-1, j] + 1, D[i, j-1] + 1, D[i-1, j-1] + (a[i-1] != b[j-1]))
    out, i, j = [None] * n, n, m
    while i and j:
        if D[i, j] == D[i-1, j-1] + (a[i-1] != b[j-1]): out[i-1] = j - 1; i -= 1; j -= 1
        elif D[i, j] == D[i-1, j] + 1: i -= 1
        else: j -= 1
    return out


def is_latin(c): return c.isascii() and c.isalnum()


def can_cut(text, i):
    """Never inside an English word, before a mark that belongs to the previous letter, or after a leading vowel."""
    if i <= 0 or i >= len(text): return True
    return not (is_latin(text[i-1]) and is_latin(text[i])) and text[i] not in FOLLOW and text[i-1] not in LEAD \
        and not re.match("[ก-ฮ]{1,2}[ิุ]?์", text[i:])


def candidates(finds, heard, text, spellings, bounds):
    """Where each find would go: (find, start, end, how much that part of the text sounds like the word)."""
    source = "".join(c for c, _ in heard); to = aligned(source.lower(), text.lower()); out = []
    for f in finds:
        hit = [to[i] for i, (_, t) in enumerate(heard) if f["frames"][0] <= t <= f["frames"][1] and to[i] is not None]
        if not hit or f["score"] < -4: continue
        s, e = min(hit), max(hit) + 1
        keys = {sound(x) for x in spellings[f["term"]]}
        best = None
        for a in range(max(0, s - 4), min(e, s + 3)):
            for b in range(max(a + 1, e - 3), min(len(text), e + 4) + 1):
                if not (can_cut(text, a) and can_cut(text, b)) or text[a] == " " or text[b-1] == " ": continue
                # A short part inside a longer word is that word: เทศ in เทศบาล.
                if (b - a < 5 or b - a < 0.6 * f["K"]) and not (a in bounds and b in bounds): continue
                k = sound(text[a:b]); value = max(alike(k, x) for x in keys)
                rank = (value, (a in bounds) + (b in bounds), -(abs(a - s) + abs(b - e)))
                if best is None or rank > best[0]: best = (rank, a, b)
        if best: out.append((f, best[1], best[2], best[0][0]))
    return out


def place(options, text, average, worst, trade, short):
    """A find counts when its score, less `trade` for sounding different from the text, clears `average`."""
    good = []
    for f, a, b, similar in options:
        margin = f["score"] - trade * (1 - similar) - average - short * max(0, 6 - f["K"])
        if margin < 0 or similar < 0.5 or f["worst"] + 0.05 * f["K"] < worst: continue
        good.append(((margin + 1) * f["K"], a, b, f["term"]))
    taken = []
    for _, a, b, term in sorted(good, key=lambda o: -o[0]):
        if all(b <= x or a >= y for x, y, _ in taken): taken.append((a, b, term))
    # Ordinary words that resemble a listed one compete with it, and stay as they are.
    taken = sorted(t for t in taken if not t[2].startswith("="))
    out, position = "", 0
    for a, b, term in taken:
        out += text[position:a]
        if out and is_latin(term[0]) != is_latin(out[-1]) and out[-1] != " ": out += " "
        out += term
        if b < len(text) and text[b] != " " and not is_latin(text[b]): out += " "
        position = b
    return out + text[position:], [t for a, b, t in taken if text[a:b].lower() != t.lower()]


def frames(a):
    import soundfile as sf, torch, coremltools as ct
    sys.path.insert(0, HERE)
    from convert import load, padded
    pre = load(a.nemo).preprocessor; model = ct.models.CompiledMLModel(a.model, ct.ComputeUnit.CPU_AND_NE); out = {}
    for wav in sorted(glob.glob(a.wavs + "/*.wav")):
        x, _ = sf.read(wav, dtype="float32")
        with torch.no_grad(): mel, n = pre(input_signal=torch.tensor(x)[None], length=torch.tensor([len(x)]))
        n = int(n[0]); logp = model.predict({"mel": padded(mel[0].numpy(), n), "length": np.array([n], np.int32)})["logp"][0]
        out[os.path.basename(wav)[:-4]] = logp[: (n + 7) // 8].astype(np.float16)
    np.savez(a.cache, **out)


class Words:
    def __init__(self, a):
        sys.path.insert(0, a.reference)
        from asr import kws, translit
        self.kws, self.rules = kws, translit.aliases
        self.tok = kws.Tokenizer(model_file=a.tokenizer)
        dev = json.load(open(ROOT + "/Sources/ZabuCore/Resources/dev-vocabulary.json"))
        self.dev = {x["term"]: x["aliases"] for x in dev}
        self.absent = open(ROOT + "/Tests/BoostCases/absent.txt").read().split()
        swift = open(ROOT + "/Sources/ZabuCore/Vocabulary.swift").read()
        self.ordinary = ["=" + x for x in re.findall('"([^"]+)"', swift.split("protectedWords = [")[1].split("]")[0])]
        self.vocabulary = sorted(((y, x["term"]) for x in dev for y in x["aliases"]), key=lambda q: -len(q[0]))

    def spellings(self, term):
        if term.startswith("="): return [term[1:]]
        return list(dict.fromkeys([term] + self.dev.get(term, []) + self.rules(term)[:2]))

    def find(self, logp, words):
        logp = logp.astype(np.float32); norm = self.kws.norm_lp(self.tok, logp); out = []
        for term in words:
            best = None
            for s in self.spellings(term):
                r = self.kws._spot_one(self.tok, logp, s, 6, -5.0, lpn=norm)
                if r and r["t0"] >= 0 and (best is None or r["score"] > best["score"]):
                    best = dict(term=term, score=r["score"], worst=r["min"], K=len(self.tok.normalize_kw(s.replace(" ", ""))), frames=(r["t0"], r["t1"]))
            if best: out.append(best)
        return out

    def heard(self, logp):
        out = []
        for t, p in self.tok.greedy_frames(logp.astype(np.float32)): out += [(c, t) for c in p.replace("▁", " ")]
        return out

    def rewrite(self, text):
        for heard, term in self.vocabulary: text = text.replace(heard, term)
        return text


def prepare(a):
    w = Words(a); logp = np.load(a.cache)
    texts = {}
    for l in open(a.visai):
        m = re.match(r"(\S+)\.wav \d+ ms  (.*)", l.rstrip("\n"))
        if m: texts[m[1]] = m[2]
    r = subprocess.run([a.bounds], input="\n".join(texts.values()) + "\n", capture_output=True, text=True, check=True)
    return w, logp, texts, json.loads(r.stdout)


def terms_in(words): return {y for x in words for y in re.findall("[a-z]+", x.lower())}


def score(w, texts, options, expected, setting):
    hit = wrong = 0; made = {}
    for name, text in texts.items():
        new, placed = place(options[name], text, *setting)
        flat = re.sub(r"\s", "", w.rewrite(new).lower())
        hit += sum(x in flat for x in expected[name])
        # What the word list would have written anyway is not a mistake of the search.
        already = terms_in([w.rewrite(text)]) | set(expected[name])
        bad = [t for t in placed if not terms_in([t]) <= already]
        wrong += len(bad); made[name] = (new, placed, bad)
    return hit, wrong, made


def run(a):
    w, logp, texts, bounds = prepare(a)
    if a.command == "golden":
        for n in texts: logp[n].astype("<f4").tofile(f"{os.path.dirname(a.out)}/{n}.frames.f32")
    w.said = {n: w.heard(logp[n]) for n in texts}
    if a.sentences:
        expected = {n: re.findall("[a-z]+", s.lower()) for n, s in zip(sorted(texts), [l for l in open(a.sentences) if l.strip()])}
        taught = sorted({x for e in expected.values() for x in e} - terms_in(w.dev))
    else:
        lines = open(HERE + "/sentences.txt").read().splitlines(); taught = []
        expected = {n: re.findall("[a-z]+", " ".join(re.findall(r"\{([^=}]*)=", lines[int(n[:2]) - 1])).lower()) for n in texts}
    known = taught + list(w.dev)
    lists = {"known": known, "absent40": w.absent[:40], "full150": known + w.absent[: 150 - len(known)]}
    w.spell = {t: w.spellings(t) for t in lists["full150"] + lists["absent40"] + w.ordinary}
    t = time.time(); found = {k: {n: candidates(w.find(logp[n], v + w.ordinary), w.said[n], texts[n], w.spell, set(bounds[texts[n]]) | {0, len(texts[n])})
                                  for n in texts} for k, v in lists.items()}
    total = sum(map(len, expected.values()))
    print(f"{len(texts)} recordings, {total} terms, searches {time.time() - t:.0f} s, taught {len(taught)}")
    before = sum(x in re.sub(r"\s", "", w.rewrite(texts[n]).lower()) for n in texts for x in expected[n])
    print(f"without boosting {before}/{total}")
    if a.command == "golden":
        # What the Swift tests compare with: every find and the resulting text. Holds what was said, so it stays in local/.
        setting = tuple(map(float, a.setting.split(",")))
        out = {"words": {t: w.spell[t] for t in lists["full150"]}, "taught": taught, "clips": {}}
        for n in texts:
            finds = w.find(logp[n], lists["full150"] + w.ordinary)
            out["clips"][n] = {"base": texts[n], "heard": "".join(c for c, _ in w.said[n]), "finds": finds,
                               "text": place(found["full150"][n], texts[n], *setting)[0]}
        json.dump(out, open(a.out, "w"), ensure_ascii=False)
    elif a.command == "tune":
        rows = []
        for s in itertools.product((-3, -2.5, -2, -1.75, -1.5, -1.25, -1, -0.75), (-13, -11, -9, -7), (0, 1, 2, 3, 4, 6), (0, 0.1, 0.25, 0.5)):
            r = {k: score(w, texts, found[k], expected, s)[:2] for k in lists}
            rows.append((r["full150"][0], -r["full150"][1], s, r))
        rows.sort(key=lambda r: (-(max(r[3]["absent40"][1], r[3]["full150"][1]) <= 2), -r[0], -r[1]))
        for r in rows[:10] + sorted(rows, key=lambda r: -r[0] + 2 * max(r[3]["absent40"][1], r[3]["full150"][1]))[:5]: print(r[2], r[3])
    else:
        setting = tuple(map(float, a.setting.split(",")))
        for k in lists:
            hit, wrong, made = score(w, texts, found[k], expected, setting)
            print(f"{k} ({len(lists[k])} words): {hit}/{total}, wrong {wrong}")
            if a.texts:
                for n, (new, placed, bad) in made.items():
                    missing = [x for x in expected[n] if x not in re.sub(r"\s", "", w.rewrite(new).lower())]
                    if missing or bad: print("  ", n, new, "| missing", missing, "| wrong", bad)


if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("command", choices=("frames", "tune", "check", "golden"))
    p.add_argument("wavs", nargs="?")
    for o in ("nemo", "model", "cache", "reference", "tokenizer", "bounds", "visai", "sentences", "setting", "out"): p.add_argument("--" + o)
    p.add_argument("--texts", action="store_true"); a = p.parse_args()
    frames(a) if a.command == "frames" else run(a)
