import WeightedValidator.Proofs.InstallDecode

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

variable {xs : List Pair} {target : Nat}

def encodeArgs (n target : Nat) (salt digest : U256) :=
  [w (192 + 64*n + 32),salt,w target,w (160 + 32*n),128#256,0xedc#256,
    digest,digest] ++ loaded n target salt

theorem hashCost {a : Nat} (ha : a < 2 ^ 16) : keccak256Cost (w a) ≤ 13000 := by
  rw [keccak256Cost,w_toNat (by omega)]
  change 30 + 6 * wordCount a ≤ 13000
  have := wordCount_le ha
  omega

theorem hashWords {pc a : Nat} {b : ByteArray}
    (hlt : pc < (codeWith imm).size) (hb : (codeWith imm)[pc] = 0x20)
    (hp : p < 2 ^ 256) (ha : a < 2 ^ 16)
    (mem : (p,b) ∈ facts) (length : b.size = a) (hg : 13000 ≤ gas) :
    HoareG fork (Known (codeWith imm) message pc (w p :: w a :: tail) size facts gas s ss .empty)
      (Known (codeWith imm) message (pc+1) (keccak b :: tail) size facts
        (gas - keccak256Cost (w a)) s ss .empty) :=
  (keccak256_knownGA hlt hb (by rw [w_toNat hp]; exact mem)
    (by rw [w_toNat (by omega),length]) (Nat.le_trans (hashCost ha) hg)).toG

-- CALLDATACOPY hashes the payload itself, excluding the outer bytes offsets and length.
set_option maxHeartbeats 2300000 in
theorem hashPayload (hf : .shapella ≤ fork)
    (hd : message.data = installData (payload xs target salt))
    (hn : xs.length ≤ 256) (bound : size ≤ 131072) (hg : 130000 + cost ≤ gas)
    (post : ∀ S g, cost ≤ g → 96 ≤ S → S ≤ 131072 →
      HoareG fork (Known (codeWith imm) message 0x39f1
        (encodeArgs xs.length target salt (keccak (payload xs target salt)))
        S ((64,wordBytes (w (192 + 64*xs.length))) :: decoded xs) g s ss .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0xeaa (loaded xs.length target salt)
      size ((64,wordBytes (w (192 + 64*xs.length))) :: decoded xs) gas s ss .empty) Q := by
  let k := 192 + 64 * xs.length
  have fit : k < 2 ^ 16 := by unfold k; omega
  have top := memSize_lt (e := k+k) bound (by unfold k; omega) (by decide)
  have spent := growth_le top
  have enough : memoryGasCost 131072 ≤ 49000 := by decide
  have count := wordCount_le fit
  have data := decodedArrays (pairs := xs) (p := k) (Nat.le_refl _)
  have apart : ∀ f ∈ ((64,wordBytes (w k)) :: decoded xs), f.1 + f.2.size ≤ k := by
    intro f m
    rcases List.mem_cons.mp m with rfl | m
    · simp [k,size_wordBytes]; omega
    exact (data.2.2 f m).2
  unfold loaded
  cfg_to 0x39e6
  refine Triple.seq (calldatacopy_wGA (start := k) (off := 68) (len := k)
    (by unfold k; omega) (by omega) (by decide) (by omega)
    (by validator_code) (by validator_code) (by omega)).toG ?_
  simp only [Nat.reduceAdd]
  rw [keep_all_apart (fun f mem => .inl (apart f mem))]
  have copied : (⟨(bufferRead message.data 68 k).toArray⟩ : ByteArray) = payload xs target salt :=
    copiedPayload hd
  rw [copied]
  have gasLeft : 73000 + cost ≤ gas - 47 - (3 + 3 * wordCount k + growth size (k + k)) := by omega
  generalize gas - 47 - (3 + 3 * wordCount k + growth size (k + k)) = rem at gasLeft ⊢
  cfg_to 0x39ec
  rw [add_w]
  refine store (cost := 17000 + cost) (by validator_code) (by validator_code)
    top (by omega) (by omega) ?_
  intro S G _ room lim budget
  simp only [Nat.reduceAdd]
  have len : (payload xs target salt).size = k := payloadSize ..
  rw [keep_all_apart (by
    intro f mem
    rcases List.mem_cons.mp mem with rfl | m
    · exact .inl (by simp only [len]; omega)
    · exact .inl (Nat.le_trans (apart f m) (by omega)))]
  cfg_to 0xec2
  rw [sub_w (by omega) (by omega), show 192 + (64 * xs.length + (192 + 64 * xs.length)) - k = k by unfold k; omega]
  refine Triple.seq (hashWords (a := k) (p := k) (by validator_code) (by validator_code)
    (by omega) fit (List.mem_cons_of_mem _ (List.mem_cons_self ..)) len (by omega)) ?_
  simp only [Nat.reduceAdd]
  have charge := hashCost fit
  have gasAfter : cost + 1000 ≤ G - 35 - keccak256Cost (w k) := by omega
  generalize G - 35 - keccak256Cost (w k) = rest at gasAfter ⊢
  cfg_to 0x39f1
  rw [add_w 32,Nat.add_comm 32]
  refine keepMem (post S _ (by omega) (by omega) lim) ?_
  exact fun _ mem => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ mem)

end WeightedValidator.Config.Install
