import P256KeyVerifier.Proofs.Steps
import P256KeyVerifier.Proofs.Shapes
import BytecodeLogic.Peek

/-!
# The WebAuthn digest

The second hash supplies the signature digest. The code restores the saved word,
reads the signature from the struct and returns through the common epilogue.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {rd : ByteArray} {size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}

variable {x y r s L T : Nat}

local macro "sol_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

def soladyRest (x y L T d : Nat) (rest : List U256) : List U256 :=
  w (soladyFmp L T) :: w d :: 1#256 :: w y :: w x :: w (structAt L T) :: 1#256 ::
    w (challengeAt L T) :: 2384#256 :: rest

def soladySaved (x y L T : Nat) (cached : U256) (rest : List U256) : List U256 :=
  cached :: w (authAt T + 32 + L) :: w (authAt T + 32) :: w L :: w (79 + T) ::
    w (CLIENT_DATA_AT + 32) :: soladyRest x y L T 0 rest

def soladyWords (r s L T : Nat) : List (Nat × ByteArray) :=
  [(64, wordBytes (w (soladyFmp L T + 108))),
    (structAt L T + 128, wordBytes (w r)), (structAt L T + 160, wordBytes (w s))]

def SOLADY_EXIT_GAS : Nat := 31

/-- Return the signature result to WebAuthnValidation. -/
theorem solady_exit {v : U256} {d : Nat} (hg : SOLADY_EXIT_GAS ≤ g) :
    HoareGA fork (Known CODE message 0x33b (v :: soladyRest x y L T d rest)
      size facts g state substate rd)
      (Known CODE message 0x950 (v :: rest) size facts (g - SOLADY_EXIT_GAS)
        state substate rd) := by
  unfold soladyRest
  unfold SOLADY_EXIT_GAS at hg
  sol_until 2384
  exact Triple.of_imp fun _ hk => hk

def SOLADY_DIGEST_GAS : Nat := 107

-- The two struct loads follow the saved-word write and the return-data branch.
set_option maxHeartbeats 2400000 in
/-- Restore the cached word and forward the digest and signature to verifySignature. -/
theorem solady_digest (hfork : .fusaka ≤ fork) {out₁ out₂ : ByteArray} {cached : U256}
    (hout₁ : out₁.size = 32) (hout₂ : out₂.size = 32)
    (hn : L + T < 2 ^ 31) (hroom : rest.length + 18 ≤ 1024)
    (hg : SOLADY_DIGEST_GAS ≤ g) :
    HoareGA fork (Known CODE message 0xd0b (1#256 :: soladySaved x y L T cached rest)
      size ((1, out₂) :: (authAt T + 32 + L, out₁) :: soladyWords r s L T)
      g state substate out₂)
      (Known CODE message 0x7a3
        (w y :: w x :: w s :: w r :: w (beAt out₂ 0 32) :: 827#256 ::
          soladyRest x y L T (beAt out₂ 0 32) rest)
        size [(64, wordBytes (w (soladyFmp L T + 108)))] (g - SOLADY_DIGEST_GAS)
        state substate out₂) := by
  have ha : 96 ≤ authAt T := by unfold authAt CLIENT_DATA_AT; omega
  have hb : authAt T + 32 + L + 32 ≤ structAt L T := by
    unfold structAt challengeAt passkeyFmp padded
    omega
  have hc : structAt L T + 192 < 2 ^ 256 := by
    unfold structAt challengeAt passkeyFmp padded authAt CLIENT_DATA_AT
    omega
  intro e hk
  have hs := (hk.2.2.2 (authAt T + 32 + L, out₁) (by right; left)).1
  rw [hout₁, hk.2.1] at hs
  revert hk e
  unfold SOLADY_DIGEST_GAS at hg
  unfold soladySaved soladyRest soladyWords
  refine Triple.seq (mload_wGA (p := 1) (word := w (beAt out₂ 0 32)) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by rw [peek_word hout₂]; left) (by omega)) ?_
  gstep
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [w_toNat (by omega)]; omega)
    (by omega)) ?_
  rw [w_toNat (by omega)]
  rw [keep_cons_lo (by omega), keep_cons_in (by omega) (by omega) (by omega),
    keep_cons_before (by omega), keep_cons_after (by omega), keep_cons_after (by omega),
    keep_nil']
  simp only [Nat.sub_sub, Nat.reduceAdd]
  sol_until 3344
  refine Triple.seq (Known.of_atGA fun _ => returndatasizeGA (Nat.le_trans (by decide) hfork)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_gas) (by evm_room)) ?_
  rw [hout₂]
  sol_until 3370
  cnorm []
  rw [Nat.add_comm 128]
  refine Triple.seq (mload_wGA (word := w r) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by right; right; right; left) (by omega)) ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  sol_until 3375
  cnorm []
  rw [Nat.add_comm 160]
  refine Triple.seq (mload_wGA (word := w s) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by right; right; right; right; left) (by omega)) ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  sol_until 1955
  exact Triple.of_imp fun _ hk => Known.weaken_facts hk (by simp)

end P256KeyVerifier
