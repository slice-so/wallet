import BytecodeLogic.Low

/-!
# Known frames

A frame at a memory is a known frame with facts of that memory (`known_of_at'`), and keeps a known
frame with fewer facts (`Known.weaken_facts`, `keep_first`). `any_of` and `any_known` turn a run
from known frames with enough gas, over steps monotone in gas, into a run from a known frame with
any gas, which reaches the end of the run or stops with an error; `Hoare.any_seq` puts two such
runs in a row. `fail_if_at_pc n` fails when the first known frame of the goal is at program
counter `n`, to stop a `repeat` of steps there.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)

variable {fork : Fork} {message : Message fork} {state : State.TransactionState}
  {substate : Substate} {rd : ByteArray}

/-- A frame at a memory of a size, with facts of that memory, is a known frame. -/
theorem known_of_at' {code : ByteArray} {message : Message fork} {pc : Nat} {stack : List U256}
    {memory : ByteArray} {size : Nat} {facts : List (Nat × ByteArray)} {gas : Nat}
    {state : TransactionState} {substate : Substate} {returnData : ByteArray} {evm : Evm fork Nat}
    (h : At code message pc stack memory gas state substate returnData evm)
    (hsize : memory.size = size) (hmod : size % 32 = 0) (hall : HoldsAll memory facts) :
    Known code message pc stack size facts gas state substate returnData evm := by
  have hm : evm.memory = memory := h.2.2.2.2.2.1
  rw [← hm] at hsize hall
  exact ⟨by rw [hm]; exact h, hsize, hmod, hall⟩

theorem Known.weaken_facts {code : ByteArray} {pc : Nat} {stack : List U256} {size : Nat}
    {facts facts' : List (Nat × ByteArray)} {gas : Nat} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} {evm : Evm fork Nat}
    (h : Known code message pc stack size facts gas state substate rd evm)
    (hsub : ∀ f ∈ facts', f ∈ facts) :
    Known code message pc stack size facts' gas state substate rd evm :=
  ⟨h.1, h.2.1, h.2.2.1, fun f hf => h.2.2.2 f (hsub f hf)⟩

theorem KnownAny.weaken_facts {code : ByteArray} {pc : Nat} {stack : List U256} {size : Nat}
    {facts facts' : List (Nat × ByteArray)} {state : TransactionState}
    {substate : Substate} {rd : ByteArray} {evm : Evm fork Nat}
    (h : KnownAny code message pc stack size facts state substate rd evm)
    (hsub : ∀ f ∈ facts', f ∈ facts) :
    KnownAny code message pc stack size facts' state substate rd evm :=
  let ⟨g, hk⟩ := h
  ⟨g, Known.weaken_facts hk hsub⟩

/-- A frame may keep only its first fact. -/
theorem keep_first {code : ByteArray} {pc : Nat} {stack : List U256} {size : Nat}
    {f : Nat × ByteArray} {facts : List (Nat × ByteArray)} {gas : Nat} :
    HoareGA fork (Known code message pc stack size (f :: facts) gas state substate rd)
      (Known code message pc stack size [f] gas state substate rd) :=
  Triple.of_imp fun _ h => h.mono fun x hx => by simp at hx; simp [hx]

theorem KnownAny.of_addGas {code : ByteArray} {pc : Nat} {stack : List U256} {size : Nat}
    {facts : List (Nat × ByteArray)} {rd : ByteArray} {k : Nat} {evm : Evm fork Nat}
    (h : KnownAny code message pc stack size facts state substate rd (addGas k evm)) :
    KnownAny code message pc stack size facts state substate rd evm :=
  let ⟨_, hk⟩ := h
  ⟨_, (Known.of_addGas hk).2⟩

/-- A run that holds from every known frame with at least `cost` gas, to frames of `R` that do not
depend on the gas, runs from a known frame with any gas: it reaches a frame of `R` or a frame that
stopped with an error. -/
theorem any_of {code : ByteArray} {pc : Nat} {stack : List U256} {size : Nat}
    {facts : List (Nat × ByteArray)} {rd : ByteArray} {cost : Nat} {R : Evm fork Nat → Prop}
    (hR : ∀ k evm, R (addGas k evm) → R evm)
    (h : ∀ g, cost ≤ g → HoareGA fork (Known code message pc stack size facts g state substate rd)
      R) :
    Hoare fork (KnownAny code message pc stack size facts state substate rd)
      (fun evm => R evm ∨ Failed evm) := by
  rintro evm ⟨g, hk⟩
  obtain ⟨after, hreach, ⟨k, hq⟩ | hf⟩ := HoareGA.low (h (g + cost) (by omega)) evm
    ⟨cost, Known.addGas hk⟩
  · exact ⟨after, hreach, .inl (hR k after hq)⟩
  · exact ⟨after, hreach, .inr hf⟩

/-- Two runs at any gas in a row. -/
theorem Hoare.any_seq {P Q R : Evm fork Nat → Prop}
    (h₁ : Hoare fork P fun evm => Q evm ∨ Failed evm)
    (h₂ : Hoare fork Q fun evm => R evm ∨ Failed evm) :
    Hoare fork P fun evm => R evm ∨ Failed evm := by
  intro evm hp
  obtain ⟨mid, hr₁, hq | hf⟩ := h₁ evm hp
  · obtain ⟨after, hr₂, hr⟩ := h₂ mid hq
    exact ⟨after, hr₁.trans hr₂, hr⟩
  · exact ⟨mid, hr₁, .inr hf⟩

/-- `any_of` for a run to a known frame with some gas. -/
theorem any_known {code : ByteArray} {pc pc' : Nat} {stack stack' : List U256} {size size' : Nat}
    {facts facts' : List (Nat × ByteArray)} {st st' : State.TransactionState}
    {sub sub' : Substate} {rd rd' : ByteArray} {cost : Nat} {P : Nat → Nat → Prop}
    (h : ∀ g, cost ≤ g → HoareGA fork (Known code message pc stack size facts g st sub rd)
      (fun evm => ∃ g', P g g' ∧ Known code message pc' stack' size' facts' g' st' sub' rd' evm)) :
    Hoare fork (KnownAny code message pc stack size facts st sub rd)
      (fun evm => KnownAny code message pc' stack' size' facts' st' sub' rd' evm ∨ Failed evm) :=
  any_of (R := KnownAny code message pc' stack' size' facts' st' sub' rd')
    (fun _ _ h => KnownAny.of_addGas h)
    fun g hg => Triple.consequence (h g hg) (fun _ h => h) fun _ ⟨_, _, h⟩ => ⟨_, h⟩

/-- Fails when the first `Known` frame of the goal is at program counter `n`, to stop `repeat`. -/
elab "fail_if_at_pc " n:num : tactic => do
  let t ← Lean.instantiateMVars (← Lean.Elab.Tactic.getMainTarget)
  match t.find? (fun e => e.isAppOf ``Known) with
  | some e =>
    let args := e.getAppArgs
    let pc := args[args.size - 8]!
    match pc.nat? with
    | some v => if v == n.getNat then throwError "at pc {v}"
    | none => pure ()
  | none => pure ()

end BytecodeLogic
