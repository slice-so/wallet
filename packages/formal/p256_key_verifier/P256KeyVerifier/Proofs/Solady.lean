import P256KeyVerifier.Proofs.SoladyFlags

/-!
# WebAuthn before SHA-256

The client and authenticator checks either return false or prepare the two nested calls.
The memory bound covers both the encoded string and the signature verifier's scratch space.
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

local macro "walk_to " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    gstep))

def soladyCalls (x y L T : Nat) (cached : U256) (rest : List U256) : List U256 :=
  2#256 :: w (CLIENT_DATA_AT + 32) :: w (79 + T) :: w (authAt T + 32 + L) :: 32#256 ::
    w (authAt T + 32) :: w (L + 32) :: 1#256 :: 32#256 :: soladySaved x y L T cached rest

def soladyInputs (h r s : Nat) (a t : ByteArray) (cached : U256) : List (Nat × ByteArray) :=
  (authAt t.size + 32 + a.size, wordBytes cached) ::
    (CLIENT_DATA_AT + 32, clientData h t) :: (authAt t.size + 32, a) ::
      soladyWords r s a.size t.size

/-- The allocated string leaves room for the signature call and the final result. -/
theorem solady_memory (hs : size ≤ soladyFmp L T + 31) (hn : L + T < 2 ^ 31) :
    let m := soladyFmp L T + 108
    let n := memSize size (soladyFmp L T + 107)
    128 ≤ m ∧ m + 160 < 2 ^ 32 ∧ n < 2 ^ 64 ∧
      Below m [(64, wordBytes (w m))] ∧
      FreeMemory (memoryTop (66 + L + T)) n [(64, wordBytes (w m))] ∧
      FreeMemory (memoryTop (66 + L + T)) (memSize n (m + 160)) [(64, wordBytes (w m))] := by
  have hf : 128 ≤ soladyFmp L T ∧ soladyFmp L T ≤ 954 + L + T := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT padded
    omega
  have ht : 1314 + L + T ≤ memoryTop (66 + L + T) := by
    unfold memoryTop; have := le_padded (66 + L + T); omega
  have hm := memSize_le (e := soladyFmp L T + 107) (b := soladyFmp L T + 138)
    (by omega : size ≤ _) (by omega)
  dsimp only
  refine ⟨by omega, by omega, by omega, ⟨by left, ?_⟩,
    ⟨_, by omega, by omega, by omega, rfl⟩,
    ⟨_, by omega, by omega, memSize_le (by omega) (by omega), rfl⟩⟩
  intro q hq
  exact .inl (List.mem_singleton.mp hq)

def soladyReady (message : Message fork) (state : TransactionState) (substate : Substate)
    (rd : ByteArray) (x y h r s : Nat) (a t : ByteArray) (rest : List U256) (size gas : Nat)
    (e : Evm fork Nat) : Prop :=
  ∃ g', gas ≤ g' ∧
    ((soladyOk a t = false ∧
      FreeMemory (memoryTop (66 + a.size + t.size)) size
        [(64, wordBytes (w (soladyFmp a.size t.size + 108)))] ∧
      Known CODE message 0x950 (w 0 :: rest) size
        [(64, wordBytes (w (soladyFmp a.size t.size + 108)))] g' state substate rd e) ∨
    (soladyOk a t = true ∧ ∃ cached,
      Known CODE message 0xd04 (soladyCalls x y a.size t.size cached rest) size
        (soladyInputs h r s a t cached) g' state substate rd e))

-- Both jumps return through different stacks, and the success path saves an unnamed word.
set_option maxHeartbeats 2100000 in
private theorem dispatch (hn : a.size + t.size < 2 ^ 31)
    (hroom : rest.length + 24 ≤ 1024) (hs : soladyFmp a.size t.size + 107 ≤ size)
    (hm : FreeMemory (memoryTop (66 + a.size + t.size)) size
      [(64, wordBytes (w (soladyFmp a.size t.size + 108)))]) (hg : 79 ≤ g) :
    HoareGA fork (Known CODE message 0xce4
      (w a.size :: checkedStack x y a.size t.size (soladyOk a t) rest)
      size (soladyCore h r s a t) g state substate rd)
      (soladyReady message state substate rd x y h r s a t rest size (g - 79)) := by
  have hf : soladyFmp a.size t.size + 108 < 2 ^ 32 := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT padded
    omega
  have hb : structAt a.size t.size + 192 < 2 ^ 32 := by unfold soladyFmp at hf; omega
  have ha : authAt t.size + 32 + a.size + 32 ≤ soladyFmp a.size t.size := by
    unfold soladyFmp structAt challengeAt passkeyFmp padded; omega
  unfold checkedStack soladyReady
  cases soladyOk a t
  · walk_to 2384
    refine Triple.of_imp fun _ hk => ⟨g - 74, by omega,
      .inl ⟨trivial, by simpa only [Nat.add_assoc] using hm, ?_⟩⟩
    exact Known.weaken_facts hk (by simp [soladyCore, soladyWords])
  · walk_to 3309
    refine Triple.seq (mload_wGA (word := w (authAt t.size)) (by omega)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by left) (by omega)) ?_
    simp only [Nat.sub_sub, Nat.reduceAdd]
    walk_to 3315
    rw [add_w, add_w]
    refine Triple.seq (mload_insideGA (by omega)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by omega) (by omega)) ?_
    refine Triple.exists_pre fun v => ?_
    simp only [Nat.sub_sub, Nat.reduceAdd]
    walk_to 3332
    rw [add_w]
    refine Triple.of_imp fun _ hk => ⟨g - 79, by omega, .inr ⟨trivial, v, ?_⟩⟩
    simp only [soladyInputs, soladyCalls, soladySaved, soladyRest, Nat.add_assoc]
    exact Known.weaken_facts hk (by simp [soladyCore, soladyWords])

def SOLADY_TARGET_GAS : Nat := 6

/-- Select SHA-256 after success and address zero after failure. -/
theorem solady_target (hfork : .fusaka ≤ fork) {ok : Bool}
    (hroom : rest.length + 2 ≤ 1024) (hg : SOLADY_TARGET_GAS ≤ g) :
    HoareGA fork (Known CODE message 0xd06 (w (boolNat ok) :: rest)
      size facts g state substate rd)
      (Known CODE message 0xd09 (w (if ok then 2 else 0) :: rest)
        size facts (g - SOLADY_TARGET_GAS) state substate rd) := by
  unfold SOLADY_TARGET_GAS at hg
  gstep; gstep
  cases ok <;> exact Triple.of_imp fun _ hk => hk

def SOLADY_CHECK_GAS : Nat := SOLADY_START_GAS + 92 + 161 + 91 + 82 + 79

/-- Run WebAuthn up to the first SHA-256 call or return false if a check fails. -/
theorem solady_check (hfork : .fusaka ≤ fork) (hh : h < 2 ^ 256)
    (hr : r < 2 ^ 256) (hs : s < 2 ^ 256) (hn : a.size + t.size < 2 ^ 31)
    (hroom : rest.length + 24 ≤ 1024) (hsize : size ≤ soladyFmp a.size t.size + 31)
    (hg : SOLADY_CHECK_GAS + growth size (soladyFmp a.size t.size + 107) ≤ g) :
    HoareGA fork (Known CODE message 0xc0d
      (w y :: w x :: w (structAt a.size t.size) :: 1#256 ::
        w (challengeAt a.size t.size) :: 2384#256 :: rest)
      size (soladyFacts h r s a t) g state substate rd)
      (soladyReady message state substate rd x y h r s a t rest
        (memSize size (soladyFmp a.size t.size + 107))
        (g - SOLADY_CHECK_GAS - growth size (soladyFmp a.size t.size + 107))) := by
  unfold SOLADY_CHECK_GAS at hg ⊢
  have hm := le_memSize' size (soladyFmp a.size t.size + 107)
  have hfree := (solady_memory hsize hn).2.2.2.2.1
  refine Triple.seq (solady_start hfork hh hr hs hn hroom (by omega)) ?_
  refine Triple.exists_pre fun g' => Triple.pure_pre fun hg' => ?_
  refine Triple.seq (solady_prefix hfork hn hroom hm (by omega)) ?_
  refine Triple.seq (solady_compare hfork hn hroom hm (by omega)) ?_
  refine Triple.seq (solady_type hfork hn hroom hm (by omega)) ?_
  refine Triple.seq (solady_flags hfork hn hroom hm (by omega)) ?_
  refine Triple.seq (dispatch hn hroom hm hfree (by omega)) ?_
  refine Triple.of_imp fun _ ⟨gFinal, hl, hk⟩ => ⟨_, ?_, hk⟩
  apply Nat.le_trans _ hl
  have hgas := Nat.sub_le_sub_right hg' 505
  simp only [Nat.sub_sub] at hgas ⊢
  rw [Nat.add_right_comm SOLADY_START_GAS] at hgas
  exact hgas

/-- The first output replaces just the saved word. The authenticator bytes remain intact. -/
theorem solady_first_keep (h r s : Nat) (a t : ByteArray) (cached : U256) :
    keep (authAt t.size + 32 + a.size) 32 (soladyInputs h r s a t cached) =
      (CLIENT_DATA_AT + 32, clientData h t) :: (authAt t.size + 32, a) ::
        soladyWords r s a.size t.size := by
  have ha : 96 ≤ authAt t.size := by unfold authAt CLIENT_DATA_AT; omega
  have hb : authAt t.size + 32 + a.size + 32 ≤ structAt a.size t.size := by
    unfold structAt challengeAt passkeyFmp padded; omega
  unfold soladyInputs soladyWords
  rw [keep_cons_in (by rw [size_wordBytes]; decide) (by omega) (by rw [size_wordBytes]; omega),
    keep_cons_lo (by rw [solady_client_size]; unfold authAt; omega), keep_cons_lo (by omega),
    keep_cons_before (by omega), keep_cons_after (by omega), keep_cons_after (by omega),
    keep_nil']

/-- The second output lies entirely below the free pointer slot and both hash inputs. -/
theorem solady_second_keep (h r s : Nat) (a t out : ByteArray) :
    let fs := (authAt t.size + 32 + a.size, out) ::
      (CLIENT_DATA_AT + 32, clientData h t) :: (authAt t.size + 32, a) ::
        soladyWords r s a.size t.size
    keep 1 32 fs = fs := by
  have ha : 96 ≤ authAt t.size := by unfold authAt CLIENT_DATA_AT; omega
  dsimp only [soladyWords]
  rw [keep_cons_hi (by omega), keep_cons_hi (by decide), keep_cons_hi (by omega),
    keep_cons_after (by decide), keep_cons_after (by omega), keep_cons_after (by omega),
    keep_nil']

end P256KeyVerifier
