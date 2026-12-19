import WeightedValidator.Proofs.Kind

namespace WeightedValidator

variable {imm : Immutables}

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {size : Nat} {facts : List (Nat × ByteArray)} {rd sig : ByteArray}
  {sender hash pos len : Nat} {tail : List U256}

def signerStack (pos len : Nat) (bound : U256) (tail : List U256) :=
  0 :: 0 :: w len :: w (132 + pos) :: bound :: 0x2f9c#256 :: 0 :: 0 ::
    w len :: w (132 + pos) :: bound :: tail

/-- _recoverSigner calls _approvalSigner, which reads the first byte of this approval. -/
theorem signerTag (hf : .shapella ≤ fork)
    (hd : message.data = messageCalldata sender hash sig)
    (hl : sig.size < 2 ^ 61) (hp : pos + len ≤ sig.size) (hn : 0 < len)
    (bound : U256) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x2f8f (w len :: w (132 + pos) :: bound :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x31d3
        (w (byteAtOrZero sig pos).toNat :: w len :: signerStack pos len bound tail)
        size facts state substate rd e ∨ Failed e) := by
  have hread : beAt message.data (132 + pos) 32 / 2 ^ 248 = (byteAtOrZero sig pos).toNat := by
    rw [hd, ← beAt_one, ← signatureRead (sig := sig) (k := 1) (sender := sender) (hash := hash) (by omega)]
    exact beAt_div _ _ 1 31
  refine any_of (cost := 200) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold signerStack
  parse_until 12755
  cnorm [hread]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

-- The checked slice and jump to tryRecoverCalldata require fixed bytes at both sites.
set_option maxHeartbeats 320000 in
/-- A wallet approval passes the 65 bytes after the tag to tryRecoverCalldata. -/
theorem walletSignerEntry (hf : .shapella ≤ fork)
    (bound : U256) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x31d3
      (0 :: w 66 :: signerStack pos 66 bound tail) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x3364
        (w 65 :: w (133 + pos) :: bound :: 0x31f0#256 :: signerStack pos 66 bound tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold signerStack
  parse_until 13156
  cnorm [show 132 + pos + 1 = 133 + pos by omega, show 1 + (132 + pos) = 133 + pos by omega]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- A key approval enters the signer slice with the original approval still on the stack. -/
theorem keySignerEntry (hf : .shapella ≤ fork) (bound : U256) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x31d3
      (w 1 :: w len :: signerStack pos len bound tail) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x31fb (signerStack pos len bound tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 50) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold signerStack
  validator_until 12795
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The tag used by _recoverSigner agrees with the approval parsed at this position. -/
theorem signerEntry (hf : .shapella ≤ fork)
    (hd : message.data = messageCalldata sender hash sig)
    (hl : sig.size < 2 ^ 61) {a : Approval} {next : Nat}
    (ha : nextApproval sig pos = some (a, next)) (bound : U256) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x2f8f (w (next - pos) :: w (132 + pos) :: bound :: tail)
      size facts state substate rd)
      (fun e => (match a with
        | .wallet _ => KnownAny (codeWith imm) message 0x3364
            (w 65 :: w (133 + pos) :: bound :: 0x31f0#256 :: signerStack pos 66 bound tail)
            size facts state substate rd
        | .key _ _ => KnownAny (codeWith imm) message 0x31fb (signerStack pos (next - pos) bound tail)
            size facts state substate rd) e ∨ Failed e) := by
  unfold nextApproval at ha
  split at ha
  · rename_i tag
    split at ha <;> try contradiction
    cases ha
    rw [Nat.add_sub_cancel_left]
    refine Hoare.any_seq (signerTag hf hd hl (by assumption) (by decide) bound ht) ?_
    rw [tag]
    exact walletSignerEntry hf bound ht
  · rename_i tag
    dsimp only at ha
    split at ha <;> try contradiction
    cases ha
    refine Hoare.any_seq (signerTag hf hd hl (by omega) (by omega) bound ht) ?_
    rw [tag]
    exact keySignerEntry hf bound ht
  · contradiction

end WeightedValidator
