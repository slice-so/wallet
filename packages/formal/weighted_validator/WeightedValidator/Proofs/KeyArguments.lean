import WeightedValidator.Proofs.KeyHash

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size pos offset len n : Nat} {facts : List (Nat × ByteArray)}
  {rd sig : ByteArray} {tail : List U256} {digest : U256}

def verifierLocals (offset pos len n : Nat) (digest : U256) (tail : List U256) :=
  w n :: w (offset + 3 + pos) :: w (3 + n) :: 0 :: w len :: w (offset + pos) :: digest ::
    0x2ff3#256 :: tail

-- The two checked slices and the bytes2 helper run before the verifier address is read.
set_option maxHeartbeats 850000 in
/-- _verifiesKey reads the signer length again and selects the same signer slice. -/
theorem verifierSlice (hf : .shapella ≤ fork)
    (hd : SignatureAt message.data sig offset)
    (hl : sig.size < 2 ^ 61) (hp : pos + len ≤ sig.size)
    (hn : n = beAt sig (pos + 1) 2) (fit : 3 + n ≤ len) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x3256
      (w len :: w (offset + pos) :: digest :: 0x2ff3#256 :: tail) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x3294 (verifierLocals offset pos len n digest tail)
        size facts state substate rd e ∨ Failed e) := by
  have _ho := hd.small
  refine any_of (cost := 700) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  have hr : beAt message.data (offset + (pos + 1)) 2 = n := by
    rw [hd.read (pos + 1) 2 (by omega), hn]
  have hb := beAt_lt sig (pos + 1) 2
  unfold verifierLocals
  parse_until 12911
  cnorm [show 1 + (offset + pos) = offset + (pos + 1) by omega, beAt_mask2, hr]
  parse_until 12948
  cnorm [show 3 + (offset + pos) = offset + (3 + pos) by omega,
    Nat.add_sub_cancel_left, Nat.add_sub_cancel]
  rw [Nat.mul_div_cancel _ (by decide), Nat.add_comm n 3]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The address conversion and three checked slices precede the ABI encoder.
set_option maxHeartbeats 1000000 in
/-- _verifiesKey passes the suffix after the verifier address, the digest and the
signature after its two-byte length to the ABI encoder. -/
theorem verifierArguments (hf : .shapella ≤ fork)
    (hd : SignatureAt message.data sig offset)
    (hl : sig.size < 2 ^ 61) (hp : pos + len ≤ sig.size)
    (hn : 20 < n) (fit : 5 + n ≤ len) (ht : tail.length ≤ 50) :
    let signer := slice sig (pos + 3) (pos + 3 + n)
    Hoare fork (KnownAny (codeWith imm) message 0x3294 (verifierLocals offset pos len n digest tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x32d5
        (w (len - (5 + n)) :: w (offset + 5 + pos + n) :: digest :: w (n - 20) :: w (offset + 23 + pos) ::
          w (beAt signer 0 20) :: 0x2287#256 :: verifierLocals offset pos len n digest tail)
        size facts state substate rd e ∨ Failed e) := by
  have _ho := hd.small
  intro signer
  refine any_of (cost := 900) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold verifierLocals
  parse_until 13013
  have hv := Recovery.beAt20_lt message.data (offset + (3 + pos))
  have he : beAt message.data (offset + (3 + pos)) 20 = beAt signer 0 20 := by
    unfold signer
    rw [beAt_slice (by omega), Nat.add_zero,
      show offset + (3 + pos) = offset + (pos + 3) by omega, hd.read (pos + 3) 20 (by omega)]
  cnorm [beAt_mask20, mul_pow_div]
  rw [show 3 + (n + 2) + (offset + pos) = offset + (5 + (pos + n)) by omega,
    show 3 + (n + 2) = 5 + n by omega, show 20 + (offset + (3 + pos)) = offset + (23 + pos) by omega, he]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

end WeightedValidator
