import P256KeyVerifier.Proofs.SoladyDigest
import P256KeyVerifier.Proofs.Base64

/-!
# The challenge and the WebAuthn struct

The encoder leaves the struct intact. Its six words and both byte arrays supply
the inputs of the challenge, type and authenticator checks.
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

variable {h x y r s L T : Nat} {a t : ByteArray}

theorem solady_encoded_size (h : Nat) : (base64url (word h)).size = 43 :=
  Base64.output_size (l := (word h).data.toList) (n := 10)
    (by rw [Array.length_toList, ByteArray.size_data, size_word])

theorem solady_client_size (h : Nat) (t : ByteArray) : (clientData h t).size = 79 + t.size := by
  rw [clientData, ByteArray.size_append, ByteArray.size_append, solady_encoded_size]
  rfl

def soladyCore (h r s : Nat) (a t : ByteArray) : List (Nat × ByteArray) :=
  let b := structAt a.size t.size
  [(b, wordBytes (w (authAt t.size))), (b + 32, wordBytes (w CLIENT_DATA_AT)),
    (b + 64, wordBytes (w 23)), (b + 96, wordBytes (w 1)),
    (CLIENT_DATA_AT, wordBytes (w (79 + t.size))), (authAt t.size, wordBytes (w a.size)),
    (CLIENT_DATA_AT + 32, clientData h t), (authAt t.size + 32, a)] ++
      soladyWords r s a.size t.size

theorem solady_apart (h r s : Nat) (a t : ByteArray) :
    ∀ q ∈ soladyCore h r s a t, q.1 + q.2.size ≤ soladyFmp a.size t.size := by
  intro q hq
  simp only [soladyCore, soladyWords, List.mem_append, List.mem_cons, List.not_mem_nil,
    or_false] at hq
  rcases hq with (rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl) | rfl | rfl | rfl <;>
    simp only [size_wordBytes, solady_client_size, soladyFmp, structAt, challengeAt,
      passkeyFmp, padded, authAt, CLIENT_DATA_AT] <;> omega

private theorem split_core {M : ByteArray} (hn : a.size + t.size < 2 ^ 31)
    (hr : r < 2 ^ 256) (hs : s < 2 ^ 256)
    (hf : Holds M 64 (wordBytes (w (soladyFmp a.size t.size + 108))))
    (hc : Holds M CLIENT_DATA_AT (word (79 + t.size) ++ clientData h t))
    (ha : Holds M (authAt t.size) (word a.size ++ a))
    (hb : Holds M (structAt a.size t.size)
      (word (authAt t.size) ++ word CLIENT_DATA_AT ++ word 23 ++ word 1 ++ word r ++ word s)) :
    HoldsAll M (soladyCore h r s a t) := by
  have hb₁ := hb.left.left.left.left.left
  have hb₂ := hb.left.left.left.left.right
  have hb₃ := hb.left.left.left.right
  have hb₄ := hb.left.left.right
  have hb₅ := hb.left.right
  have hb₆ := hb.right
  have hca := hc.right
  have haa := ha.right
  simp only [ByteArray.size_append, size_word, Nat.reduceAdd]
    at hb₂ hb₃ hb₄ hb₅ hb₆ hca haa
  have ht : authAt t.size < 2 ^ 256 := by unfold authAt CLIENT_DATA_AT; omega
  intro q hq
  simp only [soladyCore, soladyWords, List.mem_append, List.mem_cons, List.not_mem_nil,
    or_false] at hq
  rcases hq with (rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl) | rfl | rfl | rfl
  · rw [wordBytes_w ht]; exact hb₁
  · rw [wordBytes_w (by decide)]; exact hb₂
  · rw [wordBytes_w (by decide)]; exact hb₃
  · rw [wordBytes_w (by decide)]; exact hb₄
  · rw [wordBytes_w (by omega)]; exact hc.left
  · rw [wordBytes_w (by omega)]; exact ha.left
  · exact hca
  · exact haa
  · exact hf
  · rw [wordBytes_w hr]; exact hb₅
  · rw [wordBytes_w hs]; exact hb₆

def SOLADY_START_GAS : Nat := 30 + BASE64_GAS

/-- Run the challenge encoder and expose the words used by the checks. -/
theorem solady_start (hfork : .fusaka ≤ fork) (hh : h < 2 ^ 256)
    (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hn : a.size + t.size < 2 ^ 31)
    (hroom : rest.length + 24 ≤ 1024)
    (hg : SOLADY_START_GAS + growth size (soladyFmp a.size t.size + 107) ≤ g) :
    HoareGA fork (Known CODE message 0xc0d
      (w y :: w x :: w (structAt a.size t.size) :: 1#256 ::
        w (challengeAt a.size t.size) :: 2384#256 :: rest)
      size (soladyFacts h r s a t) g state substate rd)
      (fun e => ∃ g',
        g - SOLADY_START_GAS - growth size (soladyFmp a.size t.size + 107) ≤ g' ∧
        Known CODE message 0xc1c (w (soladyFmp a.size t.size) :: 0 :: 0 :: 0 ::
          w y :: w x :: w (structAt a.size t.size) :: 1#256 ::
            w (challengeAt a.size t.size) :: 2384#256 :: rest)
          (memSize size (soladyFmp a.size t.size + 107))
          ((soladyFmp a.size t.size, word 43 ++ base64url (word h)) :: soladyCore h r s a t)
          g' state substate rd e) := by
  have hf : soladyFmp a.size t.size + 108 < 2 ^ 32 := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT padded
    omega
  have hb : Below (soladyFmp a.size t.size) (soladyFacts h r s a t) := by
    refine ⟨List.mem_cons_self, ?_⟩
    intro q hq
    simp only [soladyFacts, List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl | rfl | rfl | rfl
    · exact .inl rfl
    all_goals
      right
      simp only [ByteArray.size_append, size_word, solady_client_size, soladyFmp,
        structAt, challengeAt, passkeyFmp, padded, authAt, CLIENT_DATA_AT]
      omega
  have he : (soladyFacts h r s a t).erase (64, wordBytes (w (soladyFmp a.size t.size))) =
      (soladyFacts h r s a t).tail := by simp [soladyFacts]
  unfold SOLADY_START_GAS at hg ⊢
  gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep; gstep
  refine Triple.seq (base64_block (ret := 3100) hfork hh (.inr (.inl rfl)) hf hb
    (by right; right; right; left) (by simp only [List.length_cons]; omega) ?_ (by omega)) ?_
  · rw [he]
    simp [soladyFacts, structAt, challengeAt, passkeyFmp, authAt, CLIENT_DATA_AT]
    omega
  rw [he]
  refine Triple.exists_pre fun g' => Triple.pure_pre fun hg' => ?_
  refine Triple.of_imp fun e hk => ⟨_, by omega, hk.1, hk.2.1, hk.2.2.1, ?_⟩
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact hk.2.2.2 _ (by right; left)
  · exact split_core hn hr hs (hk.2.2.2 _ (by left))
      (hk.2.2.2 _ (by right; right; left))
      (hk.2.2.2 _ (by right; right; right; left))
      (hk.2.2.2 _ (by right; right; right; right; right; left)) q hq

end P256KeyVerifier
