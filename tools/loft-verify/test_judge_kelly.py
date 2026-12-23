import numpy as np

from judge_kelly import merge, score_group, train


def test_repeated_prompt_and_duplicate_judge_do_not_multiply_evidence():
    rng = np.random.default_rng(5)
    x = rng.normal(0, 0.1, (13, 3, 5))
    x[:, 2] = x[:, 1]
    labels = np.arange(len(x))
    prior = np.array([0.5, 0.25, 0.25])
    scale, w = train(x, labels, prior)
    more = np.r_[np.arange(len(x)), np.zeros(10, int)]
    s2, w2 = train(x[more], labels[more], prior)
    assert np.allclose(w, w2) and np.allclose(scale, s2)
    assert np.allclose(w[1], w[2])
    assert np.isclose(w.sum(), 1)


def test_export_and_reordered_candidates():
    x = np.array([[[0.4], [0.8]], [[0.8], [0.9]], [[0.5], [0.2]]])
    model = {
        "names": ["foo", "bar"],
        "refit": {"gist": {"weights": [[0.45], [0.55]], "scale": [[0.3], [0.5]]}},
    }
    rows = [{n: {"gist": float(v)} for n, v in zip(model["names"], r[:, 0])} for r in x]
    pred = score_group(model, rows[::-1])
    for y, ref in zip(
        pred.values(), merge(x, np.array([[0.3], [0.5]]), np.array([[0.45], [0.55]]))
    ):
        assert np.allclose(y, ref[::-1])
        assert np.isclose(sum(y), 0)
