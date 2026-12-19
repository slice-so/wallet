import WeightedValidator.Proofs.InstallLoop

namespace WeightedValidator.Config.Install

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}
  {i n id amount p size cost : Nat} {tail : List U256}
  {flag key q salt : U256} {facts : List (Nat × ByteArray)} {Q : Evm fork Nat → Prop}

variable {len : U256} {target : Nat} {effect : TransactionState → Prop}

def finalStack (flag key salt q : U256) (n : Nat) (len : U256) :=
  [flag,key,salt,q,w (160 + 32 * n),128#256,len,68#256,314#256,0x6d61fe70#256]

-- A proxy emits the final configuration event. Both paths return empty bytes.
set_option maxHeartbeats 2600000 in
theorem loopReturn (hf : .shapella ≤ fork) (can : CanStore message s) (data : Arrays n p facts)
    (hp : 128 ≤ p) (top : p + 64 ≤ 131072) (hs : 96 ≤ size) (bound : size ≤ 131072)
    (hg : 120000 ≤ gas) (post : ∀ t, ReadsAs t s → effect t) :
    HoareG fork (Known (codeWith imm) message 0x16c9 (finalStack flag key salt q n len)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) (Result True effect) := by
  unfold finalStack
  cfg_to 0x16ce
  by_cases emit : isZero flag = 0
  case neg =>
    cfg_to 0x13b
    exact finish trivial (post s (ReadsAs.refl _))
  cfg_to 0x16d3
  scratch 0 with data
  cfg_to 0x16da
  scratch 32 with data
  cfg_to 0x16e0
  refine loadThen (cost := 116000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x16e3
  scratch 32 with data
  cfg_to 0x16e8
  refine loadThen (cost := 112000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro b c g' low' reads
  simp only [Nat.reduceAdd]
  cfg_to 0x16f3
  refine store (cost := 60000) (by validator_code) (by validator_code)
    bound (by omega) (by omega) ?_
  intro S G _ _ lim budget
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  cfg_to 0x16fd
  rw [add_w p 32]
  refine store (cost := 5000) (by validator_code) (by validator_code)
    lim (by omega) (by omega) ?_
  intro S' G' _ room _ budget'
  simp only [Nat.reduceAdd]
  ekeep
  rw [keepHigh data (by omega)]
  cfg_to 0x172b
  have length : sub (add (w p) 64#256) (w p) = 64#256 := by
    rw [sub,add,BitVec.sub_eq_iff_eq_add,BitVec.add_comm]
  rw [length]
  refine emitThen (cost := 500) (by validator_code) (by validator_code) can.1
    (.inr (by rw [w_toNat (by omega)]; exact room)) (by decide) (by omega) ?_
  intro u g'' low''
  simp only [Nat.reduceAdd]
  cfg_to 0x13b
  exact finish trivial (post b (reads.trans same))

-- Check the threshold against the accumulated total, then pack threshold and ownerCount.
set_option maxHeartbeats 3100000 in
theorem loopFinish {valid : Prop} (hf : .shapella ≤ fork) (can : CanStore message s) (data : Arrays n p facts)
    (hn : n ≤ 256) (hq : target < 2 ^ 24)
    (guard : valid ↔ target ≤ total (read s message.currentTarget (slot message.caller 0)))
    (hp : 128 ≤ p) (top : p + 64 ≤ 131072) (hs : 96 ≤ size) (bound : size ≤ 131072)
    (hg : 245000 ≤ gas)
    (post : ∀ t, SlotUpdate s t message.currentTarget (slot message.caller 0)
      (confirm (read s message.currentTarget (slot message.caller 0)) target n) → effect t) :
    HoareG fork (Known (codeWith imm) message 0x15ea
      (w n :: finalStack flag key salt (w target) n len)
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) (Result valid effect) := by
  unfold finalStack
  cfg_to 0x15f0
  scratch 0 with data
  cfg_to 0x15f5
  scratch 32 with data
  cfg_to 0x15fa
  refine loadThen (cost := 241000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x160a
  rw [← slot,lowBits,mask24r hq,greaterThan_w (by omega)
    (Nat.lt_trans (totalBound _) (by decide))]
  by_cases enough : target ≤ total (read s message.currentTarget (slot message.caller 0))
  case neg =>
    rw [ite_eq_left (Nat.lt_of_not_ge enough)]
    have failed : Closes (fork := fork) (Result valid effect) :=
      fun _ stop err => ⟨stop,.inl ⟨fun h => enough (guard.mp h),err⟩⟩
    throw_at 0x163b on failed with hf, bound
  rw [ite_eq_right (Nat.not_lt.mpr enough)]
  cfg_to 0x1641
  scratch 0 with data
  cfg_to 0x1646
  scratch 32 with data
  cfg_to 0x164c
  refine loadThen (cost := 236000) hf (by validator_code) (by validator_code) (by omega) ?_
  intro b c g' low' reads
  simp only [Nat.reduceAdd]
  cfg_to 0x164e
  refine Triple.seq (load (a := 128) (v := w n) (by validator_code) (by validator_code)
    (by decide) (by simp [data.1]) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x16c8
  rw [read_eq same,mask16 (by omega : n < 2 ^ 16),mask24r hq]
  have field : bitwiseAnd (w (target * 16777216))
      0xffffffff0000ffffffffffffffffffffffffffffffffffffffffffffffffffff#256 =
      w (target * 16777216) := kept (n := 48) (by omega) (by decide) (by decide)
  rw [mulField 16777216 target, field, mulField 411376139330301510538742295639337626245683966408394965837152256 n]
  have before := reads.trans same
  refine writeThen (cost := 120000) hf (by validator_code) (by validator_code)
    (canRead can before) (by omega) ?_
  intro t u g'' low'' update
  have accepted := guard.mpr enough
  refine Triple.consequence (Q := Result True effect) ?_ (fun _ h => h) ?_
  rotate_left
  · rintro e ⟨stop, h | h⟩
    · exact (h.1 trivial).elim
    exact ⟨stop,.inr ⟨accepted,h.2⟩⟩
  refine keepMem (loopReturn hf (canWrite (canRead can before) update) data hp top hs bound low'' ?_) ?_
  · intro z after
    have write := beforeRead before update
    exact post z ⟨((after.1 _ (by simp)).2.1 _).trans write.written,
      fun a j ne => ((after.1 a (by simp)).2.1 j).trans (write.other a j ne),
      fun a => (after.1 a (by simp)).1.trans (write.accounts a),
      fun a j => ((after.1 a (by simp)).2.2 j).trans (write.transient a j),
      fun h => (after.2 h).trans (write.codes h)⟩
  · exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)

end WeightedValidator.Config.Install
