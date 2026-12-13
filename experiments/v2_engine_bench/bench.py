"""The same kernel as bench.rs: pure Python, and numpy vectorized over a node's draws.
python3 bench.py [nodes] [draws_per_node]"""
import sys
import time

import numpy as np

SEED = 42
M = (1 << 64) - 1


def splitmix(z):
    z = (z + 0x9E3779B97F4A7C15) & M
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
    return z ^ (z >> 31)


def binomial(n, p, u):
    q = 1.0 - p
    pk = 1.0
    for _ in range(n):
        pk *= q
    r = p / q
    acc, k = pk, 0
    while u >= acc and k < n:
        pk = pk * (n - k) / (k + 1) * r
        k += 1
        acc += pk
    return k


def node(nd, draws):
    s = 0
    for i in range(draws):
        h = splitmix(((nd << 32) ^ i) ^ SEED)
        h2 = splitmix(h)
        u = (h >> 11) * (1.0 / 9007199254740992.0)
        n = 1 + h2 % 60
        p = 0.002 + 0.05 * (i % 7) / 7.0
        s += binomial(n, p, u) * (i % 13 + 1)
    return s


def np_splitmix(z):
    with np.errstate(over="ignore"):
        z = z + np.uint64(0x9E3779B97F4A7C15)
        z = (z ^ (z >> np.uint64(30))) * np.uint64(0xBF58476D1CE4E5B9)
        z = (z ^ (z >> np.uint64(27))) * np.uint64(0x94D049BB133111EB)
        return z ^ (z >> np.uint64(31))


def np_node(nd, draws):
    i = np.arange(draws, dtype=np.uint64)
    h = np_splitmix((np.uint64(nd) << np.uint64(32)) ^ i ^ np.uint64(SEED))
    h2 = np_splitmix(h)
    u = (h >> np.uint64(11)).astype(np.float64) * (1.0 / 9007199254740992.0)
    n = (np.uint64(1) + h2 % np.uint64(60)).astype(np.int64)
    p = 0.002 + 0.05 * (i % np.uint64(7)).astype(np.float64) / 7.0
    q = 1.0 - p
    pk = np.ones(draws)
    for j in range(60):                    # (1-p)^n by repeated multiplication
        pk = np.where(j < n, pk * q, pk)
    r = p / q
    acc, k = pk.copy(), np.zeros(draws, dtype=np.int64)
    for _ in range(60):
        go = (u >= acc) & (k < n)
        if not go.any():
            break
        pk = np.where(go, pk * (n - k) / (k + 1) * r, pk)
        k = k + go
        acc = np.where(go, acc + pk, acc)
    return int((k * (i % np.uint64(13) + np.uint64(1)).astype(np.int64)).sum())


if __name__ == "__main__":
    nodes = int(sys.argv[1]) if len(sys.argv) > 1 else 50
    draws = int(sys.argv[2]) if len(sys.argv) > 2 else 1000
    for name, f in (("python", node), ("numpy", np_node)):
        t0 = time.perf_counter()
        s = sum(f(nd, draws) for nd in range(nodes)) & M
        dt = time.perf_counter() - t0
        print(f"{name} draws={nodes * draws} checksum={s} secs={dt:.3f} "
              f"ns/draw={dt * 1e9 / (nodes * draws):.1f}")
