import WeightedValidator.Proofs.ClearHeader

namespace WeightedValidator.Config

open EthLib.Base (Fork U256 Address)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {imm : Immutables} {fork : Fork} {message : Message fork}
  {s : TransactionState} {ss : Substate} {gas : Nat}

variable {flag len : U256} {r : TransactionState} {x cost : Nat} {xs : List Nat}
  {effect : TransactionState → Prop} {Q : Evm fork Nat → Prop}

/-- Only the as yet unvisited slots determine the rest of the path. -/
private theorem preserveChain {a self : Address} (path : Chain s self a x xs)
    (same : ∀ i ∈ xs, record r self a i = record s self a i) : Chain r self a x xs := by
  induction path with
  | nil => exact .nil
  | @cons i is ne keys _ ih =>
    refine .cons ne keys ?_
    rw [same i (List.mem_cons_self ..)]
    exact ih fun j hj => same j (List.mem_cons_of_mem _ hj)

-- The compiler re-computes the nested mapping key and preserves the high eight bytes.
set_option maxHeartbeats 1300000 in
private theorem deleteOwner {next : U256} (hf : .shapella ≤ fork) (can : CanStore message s)
    (hx : x < 2 ^ 160) (same : ReadsAs r s) (hg : 115000 + cost ≤ gas)
    (post : ∀ t u g, cost ≤ g →
      SlotUpdate s t message.currentTarget (ownerSlot message.caller (w x))
        (owner (record s message.currentTarget message.caller x) 0 0 false) →
      HoareG fork (Known (codeWith imm) message 0x1850
        [next,flag,len,68#256,314#256,0x8a91b0e3#256] 96 [(64,wordBytes 128#256)]
        g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x18ef
      [next,w x,flag,len,68#256,314#256,0x8a91b0e3#256] 96 [(64,wordBytes 128#256)]
      gas r ss .empty) Q := by
  cfg_to 0x1921
  rw [mask160r hx,ownerKey]
  refine loadThen (cost := 112000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro b c g low reads
  simp only [Nat.reduceAdd]
  cfg_to 0x1945
  have clear (v : U256) :
      bitwiseAnd 0xffffffffffffffff000000000000000000000000000000000000000000000000#256 v =
      owner v 0 0 false := by
    simp only [owner, bitwiseAnd, show Bool.toNat false = 0 by rfl, w, Nat.zero_mul, BitVec.or_zero]
    exact BitVec.and_comm ..
  rw [read_eq same,clear]
  have before := reads.trans same
  refine writeThen (cost := 100 + cost) hf (by validator_code) (by validator_code)
    (canRead can before) (by omega) ?_
  intro t u g' low' update
  simp only [Nat.reduceAdd]
  cfg_to 0x1850
  refine keepMem (post t u _ (by omega) (beforeRead before update)) ?_
  simp

-- The next link is read before deletion even if the proxy emits OwnerRemoved.
set_option maxHeartbeats 2000000 in
private theorem clearOne (hf : .shapella ≤ fork) (can : CanStore message s)
    (hx : x < 2 ^ 160) (same : ReadsAs r s) (hg : 125000 + cost ≤ gas)
    (post : ∀ t u g, cost ≤ g →
      SlotUpdate s t message.currentTarget (ownerSlot message.caller (w x))
        (owner (record s message.currentTarget message.caller x) 0 0 false) →
      HoareG fork (Known (codeWith imm) message 0x1850
        [w (link (record s message.currentTarget message.caller x)),flag,len,68#256,314#256,0x8a91b0e3#256]
        96 [(64,wordBytes 128#256)] g t u .empty) Q) :
    HoareG fork (Known (codeWith imm) message 0x186e
      [w x,flag,len,68#256,314#256,0x8a91b0e3#256] 96 [(64,wordBytes 128#256)]
      gas r ss .empty) Q := by
  cfg_to 0x189e
  rw [mask160r hx,ownerKey]
  refine loadThen (cost := 120000 + cost) hf (by validator_code) (by validator_code) (by omega) ?_
  intro b c g low reads
  simp only [Nat.reduceAdd]
  cfg_to 0x18ac
  rw [linkBitsRight,read_eq same]
  by_cases emit : isZero flag = 0
  · cfg_to 0x18ee
    refine emitThen (cost := 115000 + cost) (by validator_code) (by validator_code) can.1
      (by decide) (by decide) (by omega) ?_
    intro u g' low'
    simp only [Nat.reduceAdd]
    refine keepMem (deleteOwner hf can hx (reads.trans same) low' post) ?_
    simp
  · cfg_to 0x18ef
    refine keepMem (deleteOwner hf can hx (reads.trans same) (by omega) post) ?_
    simp

private theorem sentinel (a : Address) (hx : x < 2 ^ 160) :
    equal a.toU256 (w x) = if x = a.toU256.toNat then 1 else 0 := by
  have h := equal_w (a := a.toU256.toNat) a.toU256.isLt (b := x) (by omega)
  simpa [w,eq_comm] using h

/-- Each iteration consumes one link. The sentinel ends the loop independently of ownerCount. -/
theorem clearLoop (hf : .shapella ≤ fork) (can : CanStore message s)
    (path : Chain s message.currentTarget message.caller x xs)
    (hx : x < 2 ^ 160) (same : ReadsAs r s) (hg : 365000 + 130000 * xs.length ≤ gas)
    (post : ∀ z, Clears message.currentTarget message.caller z s xs → effect z) :
    HoareG fork (Known (codeWith imm) message 0x1850
      [w x,flag,len,68#256,314#256,0x8a91b0e3#256] 96 [(64,wordBytes 128#256)]
      gas r ss .empty) (Result True effect) := by
  induction xs generalizing s r ss gas x with
  | nil =>
    cases path
    cfg_to 0x186d
    rw [mask160r hx,sentinel _ hx,ite_eq_left rfl]
    cfg_to 0x194a
    exact clearHeader hf can (by omega) same post
  | cons i is ih =>
    cases path with
    | cons ne keys rest =>
      cfg_to 0x186d
      rw [mask160r hx,sentinel _ hx,ite_eq_right ne]
      cfg_to 0x186e
      simp only [List.length_cons] at hg
      refine clearOne (cost := 365000 + 130000 * is.length) hf can hx same (by omega) ?_
      intro t u g low update
      have tail := preserveChain (r := t) rest (fun j hj => update.other _ _ (.inr (keys j hj)))
      exact ih (canWrite can update) tail (linkBound _) (ReadsAs.refl _) low
        (fun z hz => post z (.cons update hz))

end WeightedValidator.Config
