import AuthorizationRevocationRegistry.Proofs.Steps
import BytecodeLogic.Reads
import BytecodeLogic.SlotWords
import BytecodeLogic.PrecompileCall
import BytecodeLogic.Calldata

/-! # The dynamic argument of revokeBySig

The decoder bounds both the length word and the end of the bytes before it returns.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate}

private theorem sigOffsetTest {n off : Nat} (hn : n < 2 ^ 32) (ho : off < 2 ^ 64) :
    signedGreaterThan (w n) (w (4 + off + 31)) =
      if 4 + off + 31 < n then 1 else 0 := by
  change signedLessThan (w (4 + off + 31)) (w n) = _
  rw [slt_w (by omega) (by omega)]

-- The successful path runs both the address decoder and the dynamic argument decoder.
set_option maxHeartbeats 3000000 in
/-- The decoder leaves the length and absolute offset above the two fixed arguments. -/
theorem sigDecode (hf : .shapella ≤ fork) {g issuer id off len : Nat}
    (hn : message.data.size < 2 ^ 32) (hh : 100 ≤ message.data.size)
    (ha : beAt message.data 4 32 = issuer) (hj : beAt message.data 36 32 = id)
    (ho : beAt message.data 68 32 = off) (hl : beAt message.data (4 + off) 32 = len)
    (hi : issuer < 2 ^ 160) (he : 4 + off + 32 + len ≤ message.data.size)
    (hg : 348 ≤ g) :
    HoareGA fork (Known CODE message 0xee [w REVOKE_BY_SIG_SELECTOR] 96
      [(64, wordBytes (w 128))] g state substate .empty)
      (Known CODE message 0x329
        [w len, w (4 + off + 32), w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
        96 [(64, wordBytes (w 128))] (g - 348) state substate .empty) := by
  have mask : issuer &&& 1461501637330902918203684832716283019655932542975 = issuer :=
    (Nat.and_two_pow_sub_one_eq_mod issuer 160).trans (Nat.mod_eq_of_lt hi)
  have test := sigOffsetTest (off := off) hn (by omega)
  ggo [ha, hj, ho, hl, mask, test]
  cnorm [ha, hj, ho, hl, mask, test]
  rw [Nat.add_comm 32 (4 + off), Nat.add_assoc]
  exact Triple.of_imp fun _ h => h

private theorem sigShort {n : Nat} (h : n < 100) :
    signedLessThan (sub (w n) (w 4)) (w 96) = 1 := by
  by_cases hn : 4 ≤ n
  · rw [sub_w (by omega) hn, slt_w (by omega) (by decide), ite_eq_left (by omega)]
  have he : n = 0 ∨ n = 1 ∨ n = 2 ∨ n = 3 := by omega
  rcases he with rfl | rfl | rfl | rfl <;> decide

-- Each failure follows the decoder up to the first failing branch.
set_option maxHeartbeats 8500000 in
private theorem sigRefused (hf : .shapella ≤ fork) {g issuer off len : Nat}
    (hn : message.data.size < 2 ^ 32) (ha : beAt message.data 4 32 = issuer)
    (ho : beAt message.data 68 32 = off) (hl : beAt message.data (4 + off) 32 = len)
    (bad : ¬(100 ≤ message.data.size ∧ issuer < 2 ^ 160 ∧
      4 + off + 32 + len ≤ message.data.size)) (hg : 348 ≤ g) :
    HoareGA fork (Known CODE message 0xee [w REVOKE_BY_SIG_SELECTOR] 96
      [(64, wordBytes (w 128))] g state substate .empty) Failed := by
  by_cases hh : message.data.size < 100
  · have short := sigShort hh
    ggo [short]
    exact emptyRevert (code := CODE) (pc := 0x776) (Nat.le_trans (by decide) hf)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE])
  have hi := beAt32_lt message.data 4
  have hoff := beAt32_lt message.data 68
  have hlen := beAt32_lt message.data (4 + off)
  rw [ha] at hi
  rw [ho] at hoff
  rw [hl] at hlen
  have mask : issuer &&& 1461501637330902918203684832716283019655932542975 =
      issuer % 2 ^ 160 := Nat.and_two_pow_sub_one_eq_mod issuer 160
  by_cases ia : issuer < 2 ^ 160
  · rw [Nat.mod_eq_of_lt ia] at mask
    by_cases oa : off < 2 ^ 64
    · have test := sigOffsetTest hn oa
      by_cases last : 4 + off + 31 < message.data.size
      · by_cases size : len < 2 ^ 64
        · have endBad : message.data.size < 4 + off + 32 + len := by omega
          ggo [ha, mask, ho, test, hl]
          exact emptyRevert (code := CODE) (pc := 0x7d8) (Nat.le_trans (by decide) hf)
            (by evm_code [CODE, CODE_NAT, CODE_SIZE])
            (by evm_code [CODE, CODE_NAT, CODE_SIZE])
        · ggo [ha, mask, ho, test, hl]
          exact emptyRevert (code := CODE) (pc := 0x7c7) (Nat.le_trans (by decide) hf)
            (by evm_code [CODE, CODE_NAT, CODE_SIZE])
            (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      · ggo [ha, mask, ho, test]
        exact emptyRevert (code := CODE) (pc := 0x7b1) (Nat.le_trans (by decide) hf)
          (by evm_code [CODE, CODE_NAT, CODE_SIZE])
          (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    · ggo [ha, mask, ho]
      exact emptyRevert (code := CODE) (pc := 0x7a1) (Nat.le_trans (by decide) hf)
        (by evm_code [CODE, CODE_NAT, CODE_SIZE])
        (by evm_code [CODE, CODE_NAT, CODE_SIZE])
  · have lt := Nat.mod_lt issuer (by decide : 0 < 2 ^ 160)
    ggo [ha, mask]
    exact emptyRevert (code := CODE) (pc := 0x73e) (Nat.le_trans (by decide) hf)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE])

/-- Every successful decoding leaves the actual slice and a bounded issuer. -/
theorem sigDecodeSafe (hf : .shapella ≤ fork) {bound g : Nat}
    {runner : MessageRunner fork Nat bound} {Q : Evm fork Nat → Prop} {e : Evm fork Nat}
    (hn : message.data.size < 2 ^ 32)
    (post : ∀ gas off next, argument message.data 0 < 2 ^ 160 →
      off = 4 + argument message.data 2 + 32 →
      off + (bytesArgument message.data 2).size ≤ message.data.size →
      slice message.data off (off + (bytesArgument message.data 2).size) =
        bytesArgument message.data 2 →
      Known CODE message 0x329
        [w (bytesArgument message.data 2).size, w off, w (argument message.data 1),
          w (argument message.data 0), w 0x101, w REVOKE_BY_SIG_SELECTOR]
        96 [(64, wordBytes (w 128))] gas state substate .empty next → Safe bound runner Q next)
    (hk : Known CODE message 0xee [w REVOKE_BY_SIG_SELECTOR] 96
      [(64, wordBytes (w 128))] g state substate .empty e) : Safe bound runner Q e := by
  let off := argument message.data 2
  let len := beAt message.data (4 + off) 32
  by_cases valid : 100 ≤ message.data.size ∧ argument message.data 0 < 2 ^ 160 ∧
      4 + off + 32 + len ≤ message.data.size
  · obtain ⟨hh, hi, he⟩ := valid
    have size : (bytesArgument message.data 2).size = len := by
      change (message.data.extract (4 + off + 32) (4 + off + 32 + len)).size = _
      rw [ByteArray.size_extract, Nat.min_eq_left he]
      omega
    refine Safe.of_known (extra := 348) hk (sigDecode (off := off) (len := len)
      (id := argument message.data 1) hf hn hh rfl rfl rfl rfl hi he (by omega)) ?_
    intro gas next h
    apply post gas (4 + off + 32) next hi rfl
    · rwa [size]
    · rw [size]; rfl
    · rwa [size]
  · refine Safe.of_any (any_of (cost := 348) (R := Failed) (fun _ _ h => h) ?_)
      (fun _ h => Safe.of_failed h) ⟨_, hk⟩
    exact fun _ hg => sigRefused hf hn rfl rfl rfl valid hg

end AuthorizationRevocationRegistry
