import WeightedValidator.Proofs.InstallFinish
import WeightedValidator.Proofs.InstallStart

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

/-- After the canonical payload check, the two hash writes, array guards, sentinel,
owner loop, threshold check and final event form one execution through STOP or REVERT. -/
theorem fillRoot {xs : List Pair} {target : Nat} {len : U256} {initial : TransactionState}
    (hf : .shapella ≤ fork) (can : CanStore message s) (same : ReadsAs s initial)
    (empty : total (read initial message.currentTarget (slot message.caller 0)) = 0)
    (hn : xs.length ≤ 256) (hq : target < 2 ^ 24)
    (ids : ∀ x ∈ xs.map Prod.fst, x < 2 ^ 160)
    (weights : ∀ x ∈ xs.map Prod.snd, x < 2 ^ 24)
    (distinct : Separated message.caller xs)
    (data : Arrays xs.length p facts) (contents : Contents xs.length facts 0 xs)
    (hp : 128 ≤ p) (top : p + 192 * xs.length + 64 ≤ 131072)
    (hs : 96 ≤ size) (bound : size ≤ 131072)
    (hg : 610000 + 880000 * xs.length ≤ gas) :
    HoareG fork (Known (codeWith imm) message 0xf29
      [key,salt,w target,w (160 + 32 * xs.length),128#256,len,68#256,314#256,0x6d61fe70#256]
      size ((64,wordBytes (w p)) :: facts) gas s ss .empty)
      (Result (Ready initial message.currentTarget message.caller xs target)
        (fun z => fills initial z message.currentTarget message.caller xs target key)) := by
  refine installHashes (cost := 370000 + 880000 * xs.length) hf can data hs (by omega) ?_
  intro t u y g fl low cu hash₂ hash₃
  have written := beforeRead same hash₂
  refine sentinelStart (cost := 250000 + 880000 * xs.length) hf cu data hn hq hp
    (by omega) hs bound (by omega) ?_ ?_
  · intro failed e stop err
    exact ⟨stop,.inl ⟨fun h => failed ⟨h.2.1,h.2.2.2.1⟩,err⟩⟩
  intro v b g' low' pos nonzero head
  obtain ⟨sep₂,sep₃,keys⟩ := distinct pos
  have before : read u message.currentTarget (slot message.caller 0) =
      read initial message.currentTarget (slot message.caller 0) :=
    (hash₃.other _ _ (.inr sep₃)).trans (written.other _ _ (.inr sep₂))
  have start : total (read v message.currentTarget (slot message.caller 0)) = 0 := by
    have write : read v message.currentTarget (slot message.caller 0) =
        putHead (read u message.currentTarget (slot message.caller 0)) message.caller.toU256.toNat :=
      head.written
    rw [write,headTotal,before,empty]
  have clear : ∀ x ∈ xs, record v message.currentTarget message.caller x.1 =
      record initial message.currentTarget message.caller x.1 :=
    fun x m => (head.other _ _ (.inr (Ne.symm (keys x m).1))).trans
      ((hash₃.other _ _ (.inr (keys x m).2.2)).trans (written.other _ _ (.inr (keys x m).2.1)))
  refine ownerLoop (cost := 245000) hf (canWrite cu head) (by simp) hn (Nat.zero_add _)
    data contents ids weights (fun x m => (keys x m).1) ?_ hp top hs bound (by omega) ?_
  · intro failed e stop err
    refine ⟨stop,.inl ⟨?_,err⟩⟩
    rintro ⟨_,_,_,_,_,fit,good,_⟩
    exact failed ⟨preserve good clear,by rw [start,Nat.zero_add]; exact fit⟩
  intro r c g'' size' budget cr room lim valid writes sum
  rw [start,Nat.zero_add] at sum
  refine loopFinish hf cr (data.more (by omega)) hn hq ?_ (by omega) top room lim budget ?_
  · rw [sum]
    refine ⟨fun h => h.2.2.2.2.1,fun enough => ⟨empty,pos,hn,nonzero,enough,?_,?_,sep₂,sep₃,?_⟩⟩
    · rw [← sum]; exact totalBound _
    · exact preserve valid (fun x m => (clear x m).symm)
    · exact fun x m => (keys x m).2
  exact fun z last => ⟨t,u,v,r,written,hash₃,head,writes,sum,last⟩

end WeightedValidator.Config.Install
