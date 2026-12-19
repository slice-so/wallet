import CompositeKeyVerifier.Code
import CompositeKeyVerifier.Spec
import BytecodeLogic.Memory

/-!
# Stepping through the code

`cstep` runs the opcode at the program counter of `CODE` by EthLib's rule for it, over frames
that know a few ranges of memory (`Known`). `cnorm` reads the words of the stack as numbers
(`BytecodeLogic/Words.lean`) and decides each comparison that linear arithmetic decides from the
hypotheses. `go` alternates the two until neither applies. `wstep` runs MSTORE at a pointer
that is not a numeral, and `gow` is `go` with it.
-/

namespace CompositeKeyVerifier

open EthLib.Execution.Evm.Logic
open BytecodeLogic

/-- One opcode of `CODE`, by its rule. -/
macro "cstep" : tactic => `(tactic| evm_stepK [CODE, CODE_NAT, CODE_SIZE])

/-- MSTORE at a free memory pointer that is not a numeral (`BytecodeLogic/Memory.lean`).

The bound on the pointer and the gas come from the hypotheses, by linear arithmetic; the facts
that the write keeps are those that end before it or start after it. -/
macro "wstep" : tactic => `(tactic| (
  refine' Triple.seq (mstore_w ?hp ?lt ?op ?gas) ?next
  case hp => omega
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case gas => omega
  simp (disch := omega) only [keep_cons_before, keep_cons_after, keep_nil']))

/-- Steps, reading words as numbers where a step needs it, until neither applies. -/
macro "go" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (first | cstep | (cnorm [$ls,*]; cstep)))

/-- `go`, with MSTORE at a pointer that is not a numeral taken by `wstep` first.

`go` leaves `wstep` out: its unification with each other frame can unfold the words of the stack. -/
macro "gow" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (first | wstep | cstep | (cnorm [$ls,*]; cstep)))

/-- Steps until the frame is the postcondition's, which the goal names exactly. -/
macro "goto" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (first | (exact Triple.of_imp fun _ h => h) | cstep | (cnorm [$ls,*]; cstep)))

end CompositeKeyVerifier
