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
  {offset pos len : Nat} {tail : List U256}

/-- The approval bytes occupy an in-bounds region of calldata. -/
structure SignatureAt (data sig : ByteArray) (offset : Nat) : Prop where
  small : offset < 2 ^ 61
  fit : offset + sig.size ≤ data.size
  read : ∀ j k, j + k ≤ sig.size → beAt data (offset + j) k = beAt sig j k

theorem messageSignatureAt {sender hash : Nat} (hd : message.data = messageCalldata sender hash sig) :
    SignatureAt message.data sig 132 := by
  rw [hd]
  refine ⟨by decide, ?_, fun _ _ h => signatureRead h⟩
  simp only [messageCalldata, ByteArray.size_append, size_beBytes, size_word, size_encodeBytes]
  have := le_padded sig.size
  omega

def signerStack (offset pos len : Nat) (bound : U256) (tail : List U256) :=
  0 :: 0 :: w len :: w (offset + pos) :: bound :: 0x2f9c#256 :: 0 :: 0 ::
    w len :: w (offset + pos) :: bound :: tail

/-- _recoverSigner calls _approvalSigner, which reads the first byte of this approval. -/
theorem signerTag (hf : .shapella ≤ fork)
    (hd : SignatureAt message.data sig offset)
    (hl : sig.size < 2 ^ 61) (hp : pos + len ≤ sig.size) (hn : 0 < len)
    (bound : U256) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x2f8f (w len :: w (offset + pos) :: bound :: tail)
      size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x31d3
        (w (byteAtOrZero sig pos).toNat :: w len :: signerStack offset pos len bound tail)
        size facts state substate rd e ∨ Failed e) := by
  have _ho := hd.small
  have hread : beAt message.data (offset + pos) 32 / 2 ^ 248 = (byteAtOrZero sig pos).toNat := by
    rw [← beAt_one, ← hd.read pos 1 (by omega)]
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
      (0 :: w 66 :: signerStack offset pos 66 bound tail) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x3364
        (w 65 :: w (offset + 1 + pos) :: bound :: 0x31f0#256 :: signerStack offset pos 66 bound tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 250) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold signerStack
  parse_until 13156
  cnorm [show offset + pos + 1 = offset + (1 + pos) by omega, show 1 + (offset + pos) = offset + (1 + pos) by omega]
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- A key approval enters the signer slice with the original approval still on the stack. -/
theorem keySignerEntry (hf : .shapella ≤ fork) (bound : U256) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x31d3
      (w 1 :: w len :: signerStack offset pos len bound tail) size facts state substate rd)
      (fun e => KnownAny (codeWith imm) message 0x31fb (signerStack offset pos len bound tail)
        size facts state substate rd e ∨ Failed e) := by
  refine any_of (cost := 50) (fun _ _ h => KnownAny.of_addGas h) ?_
  intro g hg
  unfold signerStack
  validator_until 12795
  exact Triple.of_imp fun _ h => ⟨_, h⟩

/-- The tag used by _recoverSigner agrees with the approval parsed at this position. -/
theorem signerEntry (hf : .shapella ≤ fork)
    (hd : SignatureAt message.data sig offset)
    (hl : sig.size < 2 ^ 61) {a : Approval} {next : Nat}
    (ha : nextApproval sig pos = some (a, next)) (bound : U256) (ht : tail.length ≤ 50) :
    Hoare fork (KnownAny (codeWith imm) message 0x2f8f (w (next - pos) :: w (offset + pos) :: bound :: tail)
      size facts state substate rd)
      (fun e => (match a with
        | .wallet _ => KnownAny (codeWith imm) message 0x3364
            (w 65 :: w (offset + 1 + pos) :: bound :: 0x31f0#256 :: signerStack offset pos 66 bound tail)
            size facts state substate rd
        | .key _ _ => KnownAny (codeWith imm) message 0x31fb (signerStack offset pos (next - pos) bound tail)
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
