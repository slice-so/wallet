import WeightedSignatures.Spec
import CompositeKeyVerifier
import P256KeyVerifier

namespace WeightedSignatures

open EthLib.Base (Fork byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic
open CompositeKeyVerifier (parseMembers parseEntries)

variable {fork : Fork} {top msg : Message fork} {start state : TransactionState}
  {v bound : Nat} {key sig : ByteArray}

/-- Each STATICCALL inherits the precompile map, and its starting account and code
reads agree with those at the validator. -/
private theorem Ready.child (h : Ready top start) (htx : msg.txEnv = top.txEnv)
    (hr : ReadsAs state start) : Ready msg state :=
  ⟨⟨by rw [htx]; exact h.recover.1, codeHash_of_readsAs hr h.recover.2⟩,
   ⟨by rw [htx]; exact h.sha.1, codeHash_of_readsAs hr h.sha.2⟩,
   ⟨by rw [htx]; exact h.p256.1, codeHash_of_readsAs hr h.p256.2⟩,
   ⟨by rw [htx]; exact h.zero.1, codeHash_of_readsAs hr h.zero.2⟩,
   h.fallbackCode.of_readsAs hr, h.canary.of_readsAs hr⟩

private theorem p256Signed (hf : .fusaka ≤ fork) (ready : Ready top start)
    (hh : bound < 2 ^ 256) (hk : key.size < 65536) (hs : sig.size < 65536)
    (accepted : Accepting top start v (verifyCalldata key bound sig))
    (code : VerifierCode top start v P256KeyVerifier.CODE) :
    P256KeyVerifier.accepts P256KeyVerifier.precompileValid key bound sig := by
  obtain ⟨msg, state, sub, child, hm, hr, run, err, yes⟩ :=
    CompositeKeyVerifier.output_of_accepting accepted
  obtain ⟨hc, hd, hv, hp, tx, -⟩ := code.message hr hm
  have r := ready.child tx hr
  obtain ⟨words, -, sound⟩ := P256KeyVerifier.verify_sound hf hc hd hv hp hh
    (by omega) (by omega) r.sha r.p256 r.zero r.fallbackCode run err
  apply (P256KeyVerifier.accepts_canary r.canary).mp
  apply sound
  apply yes
  rcases words with w | w <;> rw [w, CompositeKeyVerifier.size_resultWord] <;> decide

/-- Member lengths come from the key's two-byte fields. A parsed address is nonzero. -/
private theorem memberBounds {n pos : Nat} {members : List ByteArray}
    (hp : parseMembers key n pos = some members) (member : ByteArray) (hm : member ∈ members) :
    member.size < 65536 ∧ (member.size = 20 → 0 < beAt member 0 20) := by
  induction n generalizing pos members with
  | zero =>
    simp only [parseMembers, Option.some.injEq] at hp
    simp [← hp] at hm
  | succ n ih =>
    rw [parseMembers] at hp
    split at hp
    · cases hp
    rename_i fit
    split at hp
    · cases hp
    rename_i nonzero
    obtain ⟨rest, parsed, rfl⟩ := Option.map_eq_some_iff.mp hp
    rcases List.mem_cons.mp hm with rfl | tail
    · have h := beAt2_lt key pos
      rw [Recovery.size_slice (by omega)]
      refine ⟨by omega, fun h20 => ?_⟩
      rw [beAt_slice (by omega), Nat.add_zero]
      omega
    · exact ih parsed tail

/-- Entry lengths also come from two bytes, independently of the outer ABI bound. -/
private theorem entryBound {pos : Nat} {entries : List (Nat × ByteArray)}
    (hp : parseEntries sig pos = some entries) (e : Nat × ByteArray) (he : e ∈ entries) :
    e.2.size < 65536 := by
  induction entries generalizing pos with
  | nil => simp at he
  | cons first rest ih =>
    have inside := (CompositeKeyVerifier.parseEntries_cons hp).1
    rw [CompositeKeyVerifier.parseEntries_of_lt inside] at hp
    split at hp
    · cases hp
    rename_i fit
    obtain ⟨tail, parsed, eq⟩ := Option.map_eq_some_iff.mp hp
    cases eq
    rcases List.mem_cons.mp he with rfl | later
    · have h := beAt2_lt sig (pos + 1)
      dsimp only
      rw [Recovery.size_slice (by omega)]
      omega
    · exact ih parsed later

private theorem memberSigned (hf : .fusaka ≤ fork) (ready : Ready top start)
    (htx : msg.txEnv = top.txEnv) (hr : ReadsAs state start)
    {member : ByteArray} (hh : bound < 2 ^ 256)
    (hm : member.size < 65536 ∧ (member.size = 20 → 0 < beAt member 0 20))
    (hs : sig.size < 65536)
    (signed : CompositeKeyVerifier.signs (verifierAnswers msg state) member bound sig = true) :
    MemberSigned top start msg member bound sig := by
  by_cases h : member.size = 20
  · simp only [MemberSigned, h, ↓reduceIte]
    exact ⟨hm.2 h, by simpa only [CompositeKeyVerifier.signs, h, ↓reduceIte, decide_eq_true_eq]
      using signed⟩
  simp only [MemberSigned, h, ↓reduceIte]
  simp only [CompositeKeyVerifier.signs, h, ↓reduceIte, verifierAnswers, decide_eq_true_eq] at signed
  constructor
  · intro code
    exact p256Signed hf (ready.child htx hr) hh
      (by rw [Recovery.size_slice (Nat.le_refl _)]; omega) hs signed (code.of_readsAs htx hr)
  · intro _
    obtain ⟨m, s, u, child, sent, same, rest⟩ := signed
    exact ⟨m, s, u, child, sent, same.trans hr, rest⟩

private theorem compositeSigned (hf : .fusaka ≤ fork) (ready : Ready top start)
    (hh : bound < 2 ^ 256) (hk : key.size < 65536) (hs : sig.size < 65536)
    (accepted : Accepting top start v (verifyCalldata key bound sig))
    (code : VerifierCode top start v CompositeKeyVerifier.CODE) :
    CompositeSigned top start v key bound sig := by
  obtain ⟨msg, state, sub, child, hm, hr, run, err, yes⟩ :=
    CompositeKeyVerifier.output_of_accepting accepted
  obtain ⟨hc, hd, hv, hp, tx, target⟩ := code.message hr hm
  have fork' := Nat.le_trans (by decide : Fork.shapella ≤ .fusaka) hf
  obtain ⟨words, -, sound⟩ := CompositeKeyVerifier.verify_sound fork' hc hd hv hp hh
    (by omega) (by omega) (ready.child tx hr).recover run err
  have valid := sound (yes (by
    rcases words with w | w <;> rw [w, CompositeKeyVerifier.size_resultWord] <;> decide))
  rw [target] at valid
  refine ⟨msg, state, hm, hr, valid, ?_⟩
  obtain ⟨-, -, -, members, entries, pm, pe, -, -, all⟩ := valid
  intro ms es hm' he' e he
  obtain rfl := Option.some.inj (pm.symm.trans hm')
  obtain rfl := Option.some.inj (pe.symm.trans he')
  obtain ⟨idx, signed⟩ := all e he
  exact ⟨idx, memberSigned hf ready tx hr (BitVec.isLt _)
    (memberBounds pm _ (List.getElem_mem idx)) (entryBound pe e he) signed⟩

theorem keySigned (hf : .fusaka ≤ fork) (ready : Ready top start)
    (hh : bound < 2 ^ 256) (hk : key.size < 65536) (hs : sig.size < 65536)
    (accepted : Accepting top start v (verifyCalldata key bound sig)) :
    KeySigned top start v key bound sig :=
  ⟨p256Signed hf ready hh hk hs accepted, compositeSigned hf ready hh hk hs accepted,
    fun _ _ => accepted⟩

end WeightedSignatures
