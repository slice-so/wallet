import CompositeKeyVerifier.Proofs.Member
import BytecodeLogic.Calldata
import BytecodeLogic.Writes

/-!
# Tactics for the encoding of a verifier's call

The code that encodes `verify(key, hash, signature)` for an ERC-7913 member writes at offsets
from the free memory pointer, which is not a numeral, and copies bytes of call data of lengths
that are not numerals. Here: the tactics that run those writes in `CODE` within a bound on the
size of memory, by the rules of `BytecodeLogic/Writes.lean`.
-/

namespace CompositeKeyVerifier.Encode

open EthLib.Base (Fork U256)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open GasCosts
open BytecodeLogic

/-- MSTORE at a number within the bound `B`, naming the size and the gas after it. -/
macro "ewstep " B:term : tactic => `(tactic| (
  refine' mstore_bGA (B := $B) ?hp ?lt ?op ?sb ?eb ?bm ?g ?next
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case hp => omega
  case sb => omega
  case eb => omega
  case bm => omega
  case g => omega
  rintro S' g' ⟨h1, h2, h3, h4, h5, h6, h7, h8⟩
  ekeep))

/-- CALLDATACOPY of some bytes to a number within the bound `B`. -/
macro "ecstep " B:term : tactic => `(tactic| (
  refine' calldatacopy_bGA (B := $B) ?hz ?hs ?ho ?hl ?lt ?op ?sb ?eb ?bm ?g ?next
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case hz => omega
  case hs => omega
  case ho => omega
  case hl => omega
  case sb => omega
  case eb => omega
  case bm => omega
  case g => omega
  rintro S' g' ⟨h1, h2, h3, h4, h5, h6, h7, h8⟩
  ekeep))

/-- MLOAD at a number, of a fact that holds a word there. -/
macro "emstep" : tactic => `(tactic| (
  refine' Triple.seq (mload_wGA ?hp ?lt ?op ?fact ?gas) ?next
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case hp => omega
  case fact => repeat (first | exact List.mem_cons_self | apply List.mem_cons_of_mem)
  case gas => omega
  simp only [Nat.reduceAdd]))

/-- CALLDATACOPY of no bytes. -/
macro "ezstep" : tactic => `(tactic| (
  refine' Triple.seq (calldatacopy_zeroGA ?lt ?op ?gas) ?next
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case gas => omega
  simp only [Nat.reduceAdd]))

/-- Steps up to program counter `n`, with writes at numbers within the bound `B`. -/
macro "euntil " n:num ppSpace B:ident " [" ls:Lean.Parser.Tactic.simpLemma,* "]" : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; first | ewstep $B | ecstep $B | ezstep | gstep | emstep |
    (cnorm [$ls,*]; first | ewstep $B | ecstep $B | ezstep | gstep | emstep)))

end CompositeKeyVerifier.Encode
