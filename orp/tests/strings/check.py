"""Run the shared Strings fixture on a POCC target."""

import argparse
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from run_module import run_module


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("risc5", "cortexm", "host"), nargs="?", default="risc5")
    args = parser.parse_args()
    source = Path(__file__).with_name("StringsTest.Mod")
    output = run_module(args.target, source.stem, source.read_text())
    assert "StringsTest PASS" in output, output
    print(f"StringsTest PASS ({args.target})")


if __name__ == "__main__":
    main()
