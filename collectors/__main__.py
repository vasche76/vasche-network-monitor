"""Run explicitly with python3 -m collectors. Nothing is installed."""

import argparse
import sys
import time

from .runner import EXPECTED, prepare


class Parser(argparse.ArgumentParser):
    def error(self, message):
        # Even invalid arguments may contain personal data.
        self.print_usage(sys.stderr)
        self.exit(2, "Invalid options. Use --help for usage.\n")


def main(argv=None):
    parser = Parser(description="Read-only collectors for Vasche Network Monitor.",
                    allow_abbrev=False)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--demo", action="store_true", help="use synthetic data offline")
    mode.add_argument("--config", metavar="FILE", help="trusted local JSON source list")
    parser.add_argument("--output", required=True, metavar="FILE",
                        help="dedicated .json file outside this checkout")
    parser.add_argument("--watch", type=int, metavar="SECONDS",
                        help="repeat in the foreground every 30 to 86400 seconds")
    opts = parser.parse_args(argv)
    if opts.watch is not None and not 30 <= opts.watch <= 86400:
        parser.error("interval")
    try:
        update = prepare(opts.config, opts.output)
        while True:
            failed = update(opts.watch)
            if failed:
                print("Missing or stale data for " + ", ".join(failed), file=sys.stderr)
            if opts.watch is None:
                return 1 if failed else 0
            time.sleep(opts.watch)
    except KeyboardInterrupt:
        return 130
    except EXPECTED:
        print("Check configuration, file permissions and output destination.", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
