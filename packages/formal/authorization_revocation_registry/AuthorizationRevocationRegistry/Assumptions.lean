import AuthorizationRevocationRegistry.Spec
import BytecodeLogic.Messages

/-!
# What the end theorems assume of the chain and of an issuer that holds code

Definitions only. They name the message that the code sends an issuer that holds code, as EthLib's
STATICCALL builds it from a frame of the message that runs the code, and what it is for a
signature to authorize a revocation.

- `isValidSignatureCalldata`: the call data of ERC-1271's `isValidSignature(hash, signature)`, as
  the code writes it.
- `ContractAccepting`: an issuer that holds code accepts when such a message, from a state that
  reads as the state the call starts from, ends with no error and returns at least 32 bytes whose
  first word is ERC-1271's magic value.
- `Authorized`: the signature authorizes the revocation of `id` for `issuer`: the issuer's
  contract accepts it when the issuer holds code, and it is the issuer's ECDSA signature
  (`ecdsaAuthorizes`) when it holds none.

That an account holds code (`HasCode`), the messages that the code's STATICCALL sends
(`VerifierMessage`), and that the transaction runs a precompile at an address that holds no code
(`PrecompileReady`) are `bytecode_logic`'s `BytecodeLogic/Messages.lean`.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork}

/-- `isValidSignature(bytes32,bytes)`'s selector, which is also ERC-1271's magic value. -/
def ERC1271_MAGIC : Nat := 0x1626ba7e

/-- The call data that the code sends an issuer that holds code: the selector of
`isValidSignature`, the hash, the offset `0x40` of the signature, its length and its bytes, with
no padding after them. -/
def isValidSignatureCalldata (hash : Nat) (signature : ByteArray) : ByteArray :=
  beBytes 4 ERC1271_MAGIC ++ word hash ++ word 0x40 ++ word signature.size ++ signature

/-- The contract at `issuer` accepts `data` for the call `top`, which starts from the state
`start`: some message that the code's STATICCALL sends it with the call data `data`, with some
gas, from a state that reads as `start` (the accounts, storage, transient storage and the code at
every code hash of `start`), and from some substate, ends with no error and returns at least 32
bytes whose first 32 are the magic value, left-aligned in a word. The code reads the first word of
the output area, over which the call copies the start of the output; it holds the word `0x40`
before the call. -/
def ContractAccepting (top : Message fork) (start : TransactionState) (issuer : Nat)
    (data : ByteArray) : Prop :=
  ∃ (msg : Message fork) (state : TransactionState) (substate : Substate) (child : Evm fork Nat),
    VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 issuer)) data msg ∧
    ReadsAs state start ∧
    (processMessage fork msg state substate).map Subtype.val = .ok child ∧
    child.error = none ∧ 32 ≤ child.output.size ∧
    child.output.extract 0 32 = word (ERC1271_MAGIC * 2 ^ 224)

/-- `signature` authorizes the revocation of `id` for `issuer`, for the call `top` of the
registry, which starts from the state `start`: over the EIP-712 hash of the revocation, for the
chain of the block and the account that runs the code, the issuer's contract accepts it when the
issuer holds code, and it is the issuer's ECDSA signature when the issuer holds none. -/
def Authorized (top : Message fork) (start : TransactionState) (issuer id : Nat)
    (signature : ByteArray) : Prop :=
  let hash := digest top.blockEnv.chainId.toNat top.currentTarget.toU256.toNat issuer id
  (HasCode start issuer →
      ContractAccepting top start issuer (isValidSignatureCalldata hash signature)) ∧
    (¬HasCode start issuer → ecdsaAuthorizes issuer hash signature)

end AuthorizationRevocationRegistry
