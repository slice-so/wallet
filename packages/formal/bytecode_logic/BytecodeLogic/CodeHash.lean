import BytecodeLogic.CodeSize

/-! EXTCODEHASH records one account read. Its result need not be known to follow both branches. -/

namespace BytecodeLogic
open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution EthLib.Execution.Evm EthLib.Execution.Evm.Logic GasCosts

variable {fork : Fork}

private theorem hashMono : RunMono (fork := fork) extcodehashStep := by
  intro evm k
  simp only [extcodehashStep, bind, Except.bind]
  rw [popWord_addGas]
  rcases popWord evm with e | ⟨word, a⟩
  · exact .inl (.inl ⟨e, rfl⟩)
  simp only [Except.map]
  have access : accessAddress (addGas k a) (toAddressMasked word) =
      ((accessAddress a (toAddressMasked word)).1,
        addGas k (accessAddress a (toAddressMasked word)).2) := by
    unfold accessAddress
    split <;> rfl
  rw [access]
  generalize accessAddress a (toAddressMasked word) = pair
  rcases pair with ⟨cold, b⟩
  simp only
  by_cases low : b.gas < extcodehashCost fork cold
  · rw [(chargeGas_eq_error_iff).mpr ⟨low, rfl⟩]
    exact .inl (.inl ⟨_, rfl⟩)
  obtain ⟨lo, hi⟩ := chargeGas_addGas (k := k) low
  rw [lo, hi]
  simp only
  generalize ({ b with gas := b.gas - extcodehashCost fork cold } : Evm fork Nat) = c
  have recEq : recordAccountRead (addGas k c) (toAddressMasked word) =
      addGas k (recordAccountRead c (toAddressMasked word)) := rfl
  rw [recEq]
  generalize recordAccountRead c (toAddressMasked word) = d
  by_cases room : d.stack.val.length = STACK_LIMIT
  · simp only [pushWord_of_length_eq room]
    exact .inl (.inl ⟨_, rfl⟩)
  · have room' : ¬(addGas k d).stack.val.length = STACK_LIMIT := room
    simp only [pushWord, Stack.push, room, room', bind, Except.bind]
    exact .inr ⟨_, rfl, rfl⟩

/-- An account access from Berlin costs at most 3100 gas, cold or warm. -/
theorem hashThen {code : ByteArray} {message : Message fork} {pc size gas cost : Nat}
    {facts : List (Nat × ByteArray)} {state : State.TransactionState} {ss : Substate}
    {rd : ByteArray} {addr : U256} {rest : List U256} {Q : Evm fork Nat → Prop}
    (hf : .berlin ≤ fork) (hlt : pc < code.size) (hb : code[pc] = 0x3f)
    (hg : 3100 + cost ≤ gas)
    (next : ∀ (hash : U256) (t : Substate) (g : Nat), cost ≤ g →
      HoareG fork (Known code message (pc + 1) (hash :: rest) size facts g
        (state.recordAccountRead (toAddressMasked addr)) t rd) Q) :
    HoareG fork (Known code message pc (addr :: rest) size facts gas state ss rd) Q := by
  let cold := decide (toAddressMasked addr ∉ ss.accessedAddresses)
  have bound : extcodehashCost fork cold ≤ 3100 := by
    rw [extcodehashCost_of_berlin_le hf]
    simp only [accountAccessCost, gasSchedule, WARM_ACCESS]
    repeat' first | split | decide
  let t := { ss with accessedAddresses := ss.accessedAddresses.insert (toAddressMasked addr) }
  let hash := codeHashWord (state.getAccount (toAddressMasked addr))
  refine Triple.seq ?_ (next hash t (gas - extcodehashCost fork cold) (by omega))
  rintro e ⟨hat, sz, md, all⟩
  have run : HoareG fork (At code message pc (addr :: rest) e.memory gas state ss rd)
      (At code message (pc + 1) (hash :: rest) e.memory (gas - extcodehashCost fork cold)
        (state.recordAccountRead (toAddressMasked addr)) t rd) := by
    apply At.ruleG hlt hb (ofByte_of_decode (op := .extcodehash) rfl (Nat.le_trans (by decide) hf))
      (instruction_extcodehash (Nat.le_trans (by decide) hf)) hashMono
    rintro z ⟨hc, hj, hm, hp, hs, hmem, hgas, hr, herr, hout, hstate, hss, hrd⟩
    rw [extcodehashStep_cons hs]
    have paid : extcodehashCost fork cold ≤ gas := by omega
    simp only [accessAddress, hf, ↓reduceIte, hss, hgas, charge_nat (show extcodehashCost fork (decide (toAddressMasked addr ∉ ss.accessedAddresses)) ≤ gas from paid)]
    exact ⟨_, rfl, hc, hj, hm, by simp [hp], by simp [hash, hstate], hmem, rfl, hr, herr, hout,
      by simp [hstate], by simp [t], hrd⟩
  obtain ⟨z, reaches, hz⟩ := run e hat
  have eq := hz.2.2.2.2.2.1
  exact ⟨z, reaches, by rw [eq]; exact hz, by rw [eq]; exact sz, md, by rw [eq]; exact all⟩

end BytecodeLogic
