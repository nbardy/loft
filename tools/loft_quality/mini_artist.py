"""Mini art direction for tool sessions and matched first-action sampling."""

from training.loft.tinker import Tinker
from training.loft.types import Generate, Improve

from .conditioning import (
    END,
    MARK,
    Profile,
    instruction,
    require,
    sampling_prefix,
    sha,
    tokenizer,
)


class ConditionedArtist(Tinker):
    """The online learner calls messages for both initial generation and tool history."""

    def messages(self, group):
        system, *rest = super().messages(group)
        match group.task:
            case Generate():
                path = "generate"
            case Improve():
                path = "correct"
            case _:
                raise ValueError("Mini experiment covers Generate and Improve only")
        require(MARK not in system["content"], "duplicate conditioning")
        suffix = instruction(path, Profile.uniform("great"))
        return [dict(system, content=system["content"] + "\n\n" + suffix), *rest]


def probes(trial, pilot):
    from .batches import groups
    from .build import blank, template
    from .prepare import candidates

    held = groups(pilot / "pilot-release", "eval", "quality")
    ids = template(trial)
    for row in candidates(trial):
        env = row["source_group"]
        if env not in held:
            continue
        original = blank(ids, row)
        for mode in ("plain", "quality"):
            prefix = sampling_prefix(
                original, quality="great", mode=mode, max_output=8192
            )
            tokens = prefix.chunks[0].tokens
            head = tokenizer().decode(tokens[2 : tokens.index(END)])
            require(head.count(MARK) == int(mode == "quality"), "wrong prefix")
            if mode == "quality":
                require(head.endswith(MARK + "great"), "missing requested grade")
            yield env, mode, prefix


def sample(client, trial, pilot, destination):
    import tinker
    from funds import save
    from inkling_vl_sft_run import build_tinker_vl_renderer

    from .mini_data import MODEL

    renderer, _, _ = build_tinker_vl_renderer(MODEL)
    sampler = client.save_weights_and_get_sampling_client(kind="snapshot").result(
        timeout=150
    )
    destination.mkdir(exist_ok=True)
    work = []
    for env, mode, prefix in probes(trial, pilot):
        path = destination / (env + "-" + mode + ".json")
        if path.exists():
            continue
        params = tinker.SamplingParams(
            max_tokens=8192,
            seed=71230,
            temperature=1.0,
            stop=renderer.get_stop_sequences(),
        )
        work.append(
            (
                path,
                prefix,
                sampler.sample(prompt=prefix, num_samples=1, sampling_params=params),
            )
        )
    for path, prefix, future in work:
        (seq,) = future.result(timeout=240).sequences
        msg, finish = renderer.parse_response(list(seq.tokens))
        tools = [c.function.name for c in msg.get("tool_calls", [])]
        save(
            path,
            {
                "prefix_sha": sha(prefix.model_dump_json().encode()),
                "tokens": list(seq.tokens),
                "stop": str(finish),
                "tools": tools,
                "seed": 71230,
            },
        )
    require(len(list(destination.glob("*.json"))) == 6, "missing matched generation")
