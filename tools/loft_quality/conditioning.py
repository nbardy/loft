"""Shared live prompt and hindsight labels. No provider requests."""

from __future__ import annotations

import hashlib
import json
from dataclasses import asdict, dataclass, fields
from functools import cache
from pathlib import Path

LEVELS = ("bad", "okay", "good", "great")
PATHS = {
    "generate": "Create a finished scene from the brief in an empty workspace.",
    "correct": "Improve the current scene after inspecting the draft. Preserve what works.",
    "iterate": "Build a rough first draft, inspect the render, then revise it into a finished scene.",
}
MODES = ("plain", "quality", "axes")
MARK = "Session quality note: "
START = [200002, 200004]
END = 200010
USER_ID = 200000


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs), "duplicate JSON key")
    return obj


def invalid(token):
    raise ValueError("invalid JSON number " + token)


def loads(text):
    return json.loads(text, object_pairs_hook=unique, parse_constant=invalid)


def read(path):
    return loads(Path(path).read_bytes())


def encode(obj):
    return json.dumps(obj, ensure_ascii=False, allow_nan=False, sort_keys=True, separators=(",", ":"))


def sha(data):
    return hashlib.sha256(data).hexdigest()


def file_sha(path):
    with Path(path).open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def save(path, obj):
    with Path(path).open("x") as f:
        f.write(json.dumps(obj, ensure_ascii=False, allow_nan=False, indent=2) + "\n")


@dataclass(frozen=True)
class Profile:
    overall: str
    brief: str
    geometry: str
    materials: str
    lighting: str
    composition: str

    def __post_init__(self):
        for k, v in asdict(self).items():
            require(v in LEVELS, f"invalid {k} level {v!r}")

    @classmethod
    def uniform(cls, level):
        return cls(**{f.name: level for f in fields(cls)})


@dataclass(frozen=True)
class Review:
    image_id: str
    ratings: Profile
    strength: str
    weakness: str
    reviewer: str

    @classmethod
    def parse(cls, raw):
        obj = cls(**{**raw, "ratings": Profile(**raw["ratings"])})
        for s in (obj.strength, obj.weakness, obj.reviewer, obj.image_id):
            require(isinstance(s, str) and 0 < len(s.strip()) <= 600, "empty or overlong review")
        return obj


def instruction(path, profile, mode="quality"):
    require(path in PATHS and mode in MODES, "unknown path or conditioning")
    lines = [PATHS[path]]
    if mode != "plain":
        lines.append(MARK + profile.overall)
    if mode == "axes":
        lines.append(
            "Visual attributes: "
            + ", ".join(f"{k}={v}" for k, v in asdict(profile).items() if k != "overall")
        )
    return "\n".join(lines)


@cache
def tokenizer():
    from tml_renderers.tokenizers import H200kBaseChatTokenizer

    return H200kBaseChatTokenizer()


def apply_condition(prefix, path, profile, mode="quality"):
    """Apply to the untouched prefix. The same function runs in training and sampling."""
    import tinker

    chunks = list(prefix.chunks)
    require(chunks and chunks[0].type == "encoded_text", "expected system message")
    ids = chunks[0].tokens
    require(ids[:2] == START and END in ids, "not a TML V0 system prefix")
    stop = ids.index(END)
    head = tokenizer().decode(ids[2:stop])
    require(MARK not in head and not any(s in head for s in PATHS.values()), "already conditioned")
    # Splice only this field. Retokenizing tool replies would change archived action boundaries.
    extra = tokenizer().encode_ordinary("\n\n" + instruction(path, profile, mode))
    chunks[0] = tinker.EncodedTextChunk(tokens=ids[:stop] + list(extra) + ids[stop:])
    return tinker.ModelInput(chunks=chunks)


def sampling_prefix(prefix, path="generate", quality="great", mode="quality", max_output=32768):
    require(quality in ("good", "great"), "request good or great at rollout time")
    out = apply_condition(prefix, path, Profile.uniform(quality), mode)
    require(0 < max_output <= 32768 and out.length + max_output <= 65536, "adjust sampling budget")
    return out


def relabel(original_prefix, path, review, tokens, mode="quality"):
    """SFT only. Never attach behavior logprobs sampled with a different prefix."""
    prefix = apply_condition(original_prefix, path, review.ratings, mode)
    require(0 < len(tokens) <= 32768 and prefix.length + len(tokens) <= 65536, "action exceeds limit")
    return prefix, list(tokens)
