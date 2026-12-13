// One season's keyed binomial draws (OVERALL_DESIGN §5.1, §5.3): the step's hot loop.
// Every implementation computes the same draws and must print the same checksum.
// rustc -O bench.rs && ./bench [nodes] [draws_per_node] [threads]
use std::env;
use std::thread;

const SEED: u64 = 42;

#[inline]
fn splitmix(mut z: u64) -> u64 {
    z = z.wrapping_add(0x9E3779B97F4A7C15);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
    z ^ (z >> 31)
}

#[inline]
fn binomial(n: u64, p: f64, u: f64) -> u64 {
    // inverse CDF by the pmf recurrence; (1-p)^n by repeated multiplication (no pow),
    // so every language gets the same bits
    let q = 1.0 - p;
    let mut pk = 1.0;
    for _ in 0..n { pk *= q; }
    let r = p / q;
    let mut acc = pk;
    let mut k = 0;
    while u >= acc && k < n {
        pk = pk * ((n - k) as f64) / ((k + 1) as f64) * r;
        k += 1;
        acc += pk;
    }
    k
}

fn node(nd: u64, draws: u64) -> u64 {
    let mut sum = 0u64;
    for i in 0..draws {
        let h = splitmix(((nd << 32) ^ i) ^ SEED);
        let h2 = splitmix(h);
        let u = ((h >> 11) as f64) * (1.0 / 9007199254740992.0);
        let n = 1 + h2 % 60;
        let p = 0.002 + 0.05 * ((i % 7) as f64) / 7.0;
        sum = sum.wrapping_add(binomial(n, p, u) * (i % 13 + 1));
    }
    sum
}

fn main() {
    let a: Vec<u64> = env::args().skip(1).map(|s| s.parse().unwrap()).collect();
    let nodes = *a.get(0).unwrap_or(&5000);
    let draws = *a.get(1).unwrap_or(&1000);
    let threads = *a.get(2).unwrap_or(&1);
    let t0 = std::time::Instant::now();
    let hs: Vec<_> = (0..threads).map(|t| thread::spawn(move || {
        let mut s = 0u64;
        let mut nd = t;
        while nd < nodes { s = s.wrapping_add(node(nd, draws)); nd += threads; }
        s
    })).collect();
    let sum = hs.into_iter().fold(0u64, |s, h| s.wrapping_add(h.join().unwrap()));
    let dt = t0.elapsed().as_secs_f64();
    println!("rust threads={} draws={} checksum={} secs={:.3} ns/draw={:.1}",
             threads, nodes * draws, sum, dt, dt * 1e9 / (nodes * draws) as f64);
}
