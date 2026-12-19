import P256KeyVerifier.Spec
import BytecodeLogic.Messages

/-!
# What the end theorems assume of the chain and of the fallback verifier

Definitions only. They name the accounts that the code reads, the messages that it sends, as
EthLib's STATICCALL builds them from a frame of the message that runs the code, and the facts
about the chain that the theorems take as hypotheses.

- `CANARY`, `FALLBACK_VERIFIER`: the addresses that the code names.
- `ZeroReady`: the account at address 0 holds no code and runs no precompile.
- `FallbackAccepting`, `p256Answers`: the fallback verifier accepts 160 bytes when a message that
  the code sends it with them, from a state that reads as the one the call of `verify` starts
  from, ends with no error and returns at least 32 bytes whose first word is 1.

That the transaction runs SHA-256 at address 2 and P256VERIFY at address `0x100`, which hold no
code, is `bytecode_logic`'s `PrecompileReady`; that an account holds code (EXTCODESIZE of its
address is not zero) is its `HasCode`. Both are in `BytecodeLogic/Messages.lean`, with the messages
that the code's STATICCALL sends (`VerifierMessage`).
-/

namespace P256KeyVerifier

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

/-- Solady's `P256.CANARY`. When P256VERIFY returns no output, the code calls `FALLBACK_VERIFIER`
only if this account holds no code. -/
def CANARY : Nat := 0x0000000000001ab2e8006fd8b71907bf06a5bdee

/-- Solady's `P256.VERIFIER`. When P256VERIFY returns no output and `CANARY` holds no code, the
code sends it the same 160 bytes; when it refuses a passkey's signature, the code reads whether
this account holds code. -/
def FALLBACK_VERIFIER : Nat := 0x000000000000d01ea45f9efd5c54f037fa57ea1a

/-- The account at address 0 holds no code, and the transaction maps address 0 to no precompile,
so that a call to address 0 returns no output. -/
def ZeroReady (top : Message fork) (state : TransactionState) : Prop :=
  (∀ address, top.txEnv.precompiles (toAddressMasked 0) = some address →
    Precompiles.isPrecompile fork address.toU256.toNat = false) ∧
    (state.getAccount (toAddressMasked 0)).codeHash = EMPTY_CODE_HASH

/-- `FALLBACK_VERIFIER` accepts `input` for the call `top`, which starts from the state `start`:
some message that the code's STATICCALL sends it with the call data `input`, with some gas, from a
state that reads as `start` (the accounts, storage, transient storage and the code at every code
hash of `start`), and from some substate, ends with no error and returns at least 32 bytes whose
first 32 are the word 1. The code reads the first word of the output area, which it zeroes before
the calls and over which the call copies the start of the output. -/
def FallbackAccepting (top : Message fork) (start : TransactionState) (input : ByteArray) : Prop :=
  ∃ (msg : Message fork) (state : TransactionState) (substate : Substate) (child : Evm fork Nat),
    VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 FALLBACK_VERIFIER)) input msg ∧
    ReadsAs state start ∧
    (processMessage fork msg state substate).map Subtype.val = .ok child ∧
    child.error = none ∧ 32 ≤ child.output.size ∧ child.output.extract 0 32 = word 1

open Classical in
/-- The P-256 decision that the call of `verify` makes on 160 bytes, for `accepts`: P256VERIFY's,
or, when `CANARY` holds no code, the fallback verifier's. -/
noncomputable def p256Answers (top : Message fork) (start : TransactionState) :
    ByteArray → Bool :=
  fun input =>
    precompileValid input || decide (¬HasCode start CANARY ∧ FallbackAccepting top start input)

end P256KeyVerifier
