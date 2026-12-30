"""Provider-free checks of gradient direction, causal alignment and the frozen pilot."""

import os
from pathlib import Path
from types import SimpleNamespace

import numpy as np
import pytest
import tinker
from training.loft.rollout_train import Example

from .conditioning import END, MARK, START, read, tokenizer


def test_exact_js_sign_and_neutral_teacher():
    from .hybrid import coefficients

    p = np.array([0.45, 0.55])
    q = np.array([0.49, 0.51])
    assert not coefficients([1, 2], np.log(p), np.log(p)).any()
    # Differentiate JS holding the teacher mixture fixed. A constant
    # baseline vanishes in expectation under the student softmax.
    target = 0.5 * (p + q)

    def loss(x):
        a = np.exp(np.log(p) + [x, 0.0])
        a /= a.sum()
        m = (a + target) * 0.5
        return 0.5 * (a @ np.log(a / m) + target @ np.log(target / m))

    w = coefficients([1, 2], np.log(p), np.log(q))
    est = -p[0] * p[1] * (w[0] - w[1])
    assert w[0] > 0 > w[1]
    assert est == pytest.approx((loss(1e-5) - loss(-1e-5)) / 2e-5, abs=1e-9)
    assert abs(coefficients([200001, 2], [-3, -1500], [-3, 0])).sum() <= 1
    with pytest.raises(ValueError):
        coefficients([1], [-1], [float("nan")])


def test_fresh_student_only_and_one_step():
    from .hybrid import Action, collect, great, update

    p = tinker.ModelInput.from_ints(START + [END])
    prefix = great(p)
    with pytest.raises(ValueError):
        great(prefix)
    e = Example(prefix, (), "mini", None, "test", 0, "repair", frozenset())
    teacher = prefix.append(tinker.EncodedTextChunk(tokens=[9876]))
    a = Action(e, teacher, 1, "full")
    calls = []

    class Future:
        def __init__(self, v):
            self.v = v

        def result(self, timeout):
            return self.v

    class Client:
        def save_weights_and_get_sampling_client(self, kind):
            calls.append("snapshot")
            return Future(self)

        def sample(self, prompt, num_samples, sampling_params):
            assert prompt is prefix and sampling_params.temperature == 1
            calls.append("sample")
            return Future(
                SimpleNamespace(
                    sequences=[
                        SimpleNamespace(
                            tokens=[2, 3], logprobs=[-2, -2], stop_reason="length"
                        )
                    ]
                )
            )

        def compute_logprobs(self, prompt, prompt_logprobs_last_n):
            assert prompt.chunks[-1].tokens == [2, 3] and prompt_logprobs_last_n == 2
            assert prompt.length == teacher.length + 2
            calls.append("score")
            return Future([None] * teacher.length + [-1.0, -3.0])

        def forward_backward(self, data, loss_fn):
            assert loss_fn == "cross_entropy"
            calls.append("backward")
            return Future(
                SimpleNamespace(
                    loss_fn_outputs=[
                        {
                            "logprobs": SimpleNamespace(
                                data=[-2.0] * d.model_input.length
                            )
                        }
                        for d in data
                    ]
                )
            )

        def optim_step(self, params):
            calls.append("step")
            return Future(SimpleNamespace(metrics={"unclipped_grad_l2:mean": 0.2}))

    client = Client()
    draws = collect(client, SimpleNamespace(get_stop_sequences=lambda: [END]), [a])
    datum, receipt = draws[0]
    assert datum.model_input.length == prefix.length + 1
    assert 9876 not in datum.loss_fn_inputs["target_tokens"].data
    weights = datum.loss_fn_inputs["weights"].data
    assert not any(weights[: prefix.length - 1]) and weights[-2] > 0 > weights[-1]
    assert receipt["stop"] == "length"
    update(client, [("final", datum)], draws)
    assert calls == ["snapshot", "sample", "score", "backward", "step"]


@pytest.mark.skipif(not os.getenv("R"), reason="requires private frozen corpus")
def test_all_fork_batches():
    from .hybrid import MIX
    from .mini_fork import course

    root = Path(os.environ["R"])
    trainer, _ = course(read(root / "cloud/initial/plan.json"))
    assert len({r["key"] for x in trainer.history for r in x}) == 30
    seen = set()
    for step in range(10):
        for branch in MIX:
            rows, actions = trainer.batch(branch, step)
            assert len(rows) == 24 and len(actions) == (3 if branch == "hybrid" else 0)
            for a in actions:
                ids = a.example.prefix.chunks[0].tokens
                assert (
                    tokenizer().decode(ids[: ids.index(END)]).endswith(MARK + "great")
                )
                assert not a.example.tokens
                assert a.teacher.length + a.limit + 1 <= 65536
                assert sum(c.type == "image" for c in a.teacher.chunks) == 2 + sum(
                    c.type == "image" for c in a.example.prefix.chunks
                )
                seen.add(a.example.source.split("/")[1])
                print(a.example.source, a.evidence, a.limit)
    assert len(seen) == 30


def test_rl_keeps_matching_config_and_lineage(tmp_path):
    from .conditioning import save
    from .mini_online import fork_input, spec

    paths = {
        k: {"path": "tinker://session/weights/loft-mini-" + v}
        for k, v in {
            "midtrain": "00593",
            "baseline": "00603",
            "hybrid": "hybrid-10",
            "replay": "replay-10",
        }.items()
    }
    save(tmp_path / "comparison.json", paths)
    for arm in ("baseline", "hybrid"):
        start = fork_input(tmp_path, arm, paths["midtrain"], paths["baseline"])
        assert start == paths[arm]["path"]
        if os.getenv("T"):
            cfg = spec(
                Path(os.environ["T"]) / "eval/panel.jsonc",
                paths["midtrain"]["path"],
                start,
                tmp_path / "data",
                tmp_path,
                arm=arm,
            )
            assert cfg["rounds"] == 4 and cfg["check_rounds"] == list(range(4))
            assert cfg["curriculum"]["groups"] == 4
    with pytest.raises(ValueError):
        fork_input(tmp_path, "baseline", paths["hybrid"], paths["baseline"])


@pytest.mark.skipif(not os.getenv("R"), reason="requires the Mini module environment")
def test_resume_and_matched_probes(tmp_path, monkeypatch):
    """If a fork stops before update two, resume from its own first receipt, then reset for the other arm."""
    import sys
    import time

    from . import mini_fork as f
    from .conditioning import save

    base, out = tmp_path / "base", tmp_path / "out"
    base.mkdir()
    out.mkdir()
    probes = [
        {
            "env": i,
            "seed": 1,
            "grade": g,
            "prefix_sha": str(i) + g,
            "tools": [],
            "n": 2,
            "stop": "length",
        }
        for i in range(3)
        for g in ("great", "plain")
    ]
    save(base / "plan.json", {"manifest": "fake-manifest"})
    save(base / "dev-0.json", {"loss": 1})
    for k in (593, 603):
        state = {"path": f"tinker://parent/weights/loft-mini-{k:05d}", "step": k}
        save(base / f"state-{k:05d}.json", state)
        save(base / f"dev-{k}.json", {"loss": 1, "reflection": {"loss": 1}})
        save(base / f"generation-{k}.json", probes)
    save(base / "complete.json", state)
    restored = []

    class Service:
        def __init__(self, display_name):
            pass

        def create_training_client_from_state_with_optimizer(self, path, base_model):
            restored.append(path)
            return SimpleNamespace(result=lambda timeout: self)

        def get_info(self):
            return SimpleNamespace(model_name=f.mini.MODEL)

        def close(self, *args, **kwargs):
            return SimpleNamespace(result=lambda timeout: None)

        def save_state(self, name, **kwargs):
            return SimpleNamespace(
                result=lambda timeout: SimpleNamespace(
                    path="tinker://fake/weights/" + name
                )
            )

    frozen = SimpleNamespace(corrective=lambda *args: iter([[]]))
    frozen.save = lambda name, x: save(frozen.out / name, x)
    frozen.probes = lambda *args: frozen.save("generation-603.json", probes)
    monkeypatch.setitem(sys.modules, "cloud_runner", frozen)
    monkeypatch.setattr(f.tinker, "ServiceClient", Service)
    monkeypatch.setattr(f.mini, "perform", lambda *args: {"loss": 0.8})

    def batch(arm, step):
        if len(restored) == 1 and step == 1:
            raise TimeoutError
        return [], []

    monkeypatch.setattr(
        f,
        "course",
        lambda plan: (
            SimpleNamespace(renderer=None, history=[[]] * 10, batch=batch),
            [],
        ),
    )
    monkeypatch.setattr(f, "update", lambda *args: {"grad": 1, "actions": []})
    args = (base, out, lambda: None, time.time() + 7200)
    with pytest.raises(TimeoutError):
        f.run(*args)
    report = f.run(*args)
    assert restored[0] == restored[2] == report["midtrain"]["path"]
    assert restored[1].endswith("/loft-mini-replay-1")
    assert len(report) == 4 and len({x["path"] for x in report.values()}) == 4
    assert f.run(*args) == report and len(restored) == 3
