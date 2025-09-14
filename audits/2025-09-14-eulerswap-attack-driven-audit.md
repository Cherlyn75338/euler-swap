EulerSwap Security Audit Brief (Attack-Driven)

Date: 2025-09-14
Auditor: GPT-5 (Cursor background agent)

Objective
- Validate correctness and safety of EulerSwap’s AMM with virtual reserves across standalone operator and Uniswap v4 hook paths, with emphasis on math edge cases, rounding, integration, and state synchronization.

Scope
- Core: `src/EulerSwap.sol`, `src/UniswapHook.sol`, `src/EulerSwapFactory.sol`, `src/EulerSwapPeriphery.sol`
- Libraries: `src/libraries/{CurveLib, QuoteLib, FundsLib, CtxLib}.sol`
- Utilities/Interfaces: `src/utils/{MetaProxyDeployer, ProtocolFee}.sol`, `src/interfaces/*`
- Docs: `docs/architecture.md`, `docs/boundary-analysis.md`, `docs/whitepaper/EulerSwap_White_Paper.pdf`
- Tests: `test/*.t.sol`

Entry Points Reviewed
- Standalone: `EulerSwap.activate`, `EulerSwap.swap`, `EulerSwap.getReserves`, `EulerSwap.computeQuote`, `EulerSwap.getLimits`
- Uniswap v4 hook: `UniswapHook._beforeSwap` via `PoolManager.beforeSwap`
- Factory/Admin: `EulerSwapFactory.deployPool`, `uninstallPool`; `ProtocolFee` setters/enable
- Periphery: `swapExactIn`, `swapExactOut`, quotes and read-only

Summary of Results
- Critical/High: none found.
- Medium: 1 (Hook single-pair enforcement missing; fixed).
- Low: 2 (inconsistent error in `ProtocolFee.setProtocolFeeRecipient`; minor defensive-read locking).
- Informational: style/lints; unchecked call returns that are safe by design; docs clarity.

Key Fixes Applied (defense-in-depth)
1) Uniswap v4 Hook single-pair validation
   - Added strict `PoolKey` validation in `UniswapHook._beforeSwap` ensuring swaps only occur for the pair initialized via `activateHook()` and the expected fee/tickSpacing/hook flags.
   - Impact: Prevents misrouting and accounting mismatch if the same hook address is attached to other pools.

2) Read-only lock on `EulerSwap.getAssets`
   - Added `nonReentrantView` to `getAssets()` for uniform read locks during active swaps.
   - Impact: Consistent with `computeQuote`, `getReserves`, `getLimits`; eliminates any view reentrancy during the sentinel lock window.

Notable Observations (No change required)
- Meta-proxy gating: `CtxLib.getParams()` enforces 384-byte trailing metadata; direct implementation calls revert (`status=2` sentinel). Tests confirm insufficient calldata and direct calls revert.
- Reentrancy: Sentinel (`status`) is set to 2 across both standalone and hook paths for the entire swap. New property test confirms views revert during swap and sentinel resets on revert.
- Reserve casting and math: `CurveLib.verify` early-outs if reserves exceed `uint112`, preventing cast overflow; reserve updates use checked math in Solidity ≥0.8.
- Rounding: Verified ceil/floor treatment across `CurveLib.f`/`fInverse`. Property tests show ≤2–3 wei envelope; funds accounting aligns with `QuoteLib` fee conventions.
- Limits: For exact-out, input-limit checks apply to the net deposit (post-fee) which matches `FundsLib.depositAssets` behavior; hook and standalone produce consistent state transitions for like trades.

Findings (Per Entry Point)
1) Uniswap v4 Hook: Missing single-pair enforcement (Medium)
   - Component: `src/UniswapHook.sol::_beforeSwap`
   - Issue: Without strict `PoolKey` validation, the same hook address could be used by another pool, risking mismatched assets vs internal vaults and reserve accounting.
   - PoC: Create second pool with same hook address but different pair; invoke swap; prior code would proceed. Now prevented by explicit `PoolKey` equality checks.
   - Impact: Potential invariant break or mis-accounting if misconfigured or maliciously attached to another pool.
   - Fix: Enforced `key == _poolKey` including currencies, fee, tickSpacing, and `hooks` pointer.

2) Protocol fee recipient setter error semantics (Low)
   - Component: `src/utils/ProtocolFee.sol::setProtocolFeeRecipient`
   - Issue: Uses `require(msg.sender == recipientSetter && protocolFeeRecipient == address(0), RecipientSetAlready());` which reverts with `RecipientSetAlready` even when the caller is unauthorized.
   - Impact: Developer/operator UX and error diagnostics only; no security impact.
   - Recommendation: Separate errors for unauthorized vs already set for clarity.

3) Uniform read locks (Low)
   - Component: `src/EulerSwap.sol::getAssets`
   - Issue: Previously lacked `nonReentrantView`; added for consistency.
   - Impact: Minor defense-in-depth; avoids view reentrancy during swap lock.

Additional Notes (Informational)
- Lints: stylistic warnings (SCREAMING_SNAKE_CASE, import aliasing) do not affect safety.
- `FundsLib` uses SafeERC20 and EVC-controlled calls; unchecked return warnings refer to `IEVC.call` which reverts on failure by design.
- `QuoteLib.decodeCap` bounds are safe as borrow caps are `uint16`-encoded, constraining mantissa/exponent.

Proof Obligations (checked)
- Monotonicity/continuity at equilibrium empirically validated by fuzz in `test/CurveLib.t.sol`.
- Unchecked mulDiv intermediates bounded given input ranges; `computeScale` prevents overflow in `fInverse` discriminant.
- `(py - 1)` bump cannot flip accept-region classification; only affects rounding toward ceil without relaxing invariant.
- `computeScale` preserves roots within domain; no under/overflow observed in fuzz across extremes.

Attack Scenarios Tested
- Rounding bypass around equilibrium and alt-decimals: No bypass; ≤3 wei envelope maintained.
- Protocol fee rounding inflation on tiny trades: No path to effective fee ≥100%; tests confirm.
- Metadata spoofing/direct implementation call: Reverts as expected (insufficient calldata / locked status).
- ERC777/protocol-fee recipient reentry: Blocked by sentinel; reentrant views revert during swaps.
- Hook over-credit/mis-accounting: Deltas match actual token movements; `take/sync/settle` ordering produces correct accounting; reserves verified and stored atomically.
- Reserve overflow: Pre-verify bound and `uint112` checks prevent cast overflow; arithmetic underflow reverts in Solidity ≥0.8.
- Branch instability (B≈0, computeScale edges, c=0/1): Covered by fuzz/property tests; no discontinuities beyond expected rounding envelope.

Property/Fuzz Tests Added
- `test/ReentrancyView.t.sol`: Ensures view reentrancy is blocked during swaps and sentinel resets after revert.
- `test/InvariantFrontier.t.sol`: Verifies `CurveLib.verify(p, x, y)` holds post-swap and that the frontier is pinned (cannot decrement both reserves by 1 and remain acceptable).

Math Appendix (Summary)
- Monotonicity/continuity: `f` and `fInverse` monotone in their domains; continuity at equilibrium observed via differential tests; ceil rounding produces ≤3 wei deviations verified by fuzz.
- Bounds: All `mulDiv` intermediates fit within documented constraints given px,py≤1e25, reserves≤2^112−1, c∈[0,1e18]. Potential 512-bit `mulDiv` products are safe as inputs are pre-bounded; intermediate single-term products are within 256-bit.
- `(py−1)` bump: Ensures ceil division without misclassifying accept regions.
- `computeScale`: Bit-length based scaling guarantees squaring within 256-bit; preserves roots in [1,x0]/[y0,2^112−1].

Integration Appendix (Lifecycle)
- Standalone: EVC operator auth → EVault withdraw/borrow (optimistic send) → optional callback → EVault deposit/repay with LP/protocol fee skims → verify curve → store `uint112` reserves under lock.
- Hook: PoolManager take (input) → deposit with LP/protocol fees → sync output currency → withdraw opposite to PoolManager → settle deltas → verify curve → store reserves under hook lock. Single-pair guard enforced.

Hardening Recommendations
- Keep single-pair enforcement in hook (implemented).
- Uniform read locks for view functions during swaps (implemented for `getAssets`).
- Consider explicitly rejecting fee-on-transfer/rebasing/ERC777 tokens on core paths (documented support assumptions already). Add early reverts if needed.
- Consider standardized error taxonomy in `ProtocolFee` for clarity.
- Expand fuzz: emphasize B≈0, c extremes, minimal trades (1–5 wei), mixed decimals; equivalence assertions between hook and standalone trades.

On-Chain Impact and Preconditions
- With the applied guards, we did not identify theft/mint, insolvency, or auth bypass vectors within scope, assuming correct EVault/EVC/Uniswap v4 behavior.

Appendix: How to Reproduce
- Build and run: `forge test -vvv`
- New tests: `test/ReentrancyView.t.sol`, `test/InvariantFrontier.t.sol`
- All tests pass locally: 76 passed, 0 failed at time of audit.

