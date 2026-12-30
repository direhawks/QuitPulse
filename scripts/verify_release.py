"""Compare the release download with the artifact that passed CI."""
from pathlib import Path
import sys


def verify(tested, downloaded):
    first, second = Path(tested), Path(downloaded)
    if first.samefile(second) or first.stat().st_size == 0:
        raise ValueError("Provide two separate, nonempty files")
    with first.open("rb") as a, second.open("rb") as b:
        while True:
            block = a.read(1024 * 1024)
            if block != b.read(1024 * 1024):
                raise ValueError("Release content mismatch")
            if not block:
                return


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("Usage: verify_release.py TESTED DOWNLOAD")
    verify(*sys.argv[1:])
    print("Release verified")

