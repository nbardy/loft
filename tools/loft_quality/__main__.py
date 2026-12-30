import argparse
from pathlib import Path

from .prepare import prepare


def main():
    parser = argparse.ArgumentParser(description="Offline Loft quality replay")
    commands = parser.add_subparsers(dest="verb", required=True)
    for cmd, args in [
        ("prepare", "trial output"),
        ("build", "trial stdlib reviews output"),
        ("check", "output"),
        ("inventory", "vault output"),
    ]:
        sub = commands.add_parser(cmd)
        for name in args.split():
            sub.add_argument(name, type=Path)
    a = parser.parse_args()
    match a.verb:
        case "prepare":
            prepare(a.trial, a.output)
        case "build":
            from .build import build

            build(a.trial, a.stdlib, a.reviews, a.output)
        case "check":
            from .batches import check

            check(a.output)
        case "inventory":
            from .inventory import inventory

            inventory(a.vault, a.output)


if __name__ == "__main__":
    main()
