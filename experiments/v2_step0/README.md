# V2 step 0: counterexample harness

Step 0 of the build order in [OVERALL_DESIGN.md](../../docs/v2/OVERALL_DESIGN.md) §12.2: small hand-built cases, each written so that the design could fail it, run before the machinery they test exists. It is engine-independent like the design (Python, standard library only), and `experiments/.gdignore` keeps Godot from scanning it.

```sh
python3 -m unittest discover -s experiments/v2_step0 -v      # ~3 s
```

- `keyed.py`: keyed randomness (OD §5.1). Every draw is a pure function of its key: binomial and hypergeometric draws by inverse CDF on one keyed uniform, and a keyed permutation (a Feistel cipher with cycle walking) that is never stored.
- `mechanisms.py`: the smallest form of each mechanism, as the docs describe it. Where a review made the docs replace a rule, the replaced rule is kept as `old_*`.
- `test_step0.py`: the counterexamples. Wherever an `old_*` rule exists, the test also checks that the counterexample catches it, so a passing test is known to be able to fail.

## Covered

| Counterexample (V§8, OD §11) | Test class | Old rule it catches |
|---|---|---|
| Sampling coupling: aggregates independent of naming; named members at the cell's rate | `CoupledSplit` | — |
| Uniform named outcomes: one death among a hundred named | `CoupledSplit` | id-order assignment always kills the lowest id |
| Whole against split seasons: lazy dyadic dates | `DyadicDates` | — |
| Kin allocation: two households and one migrant; every household resolved; two from one household; exchangeable marginals | `KinAllocation` | independent `Binomial(L, 1/H)` loses or doubles the migrant ~50% of the time |
| Scarce fate across lanes; claims never move another slot; history stays put | `Layout` | the shrinking-pool fate draw depends on claim order |
| Pooled chronology: an onward move in year 5 never pinned on a year-20 arrival; claim stability | `PooledChronology` | the date-blind pooled layout |
| Observed households before ageing: facts never contradicted, clamps counted | `ObservedHouseholds` | — |
| Reserve through a cross marriage with a named partner | `Reserve` | the ½ rule with forcing lets naming move the reserve |

## First findings

**Clamp rate against observation density** (coming of age in two-child households; the toy truth is itself exchangeable):

| Households | Observed | Clamp rate per season | Mean correction (households) |
|---|---|---|---|
| 20 | 2% | 0.008 | 0.008 |
| 20 | 10% | 0.021 | 0.021 |
| 20 | 30% | 0.065 | 0.070 |
| 20 | 75% | 0.370 | 0.469 |
| 100 | 10% | 0.002 | 0.002 |
| 100 | 75% | 0.248 | 0.481 |

Under ordinary observation the clamp is rare. Under dense observation it is the norm, even here, where the truth is exchangeable: a draw that ignores the facts conflicts with them once facts pin much of a cell. So the observation-effect gate (V§8) is not a formality. Dense observation of small settlements is exactly where it will be decided, and the downstream measurement, not the clamp count, is what matters. If the gate fails there, the candidates are: carry more household state (for example, counts of households by number of children near a transition), or limit how densely one settlement can be named.

## Not yet covered

- Identity along a chain (A→B→C, sampled from either end, with a return, a person named before leaving, and through a pooled group): needs the root walk over linked bins.
- Great Person exhaustion with every eligible non-reserve member named, and with an empty reserve.
- Provenance through households (immigrant–native and mixed-group marriages, local births) and mixed-origin household transitions.
- The unnamed divergence, and the observation-effect gate's downstream measurement over ten years.
- Kin allocation after a merge (capacity accumulated over the range).
- The scheduler: equal-date delivery, first links, the two-node zero-lookahead test, the equal-date context race, commands at the interactive horizon.
- Worst-case cost: claim latency and pending storage as population grows.
