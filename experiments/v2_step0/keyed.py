"""Keyed randomness (OVERALL_DESIGN §5.1): every draw is a pure function of its key.

There is no shared stream. A draw is R(key...), so asking twice gives the same answer,
and adding a draw for one purpose never shifts another.
"""
import hashlib
import math


def h64(*key):
    """A fixed 64-bit hash of a key tuple."""
    data = repr(key).encode()
    return int.from_bytes(hashlib.blake2b(data, digest_size=8).digest(), "big")


def uniform(*key):
    """A uniform float in [0, 1) for this key."""
    return (h64(*key) >> 11) / float(1 << 53)


def _invert(u, pmf, lo, hi):
    """Smallest k in [lo, hi] whose CDF reaches u."""
    acc = 0.0
    for k in range(lo, hi + 1):
        acc += pmf(k)
        if u < acc:
            return k
    return hi


def binomial(n, p, *key):
    """Binomial(n, p) by inverse CDF on one keyed uniform."""
    if n <= 0 or p <= 0.0:
        return 0
    if p >= 1.0:
        return n
    lp, lq = math.log(p), math.log1p(-p)

    def pmf(k):
        return math.exp(math.lgamma(n + 1) - math.lgamma(k + 1) - math.lgamma(n - k + 1)
                        + k * lp + (n - k) * lq)
    return _invert(uniform("binom", n, p, *key), pmf, 0, n)


def hypergeom(total, good, draws, *key):
    """How many of `draws` taken without replacement from `total` items are among `good`."""
    if draws <= 0 or good <= 0:
        return 0
    if good >= total:
        return draws
    if draws >= total:
        return good
    lo, hi = max(0, draws - (total - good)), min(good, draws)

    def lc(a, b):
        return math.lgamma(a + 1) - math.lgamma(b + 1) - math.lgamma(a - b + 1)
    denom = lc(total, draws)

    def pmf(k):
        return math.exp(lc(good, k) + lc(total - good, draws - k) - denom)
    return _invert(uniform("hyper", total, good, draws, *key), pmf, lo, hi)


class KeyedPerm:
    """A keyed pseudo-random permutation of range(n), never stored (a Feistel cipher
    with cycle walking). perm(i) and inv(j) are both O(1) expected."""

    ROUNDS = 4

    def __init__(self, n, *key):
        self.n = n
        self.key = key
        bits = max(2, (max(n - 1, 1)).bit_length())
        bits += bits % 2
        self.half = bits // 2
        self.mask = (1 << self.half) - 1

    def _f(self, r, x):
        return h64("perm", self.key, r, x) & self.mask

    def _enc(self, x):
        left, right = x >> self.half, x & self.mask
        for r in range(self.ROUNDS):
            left, right = right, left ^ self._f(r, right)
        return (left << self.half) | right

    def _dec(self, y):
        left, right = y >> self.half, y & self.mask
        for r in reversed(range(self.ROUNDS)):
            left, right = right ^ self._f(r, left), left
        return (left << self.half) | right

    def perm(self, i):
        assert 0 <= i < self.n
        x = self._enc(i)
        while x >= self.n:
            x = self._enc(x)
        return x

    def inv(self, j):
        assert 0 <= j < self.n
        x = self._dec(j)
        while x >= self.n:
            x = self._dec(x)
        return x
