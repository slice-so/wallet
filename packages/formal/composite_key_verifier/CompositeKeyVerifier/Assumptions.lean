import CompositeKeyVerifier.Spec
import BytecodeLogic.Messages

/-!
# What the end theorems assume of the chain and of the verifiers

Definitions only. They name the messages that the code sends, as EthLib's STATICCALL builds them
from a frame of the message that runs the code, and the facts about the chain that the theorems
take as hypotheses.

- `Accepting`, `verifierAnswers`: a verifier accepts call data when such a message, from a state
  that reads as the state the call of `verify` starts from (its accounts, storage, transient
  storage and codes), ends with no error and returns 32 bytes that are the word of acceptance.
- `RecoverReady`: the transaction runs ECRECOVER at address 1, which holds no code.

The messages that the code's STATICCALL sends (`VerifierMessage`) and `PrecompileReady` are
`bytecode_logic`'s `BytecodeLogic/Messages.lean`.
-/

namespace CompositeKeyVerifier

open EthLib.Base (Fork Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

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

/-- The transaction runs ECRECOVER at address 1, and the account at address 1 holds no code. -/
def RecoverReady (top : Message fork) (state : TransactionState) : Prop :=
  PrecompileReady top state (toAddressMasked 1)

end CompositeKeyVerifier
