import BytecodeLogic.Unnamed

/-!
# Words in memory

A 32-byte buffer represents the word obtained by reading its bytes in big-endian order.
-/

namespace BytecodeLogic

open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

/-- A complete word of return data can serve as a word fact for MLOAD. -/
theorem peek_word {b : ByteArray} (hb : b.size = 32) :
    wordBytes (w (beAt b 0 32)) = b := by
  rw [← loadWord_eq, wordBytes_loadWord (by omega), memoryReadBytes_of_size hb]

open EthLib.Base (Fork U256)
open EthLib.Execution

/-- Load a word contained in a larger known range without changing the fact list. -/
theorem peek_load {fork : Fork} {message : Message fork} {code rd : ByteArray}
    {pc size g p : Nat} {rest : List U256} {facts : List (Nat × ByteArray)}
    {state : State.TransactionState} {substate : Substate} {x : U256}
    (hp : p < 2 ^ 256) (hlt : pc < code.size) (hop : code[pc] = 0x51)
    (read : ∀ M, HoldsAll M facts → Holds M p (wordBytes x)) (hg : 3 ≤ g) :
    HoareGA fork (Known code message pc (w p :: rest) size facts g state substate rd)
      (Known code message (pc + 1) (x :: rest) size facts (g - 3) state substate rd) := by
  refine Triple.consequence (mload_wGA (facts := (p, wordBytes x) :: facts)
    (message := message) (size := size) (rest := rest) (state := state)
    (substate := substate) (returnData := rd)
    hp hlt hop List.mem_cons_self hg) ?_ ?_
  · intro e hk
    refine ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
    intro q hq
    rcases List.mem_cons.mp hq with rfl | h
    · exact read _ hk.2.2.2
    · exact hk.2.2.2 q h
  · exact fun _ hk => hk.mono fun _ h => List.mem_cons_of_mem _ h

/-- High bytes of a loaded word agree with the named range they overlap. -/
theorem peek_high {M b : ByteArray} {p q i n k : Nat} {x : U256}
    (hx : Holds M p (wordBytes x)) (hb : Holds M q b)
    (hn : n + k = 32) (hoff : p = q + i) (hi : i + n ≤ b.size) :
    x.toNat / 256 ^ k = beAt b i n := by
  have ha : beAt (wordBytes x) 0 (n + k) = x.toNat := by
    rw [hn, wordBytes_toNat, beAt_word]
    exact Nat.mod_eq_of_lt x.isLt
  rw [← ha, beAt_div]
  apply beAt_congr
  intro t ht
  rw [← hx.byteAtOrZero_eq (by rw [size_wordBytes]; omega),
    ← hb.byteAtOrZero_eq (by omega), hoff, Nat.zero_add, Nat.add_assoc]

end BytecodeLogic
