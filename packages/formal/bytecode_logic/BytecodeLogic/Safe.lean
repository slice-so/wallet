import BytecodeLogic.Low

/-!
# Runs that end with no error

`Safe Q evm`: when the loop of the interpreter, under a runner of messages, runs the frame to a
stopped frame with no error, that frame meets `Q`. It says nothing of runs that fail or stop with
an error, so it holds at any gas. It holds of a frame when it holds of every frame that the frame
reaches; the rules here carry it back along triples, with and without messages.
-/

namespace BytecodeLogic

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic

variable {fork : Fork} {bound : Nat} {runChild : MessageRunner fork Nat bound}

/-- A run of the frame that ends with no error ends in a frame of `Q`. -/
def Safe (bound : Nat) (runChild : MessageRunner fork Nat bound) (Q : Evm fork Nat → Prop)
    (evm : Evm fork Nat) : Prop :=
  ∀ within last, runFrame (step fork) (step_decreases fork) bound runChild evm within = .ok last →
    last.error = none → Q last

namespace Safe

variable {Q : Evm fork Nat → Prop}

theorem of_stopped {evm : Evm fork Nat} (h : evm.running = false) (hq : evm.error = none → Q evm) :
    Safe bound runChild Q evm := by
  intro within last hrun hok
  rw [runFrame_of_running_eq_false h] at hrun
  cases hrun
  exact hq hok

theorem of_failed {evm : Evm fork Nat} (h : Failed evm) : Safe bound runChild Q evm :=
  of_stopped h.1 fun hn => absurd hn h.2

theorem of_stepBy {a b : Evm fork Nat} (h : StepBy fork bound runChild a b)
    (hb : Safe bound runChild Q b) : Safe bound runChild Q a := by
  intro within last hrun hok
  rw [StepBy.runFrame_eq h within] at hrun
  exact hb _ last hrun hok

theorem of_reaches {a b : Evm fork Nat} (h : Reaches (StepBy fork bound runChild) a b)
    (hb : Safe bound runChild Q b) : Safe bound runChild Q a := by
  induction h with
  | refl => exact hb
  | step hs _ ih => exact of_stepBy hs (ih hb)

theorem of_step_error {evm : Evm fork Nat} {e : EvmError} (running : evm.running = true)
    (failed : step fork evm = .error e) : Safe bound runChild Q evm := by
  intro within last hrun hok
  cases ha : e.aborts
  · rw [runFrame_of_step_eq_error running failed ha] at hrun
    cases hrun
    simp [exceptionalHalt] at hok
  · rw [runFrame_of_step_eq_abort running failed ha] at hrun
    cases hrun

theorem of_abortsBy {evm : Evm fork Nat} (meets : ∀ caller message lt e,
      runChild caller message lt = .error e → e.aborts = true)
    (h : AbortsBy fork bound runChild evm) : Safe bound runChild Q evm := by
  intro within last hrun _
  obtain ⟨e, he, -⟩ := runFrame_of_abortsBy meets h within
  rw [he] at hrun
  cases hrun

/-- Back along a triple with no message. -/
theorem of_hoare {P R : Evm fork Nat → Prop} (h : Hoare fork P R)
    (hr : ∀ evm, R evm → Safe bound runChild Q evm) {evm : Evm fork Nat} (hp : P evm) :
    Safe bound runChild Q evm := by
  obtain ⟨after, hreach, hR⟩ := h evm hp
  exact of_reaches (hreach.mono fun hs => .step hs) (hr after hR)

/-- Back along a triple under an assumption that the runner meets. -/
theorem of_hoareUnder {callee : Evm fork Nat → Message fork → Evm fork Nat → Prop}
    {P R : Evm fork Nat → Prop} (h : HoareUnder fork callee P R) (meets : Meets callee runChild)
    (hr : ∀ evm, R evm → Safe bound runChild Q evm) {evm : Evm fork Nat} (hp : P evm) :
    Safe bound runChild Q evm := by
  intro within last hrun hok
  obtain ⟨after, hreach, hR | hab⟩ := h bound runChild meets evm hp within
  · exact of_reaches hreach (hr after hR) within last hrun hok
  · exact of_reaches hreach (of_abortsBy meets.aborts hab) within last hrun hok

/-- Back along a segment that runs at any gas. -/
theorem of_any {P R : Evm fork Nat → Prop} (h : Hoare fork P fun evm => R evm ∨ Failed evm)
    (hr : ∀ evm, R evm → Safe bound runChild Q evm) {evm : Evm fork Nat} (hp : P evm) :
    Safe bound runChild Q evm :=
  of_hoare h (fun e he => he.elim (hr e) of_failed) hp

end Safe

end BytecodeLogic
