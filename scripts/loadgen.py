#!/usr/bin/env python3
"""Steady write+read load for the migration. Standard library only.

Every successfully created code is appended to --codes-file, so after the
cutover you can prove zero data loss with scripts/verify_codes.py.

  python3 scripts/loadgen.py --url http://localhost:8090 --rps 10
"""
import argparse
import collections
import json
import threading
import time
import urllib.error
import urllib.request

stats = collections.Counter()
backends = collections.Counter()
lock = threading.Lock()


def request(method, url, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method,
                                 headers={"content-type": "application/json"})

    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *a, **kw):
            return None

    opener = urllib.request.build_opener(NoRedirect)
    try:
        with opener.open(req, timeout=5) as resp:
            return resp.status, resp.read(), resp.headers.get("X-Served-By", "?")
    except urllib.error.HTTPError as err:
        return err.code, err.read(), err.headers.get("X-Served-By", "?")
    except Exception:  # connection refused, timeout...
        return 0, b"", "none"


def one_round(base, codes_file, recent):
    status, body, served_by = request("POST", f"{base}/api/links",
                                      {"url": f"https://example.com/{time.time_ns()}"})
    with lock:
        stats[f"POST {status}"] += 1
        backends[served_by] += 1
    if status == 201:
        code = json.loads(body)["code"]
        with lock:
            codes_file.write(code + "\n")
            codes_file.flush()
            recent.append(code)
    if recent:
        status, _, _ = request("GET", f"{base}/{recent[-1]}")
        with lock:
            stats[f"GET {status}"] += 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", default="http://localhost:8090")
    ap.add_argument("--rps", type=float, default=10, help="write requests per second")
    ap.add_argument("--codes-file", default="cutover/created-codes.txt")
    args = ap.parse_args()

    recent = collections.deque(maxlen=50)
    interval = 1 / args.rps
    print(f"load -> {args.url} at {args.rps} writes/s. Ctrl-C to stop.\n")
    with open(args.codes_file, "a") as codes_file:
        last_print = time.time()
        try:
            while True:
                threading.Thread(target=one_round, args=(args.url, codes_file, recent), daemon=True).start()
                time.sleep(interval)
                if time.time() - last_print >= 1:
                    with lock:
                        line = "  ".join(f"{k}={v}" for k, v in sorted(stats.items()))
                        who = "  ".join(f"{k}={v}" for k, v in sorted(backends.items()))
                        stats.clear()
                        backends.clear()
                    print(f"{time.strftime('%H:%M:%S')}  {line}   | served_by: {who}", flush=True)
                    last_print = time.time()
        except KeyboardInterrupt:
            print(f"\nstopped. created codes are in {args.codes_file}")


if __name__ == "__main__":
    main()
