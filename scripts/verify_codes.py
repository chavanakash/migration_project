#!/usr/bin/env python3
"""Prove zero data loss: every code that loadgen.py saw created must still resolve.

  python3 scripts/verify_codes.py --url http://localhost:8090
"""
import argparse
import concurrent.futures
import urllib.error
import urllib.request


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **kw):
        return None


opener = urllib.request.build_opener(NoRedirect)


def check(base, code):
    try:
        with opener.open(f"{base}/{code}", timeout=5) as resp:
            return code, resp.status
    except urllib.error.HTTPError as err:
        return code, err.code
    except Exception:
        return code, 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", default="http://localhost:8090")
    ap.add_argument("--codes-file", default="cutover/created-codes.txt")
    args = ap.parse_args()

    codes = sorted({c.strip() for c in open(args.codes_file) if c.strip()})
    with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
        results = list(pool.map(lambda c: check(args.url, c), codes))

    missing = [c for c, status in results if status != 302]
    print(f"checked {len(codes)} codes: {len(codes) - len(missing)} OK, {len(missing)} missing")
    for code in missing[:20]:
        print("  missing:", code)
    raise SystemExit(1 if missing else 0)


if __name__ == "__main__":
    main()
