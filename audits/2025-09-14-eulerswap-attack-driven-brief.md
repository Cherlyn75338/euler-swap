# EulerSwap Security Audit Brief (Attack-Driven)

Date: 2025-09-14
Scope commit: workspace snapshot

## Objective
Validate correctness and safety of EulerSwap’s AMM with virtual reserves across standalone operator and Uniswap v4 hook paths, focusing on math edge cases, rounding, integration, and synchronization.

## Scope
- Core: `src/EulerSwap.sol`, `src/UniswapHook.sol`, `src/EulerSwapFactory.sol`, `src/EulerSwapPeriphery.sol`
- Libraries: `src/libraries/{CurveLib, QuoteLib, FundsLib, CtxLib}.sol`
- Utilities: `src/utils/{MetaProxyDeployer, ProtocolFee}.sol`
- Interfaces: `src/interfaces/*`
- Docs: `docs/*`
- Tests: `test/*`

## Test Baseline
- Forge tests: 75 passed, 0 failed, 0 skipped.
- Coverage includes: curve math (incl. fuzz), fees (incl. fuzz rounding), limits/caps, alternate decimals, Uniswap v4 hook swaps/fees/permissions, NAV preservation, proxy/ctx gating, events, factory protocols.

## High-Level Assessment
- No Critical or High issues found in scope after adversarial review and test execution.
- CurveLib math and rounding envelopes appear consistent with docs and tests under extreme parameters; fuzz seeds pass within 1–2 wei tolerances where expected.
- Reentrancy guards (standalone and hook) correctly enforce lock during all external effects and view paths.
- Meta-proxy gating and params decoding enforce proxy-only usage in stateful/view paths; implementation direct calls are blocked by sentinel or insufficient calldata checks.

## Findings (Per Entry Point)

### EulerSwap Core (activate, swap, getReserves, computeQuote, getLimits)
- Severity: None
- Notes:
  - `activate()` enforces parameter bounds and pins frontier at init (−1 decrement fails), approves vaults, and enables collateral.
  - `swap()` uses optimistic send + callback, then deposits, skims protocol fee, and verifies `CurveLib.verify` before persisting reserves. Casting to `uint112` is gated by `verify`’s internal uint112 bound checks.
  - `nonReentrant` and `nonReentrantView` correctly protect state and block view reentrancy during active swaps.
  - `getLimits()` properly gates by operator auth and aggregates reserve/cash/caps.

Potential hardening (Low/Defense-in-Depth):
- Add explicit preflight of reserve arithmetic bounds before computing `newReserve*` to fail early with a dedicated error (current revert is safe via overflow/verify). Suggested: pre-check additions/subtractions fit uint256 then verify.

### Uniswap v4 Hook (`_beforeSwap` via PoolManager)
- Severity: None
- Notes:
  - Permissions validated via `Hooks.validateHookPermissions` and hard reverts for donate/addLiquidity/initialize-after.
  - Deltas returned match intended PoolManager accounting; sequence `take -> deposit (fee-adjusted) -> sync -> withdraw -> settle` mirrors standalone lifecycle; reserves updated post-verify.
  - Hook reentrancy guard mirrors core sentinel.

Potential hardening (Informational):
- Assert invariants between returned deltas and actual movements (e.g., emitted amounts vs. `amountIn`/`amountOut`) to detect PoolManager integration mismatches early.

### Factory/Admin (`deployPool`, `uninstallPool`, protocol fee sync)
- Severity: None
- Notes:
  - Enforces operator authorization, vault proxy implementation, and protocol fee/recipient sync. CREATE2 address computation matches metadata-augmented creation code.
  - Uninstall flow prevents TOCTOU by requiring old operator already uninstalled before removing from sets and clearing mapping.

### ProtocolFee
- Severity: Low (error specificity)
- Issue: `setProtocolFeeRecipient` reverts with `RecipientSetAlready()` for both unauthorized caller and already-set recipient, conflating distinct error causes. This can hinder off-chain tooling and operator diagnosis.
- Impact: None on-chain beyond confusing revert reason; best categorized as developer ergonomics.
- Fix: Split conditions/errors, e.g., `Unauthorized()` for bad caller, `RecipientAlreadySet()` for nonzero recipient; or adjust require ordering/messages.

### Periphery
- Severity: None
- Notes:
  - Enforces deadline and slippage; uses SafeERC20; swaps route tokens to pool then calls pool `swap` with exact amounts.
  - Relies on pool-level verify to revert if quotes drift; acceptable by design per docs.

### Libraries

- CtxLib
  - Severity: None
  - Validates trailing 384-byte params; implementation functions (stateful/view) revert via sentinel or calldata length checks when called directly.

- CurveLib
  - Severity: None
  - `f` and `fInverse` use 512-bit safe mulDiv paths. Edge cases: c=0 leads to `B>0` branch, avoiding div-by-zero; `computeScale` bounds `B^2` without overflow. Fuzz tests show ≤2 wei envelope across split domains and near-equilibrium.

- QuoteLib
  - Severity: Low (bounds ergonomics)
  - Note: `computeQuote` requires `amount <= uint112` but does not explicitly bound the returned `quote` to `uint112`. In extreme exact-out scenarios, `quote` could exceed `uint112`, later causing revert at swap. This is not value-impacting but can be a UX/DoS on quoting.
  - Fix: Clamp or revert when `quote > type(uint112).max`, and reflect in `calcLimits`’s `inLimit` to align with pool’s `AmountTooBig` guard.

- FundsLib
  - Severity: None
  - Fee handling: protocol fee skim first, then NAV-preserving repay/deposit; LP fee debited from effective amount returned, aligning with QuoteLib rounding. ERC777-like protocol fee recipient reentry is blocked by core sentinel.

## Concrete Attack Scenarios (attempted/assessed)
- Rounding bypass (near equilibrium, alt-decimals): Fuzz and explicit tests indicate ≤2 wei envelope; no invariant breaks found.
- Protocol fee recipient reentry: Sentinel blocks reentrant swap/view; no leakage.
- Metadata spoof to implementation: State-changing/view calls blocked by sentinel or InsufficientCalldata; `getParams()` on impl can be called if padded but is pure and benign. Consider selector gating if desired (informational).
- Hook over-credit via take/sync/settle order: Sequence mirrors standalone, and reserves updated only after verify; tests cover donations/liquidity reverts and swap paths.
- Reserve overflow: Guarded by `CurveLib.verify` early uint112 bounds; arithmetic uses Solidity checked math; no overflow observed in tests.

## Recommendations (Hardening)
- Add explicit `uint112` upper-bound check on `computeQuote` outputs; propagate into `calcLimits` inLimit for exact-out.
- Improve `ProtocolFee` error specificity for `setProtocolFeeRecipient`.
- Optional: Add internal assertions in hook path to cross-check PoolManager deltas against internal accounting for defense-in-depth.
- Optional: Add early revert guards for unsupported non-standard tokens in periphery wrappers (fee-on-transfer/rebasing/ERC777), or document non-support explicitly. Core paths are already tolerant to inbound FOT due to balance-based deposit.

## Additional Property Tests Suggested
- Exact-in/out duality across extreme seeds (already present, could extend seeds for B≈0, c∈{0,1e18}).
- Hook vs standalone equivalence on reserves across random seeds (functional duplication exists but an explicit property can be added).
- Quote bound: ensure `computeQuote` never returns > uint112 (add assert or revert test).

## Conclusion
- The implementation adheres to its architectural invariants with strong locking, math, and integration discipline. No asset-impacting issues found. Two low-severity ergonomic/UX findings noted with straightforward fixes. Recommended minor hardening and optional property tests to further raise assurance.