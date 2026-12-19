import EthLib.Execution.Proofs.Evm.Logic

/-!
# Messages that a frame sends

Definitions only, for the hypotheses of the contracts' theorems: a message that a STATICCALL sends
an address (`VerifierMessage`), the hypothesis that the transaction runs a precompile at an
address that holds no code (`PrecompileReady`), and that an account holds code (`HasCode`).
-/

namespace BytecodeLogic

open EthLib.Base (Fork Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState EMPTY_CODE_HASH)

variable {fork : Fork}

/-- A message that a STATICCALL sends to `verifier` with the call data `data`, from a frame of the
message `top` whose state is `state`: the sender is the account that runs the code, it carries no
value, it is static and one frame deeper, it has the block and the transaction of `top`, and it
runs the code that `state` holds for `verifier`, or, from Pectra, that of its EIP-7702 delegate.
Its gas is left open. -/
def VerifierMessage (top : Message fork) (state : TransactionState) (verifier : Address)
    (data : ByteArray) (msg : Message fork) : Prop :=
  ∃ code route, state.getCode (state.getAccount verifier).codeHash = .ok code ∧
    Routes fork state code route ∧
    msg = { blockEnv := top.blockEnv
            txEnv := top.txEnv
            caller := top.currentTarget
            target := some verifier
            currentTarget := verifier
            gas := msg.gas
            reservoir := 0
            value := 0
            data := data
            codeAddress := some (routeAddr verifier route)
            code := routeCode code route
            depth := top.depth + 1
            shouldTransferValue := true
            isStatic := true
            disablePrecompiles := route.isSome
            isCallCode := false }

/-- The transaction runs the precompile at `address`, and the account at `address` holds no code. -/
def PrecompileReady (top : Message fork) (state : TransactionState) (address : Address) : Prop :=
  top.txEnv.precompiles address = some address ∧
    (state.getAccount address).codeHash = EMPTY_CODE_HASH

/-- EXTCODESIZE of `address` is not zero in `state`: the code that EthLib reads for the account
(from Pectra, an EIP-7702 delegation indicator as it stands), whose size EXTCODESIZE pushes as a
word, has a size that is not `0` modulo `2 ^ 256`. -/
def HasCode (state : TransactionState) (address : Nat) : Prop :=
  ∃ code, state.getCode (state.getAccount (toAddressMasked (BitVec.ofNat 256 address))).codeHash =
    .ok code ∧ code.size % 2 ^ 256 ≠ 0

end BytecodeLogic
