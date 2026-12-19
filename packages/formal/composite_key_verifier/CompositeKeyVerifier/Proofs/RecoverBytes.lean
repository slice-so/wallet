import CompositeKeyVerifier.Spec
import BytecodeLogic.ByteStrings
import BytecodeLogic.Precompile

/-!
# The bytes of the recovery of an address

Facts with no execution in them, for the check of a 20-byte member by ECRECOVER:

- the word that the code computes from the precompile's output (`recoverOut`);
- `recovered_64`, `recovered_65`: `recovered` of a slice of some data, in the 128 bytes of input
  that the code writes from the same data (`input64`, `input65`).
-/

namespace CompositeKeyVerifier.Recover

open EthLib.Base (U256 byteAtOrZero)
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

/-! ## Words -/

theorem beAt20_lt (b : ByteArray) (i : Nat) : beAt b i 20 < 2 ^ 160 := by
  have := beAt_lt b i 20
  simpa using this

/-! ## Slices -/

theorem size_slice {d : ByteArray} {p q : Nat} (h : q ≤ d.size) : (slice d p q).size = q - p := by
  simp [slice, ByteArray.size_extract, Nat.min_eq_left h]

/-! ## The precompile -/

/-- 32 bytes are the bytes of their word. -/
theorem wordBytes_beAt {out : ByteArray} (h : out.size = 32) : wordBytes (w (beAt out 0 32)) = out := by
  rw [← loadWord_eq, wordBytes_loadWord (by omega), memoryReadBytes_of_size h]

/-- What `recovered` takes from the precompile's output on an input. -/
def recoverOut (input : ByteArray) : Nat :=
  if (Precompiles.Ecrecover.compute input).size = 32 then
    beAt (Precompiles.Ecrecover.compute input) 0 32
  else 0

/-- The input that the code writes for a 64-byte signature at `off` of `data`. -/
def input64 (data : ByteArray) (off dg : Nat) : ByteArray :=
  word dg ++ word (beAt data (off + 32) 32 / 2 ^ 255 + 27) ++ word (beAt data off 32) ++
    word (beAt data (off + 32) 32 % 2 ^ 255)

/-- The input that the code writes for a 65-byte signature at `off` of `data`. -/
def input65 (data : ByteArray) (off dg : Nat) : ByteArray :=
  word dg ++ word (beAt data (off + 64) 1) ++ word (beAt data off 32) ++
    word (beAt data (off + 32) 32)

theorem recovered_64 {data : ByteArray} {off dg : Nat} (h : off + 64 ≤ data.size) :
    recovered dg (slice data off (off + 64)) = recoverOut (input64 data off dg) := by
  unfold recovered recoverOut input64
  rw [size_slice h, beAt_slice (by omega), beAt_slice (by omega)]
  simp

theorem recovered_65 {data : ByteArray} {off dg : Nat} (h : off + 65 ≤ data.size) :
    recovered dg (slice data off (off + 65)) = recoverOut (input65 data off dg) := by
  unfold recovered recoverOut input65
  rw [size_slice h, beAt_slice (by omega), beAt_slice (by omega), beAt_slice (by omega)]
  simp

/-- A signature of another length recovers no address. -/
theorem recovered_other {sig : ByteArray} {dg : Nat} (h64 : sig.size ≠ 64) (h65 : sig.size ≠ 65) :
    recovered dg sig = 0 := by
  simp [recovered, h64, h65]

end CompositeKeyVerifier.Recover
