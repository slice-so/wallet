import WeightedValidator.Proofs.InstallDeny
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

variable {len : U256} {target : Nat}

-- The first two writes use the same hash of the supplied payload.
set_option maxHeartbeats 1500000 in
theorem installHashes (hf : .shapella ≤ fork) (can : CanStore message s)
    (data : Arrays n p facts) (hs : 96 ≤ size) (hg : 235000 + cost ≤ gas)
    (post : ∀ t u v g flag, cost ≤ g → CanStore message u →
      SlotUpdate s t message.currentTarget (slot message.caller 2) key →
      SlotUpdate t u message.currentTarget (slot message.caller 3) key →
      HoareG fork (Known (codeWith imm) message 0xf6e
        [flag,key,salt,q,w (160 + 32 * n),128#256,len,68#256,314#256,0x6d61fe70#256]
        size ((64,wordBytes (w p)) :: facts) g u v .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xf29
      [key,salt,q,w (160 + 32 * n),128#256,len,68#256,314#256,0x6d61fe70#256]
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  cfg_to 0xf2e
  scratch 0 with data
  cfg_to 0xf35
  scratch 32 with data
  cfg_to 0xf3d
  refine writeThen (cost := 120000 + cost) hf (by validator_code) (by validator_code) can (by omega) ?_
  intro t u g low written
  simp only [Nat.reduceAdd]
  cfg_to 0xf42
  scratch 32 with data
  cfg_to 0xf47
  have ct := canWrite can written
  refine writeThen (cost := 6000 + cost) hf (by validator_code) (by validator_code)
    ct (by omega) ?_
  intro r v g' low' stored
  simp only [Nat.reduceAdd]
  cfg_to 0xf49
  refine hashThen (cost := 1000 + cost) (Nat.le_trans (by decide) hf)
    (by validator_code) (by validator_code) (by omega) ?_
  intro hash b g'' low''
  simp only [Nat.reduceAdd]
  cfg_to 0xf6e
  have same := (ReadsAs.refl r).recordAccountRead (EthLib.Base.toAddressMasked message.caller.toU256)
  refine keepMem (post t _ b _ _ (by omega) (canRead (canWrite ct stored) same) written ?_) ?_
  · exact ⟨((same.1 _ (by simp)).2.1 _).trans stored.written,
      fun a j ne => ((same.1 a (by simp)).2.1 j).trans (stored.other a j ne),
      fun a => (same.1 a (by simp)).1.trans (stored.accounts a),
      fun a j => ((same.1 a (by simp)).2.2 j).trans (stored.transient a j),
      fun h => (same.2 h).trans (stored.codes h)⟩
  · exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)

-- Array lengths match, both the length and threshold are positive and the count fits.
set_option maxHeartbeats 3500000 in
theorem sentinelStart (hf : .shapella ≤ fork) (can : CanStore message s)
    (data : Arrays n p facts) (hn : n ≤ 256) (hq : target < 2 ^ 24)
    (hp : 128 ≤ p) (top : p + 32 ≤ 131072) (hs : 96 ≤ size) (bound : size ≤ 131072)
    (hg : 120000 + cost ≤ gas)
    (bad : ¬ (0 < n ∧ 0 < target) → Closes Q)
    (post : ∀ t u g, cost ≤ g → 0 < n → 0 < target →
      SlotUpdate s t message.currentTarget (slot message.caller 0)
        (putHead (read s message.currentTarget (slot message.caller 0)) message.caller.toU256.toNat) →
      HoareG fork (Known (codeWith imm) message 0x10a2
        (frame 0 n flag key salt (w target) [len,68#256,314#256,0x6d61fe70#256])
        size ((64,wordBytes (w p)) :: facts) g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xf6e
      [flag,key,salt,w target,w (160 + 32 * n),128#256,len,68#256,314#256,0x6d61fe70#256]
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty) Q := by
  cfg_to 0xf6f
  refine Triple.seq (load (by validator_code) (by validator_code) (small hn)
    (List.mem_cons_of_mem _ data.2.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0xf71
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0xf76
  rw [equal_w (by omega) (by omega),ite_eq_left rfl]
  cfg_to 0xfab
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0xfb0
  rw [greaterThan_w_zero (by omega)]
  by_cases pos : 0 < n
  case neg =>
    rw [ite_eq_right pos]
    throw_at 0xfe1 on (bad (fun h => pos h.1)) with hf, bound
  rw [ite_eq_left pos]
  cfg_to 0xfee
  rw [mask24 hq,greaterThan_w_zero (by omega)]
  by_cases nonzero : 0 < target
  case neg =>
    rw [ite_eq_right nonzero]
    throw_at 0x101f on (bad (fun h => nonzero h.2)) with hf, bound
  rw [ite_eq_left nonzero]
  cfg_to 0x1025
  refine Triple.seq (load (a := 128) (by validator_code) (by validator_code) (by decide)
    (List.mem_cons_of_mem _ data.1) (by omega)) ?_
  simp only [Nat.reduceAdd]
  cfg_to 0x102b
  rw [greaterThan_w (by omega) (by decide),ite_eq_right (Nat.not_lt.mpr hn)]
  cfg_to 0x1062
  scratch 0 with data
  cfg_to 0x1067
  scratch 32 with data
  cfg_to 0x106d
  refine loadThen (cost := 115000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro r v g low same
  simp only [Nat.reduceAdd]
  cfg_to 0x10a1
  have shift : mul message.caller.toU256 281474976710656#256 =
      w (message.caller.toU256.toNat * 2 ^ 48) := by
    simpa [w,mul,BitVec.mul_comm] using mulField 281474976710656 message.caller.toU256.toNat
  rw [shift,bitwiseOr,bitwiseAnd,BitVec.or_comm,BitVec.and_comm]
  refine writeThen (cost := cost) hf (by validator_code) (by validator_code)
    (canRead can same) (by omega) ?_
  intro t u g' low' update
  refine keepMem (post t u g' low' pos nonzero (beforeRead same update)) ?_
  exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)

end WeightedValidator.Config.Install
