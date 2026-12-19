import P256KeyVerifier.Proofs.Indices

/-!
# Reading and checking the client data length

The index check rejects exactly the empty tail and preserves both byte strings.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork}

local macro "layout_until " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    first | gstep | (cnorm []; gstep)))

local macro "layout_code" : tactic => `(tactic| evm_code [CODE, CODE_NAT, CODE_SIZE])

/-- The web authentication arguments, including the return address. -/
def webArgs (h r s x y t : Nat) (rest : List U256) : List U256 :=
  w y :: w x :: w s :: w r :: 1#256 :: w CLIENT_DATA_AT :: w (authAt t) :: w h ::
    827#256 :: rest

/-- The client data and authenticator data survive the two literal allocations. -/
def webData (h : Nat) (a t : ByteArray) : List (Nat × ByteArray) :=
  [(CLIENT_DATA_AT, word (79 + t.size) ++ clientData h t),
    (authAt t.size, word a.size ++ a)]

/-- The index check with the caller's setup and branches. -/
def WEB_INDEX_GAS : Nat := INDICES_GAS + 100

-- The two branches share the memory read and the index check.
set_option maxHeartbeats 1600000 in
/-- The empty tail returns false. Otherwise the challenge allocation follows at 0x605. -/
theorem webauthn_indices (hfork : .fusaka ≤ fork) {h r s x y size g : Nat}
    {a t : ByteArray} {rest : List U256} {state : TransactionState} {substate : Substate}
    {rd : ByteArray} (hn : a.size + t.size < 2 ^ 31)
    (hc : (clientData h t).size = 79 + t.size)
    (hroom : rest.length + 24 ≤ 1024)
    (hg : WEB_INDEX_GAS + growth size (challengeAt a.size t.size) ≤ g) :
    HoareGA fork
      (Known CODE message 0x5e8 (webArgs h r s x y t.size rest)
        size (passkeyFacts h a t) g state substate rd)
      (fun e => ∃ g', g - WEB_INDEX_GAS - growth size (challengeAt a.size t.size) ≤ g' ∧
        Known CODE message (if t.size = 0 then 0x33b else 0x605)
          (if t.size = 0 then 0 :: webArgs h r s x y t.size rest
           else w CLIENT_DATA_AT :: 0 :: webArgs h r s x y t.size rest)
          (memSize size (challengeAt a.size t.size))
          ((64, wordBytes (w (challengeAt a.size t.size))) :: webData h a t)
          g' state substate rd e) := by
  have hp := padded_lt a.size
  have hl := le_padded a.size
  have hf : Below (passkeyFmp a.size t.size) (passkeyFacts h a t) := by
    refine ⟨List.mem_cons_self, ?_⟩
    simp only [passkeyFacts, List.forall_mem_cons, List.not_mem_nil, false_imp_iff,
      imp_true_iff, and_true, ByteArray.size_append, size_word, hc, passkeyFmp, authAt,
      CLIENT_DATA_AT]
    exact ⟨.inl trivial, .inr ⟨by decide, by omega⟩, .inr ⟨by omega, by omega⟩⟩
  have hb : passkeyFmp a.size t.size + 128 < 2 ^ 32 := by
    unfold passkeyFmp authAt CLIENT_DATA_AT
    omega
  have hm : 96 ≤ passkeyFmp a.size t.size := by
    unfold passkeyFmp authAt CLIENT_DATA_AT
    omega
  unfold WEB_INDEX_GAS challengeAt at hg ⊢
  unfold webArgs
  layout_until 0x5f2
  intro evm hk
  have hk' : Known CODE message 0x5f2
      (w CLIENT_DATA_AT :: 1528#256 :: w CLIENT_DATA_AT :: 0 :: webArgs h r s x y t.size rest)
      size
      ((CLIENT_DATA_AT, wordBytes (w (79 + t.size))) :: passkeyFacts h a t)
      (g - 19) state substate rd evm := by
    refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
    intro q hq
    rcases List.mem_cons.mp hq with rfl | hq
    · rw [wordBytes_w (by omega)]
      exact Holds.left (hk.2.2.2 _ (List.mem_cons_of_mem _ List.mem_cons_self))
    · exact hk.2.2.2 _ hq
  unfold webArgs at hk'
  clear hk
  revert hk' evm
  refine Triple.seq (mload_wGA (by decide) (by layout_code) (by layout_code)
    List.mem_cons_self (by omega)) ?_
  intro e he
  have he' := he.mono (fewer := passkeyFacts h a t) (fun _ hq => List.mem_cons_of_mem _ hq)
  clear he
  revert he' e
  layout_until 0x83c
  refine Triple.seq (indices_block (n := 79 + t.size) hfork (by omega) hm hb hf
    (by simp only [List.length_cons]; omega) (by omega)) ?_
  refine Triple.exists_pre fun g' => Triple.pure_pre fun hg' => ?_
  have hfilter : (passkeyFacts h a t).filter (fun q => decide (96 ≤ q.1)) = webData h a t := by
    have ha : 96 ≤ authAt t.size := by unfold authAt CLIENT_DATA_AT; omega
    simp [passkeyFacts, webData, ha, show 96 ≤ CLIENT_DATA_AT by decide]
  rw [hfilter]
  by_cases ht : t.size = 0
  · rw [ite_eq_left ht, ite_eq_left ht, decide_eq_false (by omega : ¬80 ≤ 79 + t.size)]
    layout_until 0x33b
    refine Triple.of_imp fun _ h => ⟨_, ?_, h⟩
    omega
  · rw [ite_eq_right ht, ite_eq_right ht, decide_eq_true (by omega : 80 ≤ 79 + t.size)]
    layout_until 0x605
    refine Triple.of_imp fun _ h => ⟨_, ?_, h⟩
    omega

end P256KeyVerifier
