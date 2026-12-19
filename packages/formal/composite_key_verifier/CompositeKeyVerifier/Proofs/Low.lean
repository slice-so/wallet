import CompositeKeyVerifier.Proofs.Steps
import BytecodeLogic.Low

/-!
# Stepping through the code over steps monotone in gas

`gstep` runs the opcode at the program counter of `CODE` by the rules of `Known` frames over steps
monotone in gas (`BytecodeLogic/Low.lean`), as `cstep` runs EthLib's rules; `gwstep`, `ggo`,
`ggow` and `ggoto` are `wstep`, `go`, `gow` and `goto` over those steps.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

/-- One opcode of `CODE`, by its rule over steps monotone in gas. -/
macro "gstep" : tactic => `(tactic| evm_stepKGA [CODE, CODE_NAT, CODE_SIZE])

/-- MSTORE at a free memory pointer that is not a numeral, over steps monotone in gas. -/
macro "gwstep" : tactic => `(tactic| (
  refine' Triple.seq (mstore_wGA ?hp ?lt ?op ?gas) ?next
  case hp => omega
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case gas => omega
  simp (disch := omega) only [keep_cons_before, keep_cons_after, keep_nil']))

/-- `go` over steps monotone in gas. -/
macro "ggo" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (first | gstep | (cnorm [$ls,*]; gstep)))

/-- `gow` over steps monotone in gas. -/
macro "ggow" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (first | gwstep | gstep | (cnorm [$ls,*]; gstep)))

/-- `goto` over steps monotone in gas. -/
macro "ggoto" " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (first | (exact Triple.of_imp fun _ h => h) | gstep | (cnorm [$ls,*]; gstep)))

end CompositeKeyVerifier
