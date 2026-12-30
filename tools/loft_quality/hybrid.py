"""Conditioned Mini replay and sampled, anchored self-distillation on the same projects."""

import gzip
import json
import math
import random
from dataclasses import dataclass, replace

import numpy as np
import tinker
from training.loft.rollout_train import extend, make_datum

from .batches import datum as artist
from .batches import groups
from .build import WEIGHTS
from .conditioning import END, MARK, encode, file_sha, read, require, sha, tokenizer

LIMIT = 65536
HORIZON = 16384
# Artist, student-action JS budget, visual critic, historical replay.
MIX = {"replay": (0.80, 0.0, 0.10, 0.10), "hybrid": (0.60, 0.20, 0.10, 0.10)}
VIEWS = ("final", "correction", "revision")


@dataclass(frozen=True)
class Action:
    example: object
    teacher: tinker.ModelInput
    seed: int
    evidence: str

    @property
    def limit(self):
        return min(HORIZON, LIMIT - self.teacher.length - 1)


def great(prefix):
    # The plain export already contains the task instruction. Never reuse an
    # observed grade or attach old behavior probabilities after relabeling.
    first, *rest = prefix.chunks
    ids = first.tokens
    end = ids.index(END)
    require(MARK not in tokenizer().decode(ids[:end]), "expected plain input")
    suffix = list(tokenizer().encode_ordinary("\n" + MARK + "great"))
    return tinker.ModelInput(
        chunks=[tinker.EncodedTextChunk(tokens=ids[:end] + suffix + ids[end:]), *rest]
    )


def make_action(renderer, example, reviews, seed):
    student = great(example.prefix)
    message, stop = renderer.parse_response(list(example.tokens))
    tools = [
        (c.function.name, json.loads(c.function.arguments))
        for c in message.get("tool_calls", [])
    ]
    require(
        str(stop) == "stop_sequence" and tools and tools[-1][0] == "render",
        "invalid repair",
    )
    content = [
        {
            "type": "text",
            "text": "Private reference only. Predict the next action in the actual workspace. "
            "These alternative actions have not been executed.",
        }
    ]
    for stage, (image, label) in zip(("Draft", "Revised"), reviews, strict=True):
        review = {k: label[k] for k in ("ratings", "strength", "weakness")}
        content += [
            {"type": "text", "text": stage + " review: " + encode(review)},
            {"type": "image", "image": str(image)},
        ]
    # Reserve the whole sampling horizon when possible. Never slice a tool JSON string.
    inserts = [
        (name, {k: v for k, v in args.items() if k != "old"}) for name, args in tools
    ]
    for form, text in (
        ("full", encode(tools)),
        ("without old edit text", encode(inserts)),
        ("reviews only", ""),
    ):
        end = {
            "type": "text",
            "text": f"Verified alternative ({form}) {text}\nContinue from the actual state.",
        }
        extra = renderer.build_generation_prompt(
            [{"role": "user", "content": content + [end]}], effort=0.0
        )
        q = tinker.ModelInput(chunks=[*student.chunks, *extra.chunks])
        action = Action(replace(example, prefix=student, tokens=()), q, seed, form)
        if action.limit == HORIZON or form == "reviews only":
            require(action.limit >= 2048, "insufficient room after teacher evidence")
            return action


def replay_schedule(rows):
    # One window per historical source, sampled without replacement by source key.
    rng = random.Random(71230)
    held = {r["key"] for r in rows if r["split"] == "dev"}
    result = [[] for _ in range(10)]
    for name in ("v2", "pass2_vl_stdlib", "pass3_code"):
        choices = {}
        for r in rows:
            if (
                r["split"] == "train"
                and r["source"] == name
                and r["key"] not in held
                and r["n"] <= 16384
                and r["k"] >= 1024
            ):
                choices.setdefault(r["key"], r)
        for batch, row in zip(
            result, rng.sample(list(choices.values()), 10), strict=True
        ):
            held.add(row["key"])
            batch.append(row)
    return result


class Course:
    def __init__(self, renderer, rows):
        from . import mini

        self.renderer = renderer
        self.history = replay_schedule(rows)
        pilot = mini.PILOT
        folder = pilot / "pilot-release"
        self.quality = groups(folder, "train", "quality")
        self.plain = groups(folder, "train", "plain")
        self.order = sorted(self.quality)
        random.Random(71).shuffle(self.order)
        require(
            len(self.order) == 30 and self.quality.keys() == self.plain.keys(),
            "incorrect training groups",
        )
        require(
            file_sha(pilot / "pilot.jsonl")
            == read(folder / "manifest.json")["review_sha256"],
            "reviews changed",
        )

        def by_id(path):
            with path.open() as f:
                return {r["image_id"]: r for r in map(json.loads, f)}

        cards = by_id(pilot / "review/requests.jsonl")
        labels = by_id(pilot / "pilot.jsonl")
        pairs = read(pilot / "review/pairs.private.json")
        self.reviews = {}
        for name in self.order:
            reviewed = []
            for key in pairs[name]:
                card = cards[key]
                path = pilot / "review" / card["image"]
                require(path.name == key + ".webp" and path.is_file(), "missing frame")
                reviewed.append((path, labels[key], card))
            require(
                len(reviewed) == 2
                and all(
                    reviewed[0][2][k] == reviewed[1][2][k] for k in ("brief", "taste")
                ),
                "wrong pair",
            )
            self.reviews[name] = reviewed
        with gzip.open(folder / "train-quality.jsonl.gz") as f:
            for row in map(json.loads, f):
                name, kind = row["source_group"], row["kind"]
                require(
                    row["review_id"] == pairs[name][int(kind != "draft")]
                    and self.quality[name][kind].tokens
                    == self.plain[name][kind].tokens,
                    "mismatched evidence",
                )

    def batch(self, branch, step):
        from . import mini

        a, js, judge, history = MIX[branch]
        batch, actions = [], []
        require(0 <= step < 10, "unknown corrective step")
        for i, name in enumerate(self.order[3 * step : 3 * step + 3]):
            for kind, weight in WEIGHTS.items():
                batch.append((kind, artist(self.quality[name][kind], a * weight / 3)))
            reviews = self.reviews[name]
            for stage, (_, label, card) in zip(
                ("judge_draft", "judge_revised"), reviews, strict=True
            ):
                batch.append(
                    (stage, mini.critic(self.renderer, card, label, judge / 6))
                )
            if js:
                actions.append(
                    make_action(
                        self.renderer,
                        self.plain[name][VIEWS[i]],
                        [(p, r) for p, r, _ in reviews],
                        71230 + 3 * step + i,
                    )
                )
        for row in self.history[step]:
            batch.append(("replay", mini.load(row, row["k"] * 3 / history)))
        require(
            len(batch) == 24
            and math.isclose(
                sum(sum(d.loss_fn_inputs["weights"].data) for _, d in batch),
                1 - js,
                abs_tol=1e-5,
            ),
            "supervised normalization",
        )
        return batch, actions


def coefficients(ids, student, informed):
    p, q = (np.asarray(x, dtype=np.float64) for x in (student, informed))
    require(
        len(ids) > 0
        and p.shape == q.shape == (len(ids),)
        and np.isfinite([p, q]).all()
        and max(p.max(), q.max()) <= 0,
        "invalid action scores",
    )
    # Reference is the current frozen snapshot, so mu=p. The detached target
    # is (mu+q)/2 in probability space. Signed CE follows sampled JS descent.
    ratio = np.logaddexp(0.0, q - p) - math.log(2.0)
    js = 0.5 * (np.logaddexp(0.0, ratio) - math.log(2.0))
    # Choose the next weight from the past only, including the tool decision.
    scale = 1 / 16
    mask = []
    for token in ids:
        mask.append(scale)
        if token >= 200000:
            scale = 1.0 if token in (200001, 200049) else 1 / 16
    raw = js * mask * (32 / len(ids))
    # Bound large outliers without inflating weak or exactly neutral teachers.
    return raw / max(1.0, float(np.abs(raw).sum()))


def distill(action, sequence, raw, mass):
    ids = tuple(sequence.tokens)
    n = len(ids)
    require(
        0 < n <= action.limit and all(type(x) is int and x >= 0 for x in ids),
        "invalid student action",
    )
    require(
        raw is not None and len(raw) == action.teacher.length + n,
        "teacher suffix alignment",
    )
    w = mass * coefficients(ids, sequence.logprobs, raw[-n:])
    e = replace(action.example, tokens=ids)
    data = make_datum(e, 0.0)
    # CE row prefix.length - 1 predicts the first student token. Teacher chunks
    # never enter this datum, including for truncated or unsuccessful attempts.
    inputs = dict(data.loss_fn_inputs)
    weights = np.zeros(data.model_input.length, dtype=np.float32)
    weights[e.prefix.length - 1 :] = w
    inputs["weights"] = tinker.TensorData.from_numpy(weights)
    receipt = {
        "source": e.source,
        "seed": action.seed,
        "n": n,
        "limit": action.limit,
        "stop": str(sequence.stop_reason),
        "evidence": action.evidence,
        "prefix_sha": sha(e.prefix.model_dump_json().encode()),
        "teacher_sha": sha(action.teacher.model_dump_json().encode()),
        "action_sha": sha(encode(ids).encode()),
        "positive": float(w[w > 0].sum()),
        "negative": float(-w[w < 0].sum()),
    }
    return tinker.Datum(model_input=data.model_input, loss_fn_inputs=inputs), receipt


def collect(client, renderer, actions):
    # No model update between snapshot, generation and teacher scoring.
    sampler = client.save_weights_and_get_sampling_client(kind="snapshot").result(
        timeout=360
    )
    draws = [
        sampler.sample(
            prompt=a.example.prefix,
            num_samples=1,
            sampling_params=tinker.SamplingParams(
                temperature=1.0,
                top_p=1.0,
                top_k=-1,
                seed=a.seed,
                max_tokens=a.limit,
                stop=renderer.get_stop_sequences(),
            ),
        )
        for a in actions
    ]
    pending = []
    for a, draw in zip(actions, draws, strict=True):
        (seq,) = draw.result(timeout=1350).sequences
        require(
            0 < len(seq.tokens) <= a.limit and seq.logprobs is not None,
            "missing student scores",
        )
        future = sampler.compute_logprobs(
            extend(a.teacher, seq.tokens), prompt_logprobs_last_n=len(seq.tokens)
        )
        pending.append((a, seq, future))
    return [
        distill(a, s, f.result(timeout=600), MIX["hybrid"][1] / len(actions))
        for a, s, f in pending
    ]


def update(client, batch, draws):
    # One optimizer update for all objectives. Signed JS coefficients are not
    # ordinary CE target probabilities and must not enter the reported NLL.
    records = []
    part = []
    positions = 0

    def backward():
        result = client.forward_backward(
            [d for _, d in part], loss_fn="cross_entropy"
        ).result(timeout=360)
        for (kind, data), out in zip(part, result.loss_fn_outputs, strict=True):
            w = np.asarray(data.loss_fn_inputs["weights"].data)
            lp = np.asarray(out["logprobs"].data)
            require(
                w.shape == lp.shape and np.isfinite(lp[w != 0]).all(),
                "bad scored update",
            )
            records.append(
                {
                    "role": kind,
                    "n": len(lp),
                    "mass": float(abs(w).sum()),
                    "loss": float(-w[w != 0] @ lp[w != 0]),
                }
            )

    for entry in batch + [("distill", d) for d, _ in draws]:
        n = entry[1].model_input.length
        if positions + n > 131072:
            backward()
            part, positions = [], 0
        part.append(entry)
        positions += n
    backward()
    opt = client.optim_step(
        tinker.AdamParams(
            learning_rate=2e-5, beta1=0.9, beta2=0.95, eps=1e-8, grad_clip_norm=1.0
        )
    ).result(timeout=120)
    grad = float(opt.metrics["unclipped_grad_l2:mean"])
    require(0 < grad < 50, "abnormal gradient")
    return {"rows": records, "actions": [r for _, r in draws], "grad": grad, "lr": 2e-5}
