import BytecodeLogic.Precompile

/-!
# SHA-256 at address 2

The precompile charges by input words and returns the digest as 32 bytes.
-/

namespace BytecodeLogic

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution.Evm
open EthLib.Cryptography.Hash (sha256)

variable {fork : Fork}

theorem address2_toNat : (toAddressMasked 2).toU256.toNat = 2 := by decide

theorem isPrecompile_two : Precompiles.isPrecompile fork 2 = true := by
  simp [Precompiles.isPrecompile, Precompiles.addedAt, Fork.frontier_le]

theorem price_two {data : ByteArray} :
    (Precompiles.price fork 2 data).getD 0 = 60 + 12 * wordCount data.size := by
  simp [Precompiles.price, isPrecompile_two, Precompiles.Sha256.gasCost, wordPrice,
    Precompiles.Sha256.GAS_BASE, Precompiles.Sha256.GAS_PER_WORD]

/-- With the base and word charges paid, the call returns the digest. -/
theorem run_two_ok {data : ByteArray} {n : Nat} (h : 60 + 12 * wordCount data.size ≤ n) :
    Precompiles.run fork 2 data n = some (.ok (sha256 data)) := by
  have hh : Precompiles.Sha256.gasCost data.size ≤ n := h
  simp [Precompiles.run, isPrecompile_two, Precompiles.Sha256.sha256, Nat.not_lt.mpr hh,
    Except.mapError]

theorem sha256_size (data : ByteArray) : (sha256 data).size = 32 :=
  (EthLib.Cryptography.Hash.Sha256.hash32 data).size_toArray

end BytecodeLogic
