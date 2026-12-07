"""Compare matched synthetic PNG baselines without writing screenshots."""
import argparse
import json
from functools import reduce

from PIL import Image, ImageChops


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline")
    parser.add_argument("candidate")
    parser.add_argument("--channel-tolerance", type=int, default=0)
    parser.add_argument("--max-changed-fraction", type=float, default=0)
    args = parser.parse_args()
    if not 0 <= args.channel_tolerance <= 255 or not 0 <= args.max_changed_fraction <= 1:
        parser.error("Tolerance must be 0–255 and max-changed-fraction must be 0–1.")

    try:
        with Image.open(args.baseline, formats=("PNG",)) as baseline, Image.open(args.candidate, formats=("PNG",)) as candidate:
            if baseline.size != candidate.size:
                parser.error(f"Image sizes differ: {baseline.size} and {candidate.size}. Use a matched device and orientation.")
            maximum_channel_delta = reduce(
                ImageChops.lighter,
                ImageChops.difference(baseline.convert("RGBA"), candidate.convert("RGBA")).split(),
            )
            changed = sum(maximum_channel_delta.histogram()[args.channel_tolerance + 1 :])
            pixels = baseline.width * baseline.height
    except (OSError, Image.DecompressionBombError) as error:
        parser.error(str(error))
    fraction = changed / pixels
    print(json.dumps({"changed_pixels": changed, "total_pixels": pixels, "changed_fraction": fraction}))
    return int(fraction > args.max_changed_fraction)


if __name__ == "__main__":
    raise SystemExit(main())
