"""Analytical v2 resource budget; not a simulator benchmark.

Run: python3 experiments/v2_step0/resource_budget.py [--json]
All timing, packing, occupancy and compression inputs are assumptions documented in
OVERALL_DESIGN.md section 13. Decimal MB/GB; binary MiB only for cache allocations.
"""
import argparse
import json

MIB = 1024 ** 2
PROFILES = {
    "baseline": dict(nodes=5000, pairs=20000, bins_per_pair=64, groups_per_node=16,
                     retained=50000, departure_bytes=40_000_000),
    "stress": dict(nodes=10000, pairs=40000, bins_per_pair=128, groups_per_node=32,
                   retained=200000, departure_bytes=160_000_000),
}


def calculate(p):
    n, links, retained = p["nodes"], p["pairs"], p["retained"]
    bins = links * p["bins_per_pair"]
    packed = {
        "books": n * 3000 * 8,
        "origin_groups": n * p["groups_per_node"] * 256,
        "flow_bins": bins * 192,
        "fate_edges": bins * 2 * 32,
        "departure_tables": p["departure_bytes"],
        "people": retained * 512,
        "households": (retained // 2) * 160,
        "relations": retained * 6 * 16,
        "hot_facts": retained * 12 * 64,
        "pending_events": n * 64 * 32,
    }
    total = sum(packed.values())
    # 50% allowance for indexes/allocators; bounded DB cache and snapshot buffers.
    ram = total * 1.5 + 512 * MIB + 32 * MIB
    # History assumes 300 years, average retained population half the final count.
    facts = (retained / 2) * 300 * 2 * 64
    causes = n * 4 * 300 * 2 * 64
    commands = 100000 * 128
    # Hot facts are a cache of the durable fact journal, not a second disk copy.
    snapshot = total - packed["hot_facts"]
    raw_history = facts + causes + commands
    def live_save(compression):
        # 25% allowance for SQLite pages, B-trees and indexes after compression.
        return 1.25 * (snapshot + raw_history) / compression
    save = live_save(2)
    # Current generation + one previous snapshot; another for building a new one;
    # WAL capped operationally at one encoded snapshot; full DB copy for VACUUM.
    snapshot_disk = 1.25 * snapshot / 2
    retained_save = save + snapshot_disk
    maintenance_peak = 2 * retained_save + 2 * snapshot_disk
    rule_calls = n * 240 * 12
    draws = n * 1000  # ENGINE_OPTIONS.md workload; 55 ns measured only for its kernel.
    entity_cpu = retained * 2e-6
    transfer_cpu = links * 0.25 * 2e-6
    group_cpu = n * p["groups_per_node"] * 0.2e-6
    def season_seconds(rule_ns, draw_ns):
        return (rule_calls * rule_ns * 1e-9 + draws * draw_ns * 1e-9
                + entity_cpu + transfer_cpu + group_cpu) / 4 + 0.025
    nominal = season_seconds(100, 55)
    slow = season_seconds(1000, 550)
    return {
        "inputs": p,
        "packed_bytes": packed,
        "packed_total_bytes": total,
        "resident_budget_bytes": ram,
        "snapshot_raw_bytes": snapshot,
        "history_raw_bytes": raw_history,
        "facts_raw_bytes": facts,
        "causes_raw_bytes": causes,
        "commands_raw_bytes": commands,
        "live_save_2x_bytes": save,
        "live_save_uncompressed_bytes": live_save(1),
        "save_with_previous_snapshot_bytes": retained_save,
        "maintenance_peak_2x_bytes": maintenance_peak,
        "rule_calls_per_season": rule_calls,
        "draws_per_season": draws,
        "season_seconds_100ns": nominal,
        "years_per_second_100ns": 1 / (4 * nominal),
        "season_seconds_1000ns": slow,
        "years_per_second_1000ns": 1 / (4 * slow),
        "raw_snapshot_MB_per_second_at_15s": snapshot / 15 / 1e6,
        "minimum_snapshot_seconds_at_100_MBps": snapshot / 1e8,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json", action="store_true")
    opts = parser.parse_args()
    results = {name: calculate(p) for name, p in PROFILES.items()}
    if opts.json:
        print(json.dumps(results, indent=2))
        return
    for name, r in results.items():
        print(name)
        for key, value in r["packed_bytes"].items():
            print(f"  {key:24s} {value / 1e6:9.2f} MB")
        for key in ("packed_total_bytes", "resident_budget_bytes", "snapshot_raw_bytes",
                    "history_raw_bytes", "live_save_2x_bytes", "live_save_uncompressed_bytes",
                    "save_with_previous_snapshot_bytes", "maintenance_peak_2x_bytes"):
            print(f"  {key:36s} {r[key] / 1e9:8.3f} GB")
        for key in ("rule_calls_per_season", "draws_per_season", "season_seconds_100ns", "years_per_second_100ns",
                    "season_seconds_1000ns", "years_per_second_1000ns",
                    "raw_snapshot_MB_per_second_at_15s", "minimum_snapshot_seconds_at_100_MBps"):
            print(f"  {key:44s} {r[key]:12.3f}")


if __name__ == "__main__":
    main()
