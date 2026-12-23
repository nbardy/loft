import numpy as np

from judge_risk import robust, transform


def test_kl_ignores_absent_judge_and_preserves_sign():
    d = np.array([[0.1, 0.1, -2.0], [0.15, -0.1, 9.0], [0.1, -0.1, 100.0]])
    w = np.array([0.5, 0.5, 0.0])
    small = robust(d, w, 0.02)
    assert np.isfinite(small).all()
    assert np.isclose(small[0], 0.1)
    assert 0 < small[1] < 0.025
    assert small[2] == 0
    assert np.allclose(robust(-d, w, 0.02), -small)
    assert np.all(np.abs(robust(d, w, 0.1)) <= np.abs(small) + 1e-12)


def test_margin_mapping_preserves_raw_advantage():
    x = np.array([[0.5, 0.9], [0.6, 0.4], [0.2, 0.6]])
    w = np.array([0.3, 0.7])
    for name, m in transform(x, w):
        assert np.allclose(m, -m.T)
        if name == "Baseline":
            assert np.allclose(m.mean(1), x @ w - (x @ w).mean())


def test_blind_votes_keep_direction_and_missing_axis():
    from judge_ratings import join

    keys = [
        {
            "key": "s4-0",
            "task": {"kind": "edit"},
            "pair": [
                {"score": 0.4, "axes": {"command": 0.9}},
                {"score": 0.7, "axes": {"command": 0.5}},
            ],
        }
    ]
    votes = [
        {
            "key": "s4-0",
            "ratings": {
                "Instruction match": "Slight A",
                "Overall": "Strong B",
                "Originality": "Tie",
                "Mood": "Cannot tell",
            },
        }
    ]
    command, overall, originality = join(keys, votes)
    assert command["human"] == 1 and command["axis_gap"] > 0
    assert overall["human"] == -2 and overall["reward_gap"] < 0
    assert originality["human"] == 0 and originality["axis_gap"] is None
