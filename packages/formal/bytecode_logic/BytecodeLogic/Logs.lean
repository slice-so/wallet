import BytecodeLogic.Frames

/-! # LOG on known frames

The data is empty at any offset or comes from a known range of memory.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts

/-- LOG appends the same entry to the logs and simulated logs without growing memory. -/
theorem log_knownGA {fork : Fork} {code : ByteArray} {message : Message fork}
    {pc size gas : Nat} {facts : List (Nat × ByteArray)} {state : State.TransactionState}
    {ss : Substate} {rd data : ByteArray} {start len : U256} {topics rest : List U256}
    {n : Fin 5} {byte : UInt8}
    (ht : topics.length = n.val) (hlt : pc < code.size) (hb : code[pc] = byte)
    (hd : Op.decode byte = some (.log n)) (hs : message.isStatic = false)
    (hdata : (len = 0 ∧ data = .empty) ∨
      (start.toNat, data) ∈ facts ∧ data.size = len.toNat)
    (hg : logCost n.val len ≤ gas) :
    let entry : Blocks.Log :=
      { address := message.currentTarget
        topics := topics.map U256.toBeBytes, data := data }
    HoareGA fork (Known code message pc (start :: len :: (topics ++ rest)) size facts gas
      state ss rd)
      (Known code message (pc + 1) rest size facts (gas - logCost n.val len) state
        { ss with
          logs := ss.logs.push entry
          simulatedLogs := ss.simulatedLogs.push entry } rd) := by
  rintro entry e ⟨hat, sz, md, all⟩
  have info : extendMemory e.memory.size [(start, len)] = ⟨0, 0⟩ ∧
      memoryReadBytes e.memory start.toNat len.toNat = data := by
    rcases hdata with ⟨rfl, rfl⟩ | ⟨mem, hlen⟩
    · exact ⟨extendMemory_of_length_eq_zero _ _, rfl⟩
    · obtain ⟨bound, read⟩ := all _ mem
      rw [← hlen]
      exact ⟨extendMemory_of_le (by rw [← hlen]; exact bound), read⟩
  obtain ⟨z, hr, hz⟩ := logGA (fork := fork) (start := start) (size := len) (rest := rest)
    ht hlt hb hd hs
    (by rw [info.1]; exact hg) e hat
  rw [info.1] at hz
  dsimp only at hz
  rw [memoryExtend_zero, info.2, Nat.add_zero] at hz
  have hm := hz.2.2.2.2.2.1
  exact ⟨z, hr, by rw [hm]; exact hz, by rw [hm]; exact sz, md, by rw [hm]; exact all⟩

end BytecodeLogic
