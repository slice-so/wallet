import BytecodeLogic.Erc7913
import BytecodeLogic.Messages

/-! ECDSA recovery and ERC-7913 answers for a static call from the given message. -/

namespace BytecodeLogic

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)

variable {fork : Fork}

/-- The address that Solady's `ECDSA.tryRecoverCalldata` recovers from a 64-byte (EIP-2098) or
65-byte signature of `hash`, by the ECRECOVER precompile as EthLib defines it, as a word: the
precompile's 32-byte output, or 0 when it gives none or the signature has another length. -/
def recovered (hash : Nat) (signature : ByteArray) : Nat :=
  let call (v r s : Nat) : Nat :=
    let out := EthLib.Execution.Evm.Precompiles.Ecrecover.compute
      (word hash ++ word v ++ word r ++ word s)
    if out.size = 32 then beAt out 0 32 else 0
  if signature.size = 64 then
    let vs := beAt signature 32 32
    call (vs / 2 ^ 255 + 27) (beAt signature 0 32) (vs % 2 ^ 255)
  else if signature.size = 65 then
    call (beAt signature 64 1) (beAt signature 0 32) (beAt signature 32 32)
  else 0

/-- The verifier at `verifier` accepts `data` for the call `top`, which starts from the state
`start`: some message that the code's STATICCALL sends it with that call data, with some gas, from
a state that reads as `start` (the accounts, storage, transient storage and the code at every code
hash of `start`), and from some substate, ends with no error and returns 32 bytes that are the word
of acceptance. The size of the output is counted as RETURNDATASIZE counts it, modulo `2 ^ 256`,
which is 32 bytes for every output below `2 ^ 256` bytes. -/
def Accepting (top : Message fork) (start : TransactionState) (verifier : Nat) (data : ByteArray) :
    Prop :=
  ∃ (msg : Message fork) (state : TransactionState) (substate : Substate) (child : Evm fork Nat),
    VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg ∧
    ReadsAs state start ∧
    (processMessage fork msg state substate).map Subtype.val = .ok child ∧
    child.error = none ∧
    child.output.size % 2 ^ 256 = 32 ∧ child.output.extract 0 32 = resultWord true

open Classical in
/-- What each verifier answers, for `accepts`: whether it is `Accepting`. -/
noncomputable def verifierAnswers (top : Message fork) (start : TransactionState) :
    Nat → ByteArray → Bool :=
  fun verifier data => decide (Accepting top start verifier data)

end BytecodeLogic
