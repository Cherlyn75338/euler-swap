## EulerSwap Auditor Checklist (Code-Aligned)

- Math and Invariant
  - Confirm `CurveLib.verify` acceptance set matches docs (on/above curve).
  - Validate continuity/monotonicity at region switch; rounding ceilings do not open arbitrage gaps.
  - Overflow safety in `fInverse` across activation bounds; `computeScale` correctness.
  - Downcast to `uint112` only after successful `verify` with values <= max.

- Quotes vs Execution
  - Fees: exact-in reduce before curve; exact-out divide after curve.
  - Execution: `FundsLib.depositAssets` nets protocol fee and LP fee; matches quote assumptions.
  - Differential tests: periphery vs core vs hook deltas within ±2 wei.

- Limits and Risk Controls
  - `calcLimits`: input via `maxDeposit + debtOf`; output via reserves, cash, borrow caps, and account balances.
  - No underflows and cannot be bypassed intra-tx; document drift risk.

- Reentrancy and State Machine
  - `nonReentrant` and `nonReentrantView` enforce read-only reentrancy blocks.
  - Hook lock `nonReentrantHook` cannot be bypassed via PM nesting.
  - CEI ordering in `swap` and `beforeSwap` across all external calls.

- EVC/EVault Integration
  - Withdraw: balance-first then borrow; enable controller.
  - Deposit: repay-first, disable controller on full repay, handle E_ZeroShares.
  - `callThroughEVC` gates writes; operator checks gate views.

- Uniswap v4 Hook Integration
  - Fee pips conversion `p.fee / 1e12` fits `uint24`; tickSpacing = 1.
  - `take`/deposit then `sync`/withdraw then `settle`; invariant and reserves update after.

- Access Control and Lifecycle
  - Factory enforces caller, EVK proxies, protocol fee alignment; uninstall after operator revocation.
  - Protocol fee bounds [10%, 25%], recipient set flow, 1y delayed enable.

- Token Semantics
  - SafeERC20 everywhere; mixed decimals fuzzed; fee-on-transfer/rebasing documented constraints.

- Meta-Proxy Safety
  - Trailing params length guard; implementation constructor locks status.

