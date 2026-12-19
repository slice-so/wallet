import AuthorizationRevocationRegistry.Code
import AuthorizationRevocationRegistry.Assumptions

/-!
# A message and state for the hypotheses of the end theorems

`exampleMessage` runs `CODE` for an account that `exampleState` holds, with empty storage and no
code in the state: every account reads as one with no code, and every epoch as 0.
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork Address toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState Account EMPTY_CODE_HASH)
open BytecodeLogic

/-- The account of the example that runs the code. -/
def exampleRegistry : Address := Vector.replicate 20 0x52

/-- A message to `exampleRegistry` with the fork's default precompile mapping. -/
def exampleMessage (fork : Fork) (data : ByteArray) (gas : Nat) : Message fork where
  blockEnv :=
    { chainId := 1
      coinbase := 0
      number := 0
      gasLimit := 0
      timestamp := 0
      difficulty := 0
      blockHashes := []
      baseFeePerGas := fun _ => 0
      prevRandao := fun _ => 0
      excessBlobGas := fun _ => 0
      parentBeaconBlockRoot := fun _ => 0
      slotNumber := fun _ => 0 }
  txEnv :=
    { origin := 0
      gasPrice := 0
      blobVersionedHashes := fun _ => [] }
  caller := 0
  target := some exampleRegistry
  currentTarget := exampleRegistry
  gas := gas
  value := 0
  data := data
  codeAddress := none
  code := CODE
  depth := 0
  shouldTransferValue := true
  isStatic := false
  disablePrecompiles := false

/-- A state whose one account is `exampleRegistry`, with empty storage. -/
def exampleState : TransactionState :=
  TransactionState.ofBlock
    ⟨⟨(∅ : Std.ExtTreeMap Address Account).insert exampleRegistry ⟨1, 0, EMPTY_CODE_HASH⟩,
      ∅, ∅⟩, ∅, ∅, ∅, ∅⟩

theorem example_account :
    (exampleState.getAccountOptional exampleRegistry).isSome = true := by
  simp [exampleState, TransactionState.ofBlock, TransactionState.getAccountOptional,
    State.State.getAccountOptional]

theorem example_empty (a : Address) :
    (exampleState.getAccount a).codeHash = EMPTY_CODE_HASH := by
  by_cases h : exampleRegistry = a
  · subst h
    simp [exampleState, TransactionState.ofBlock, TransactionState.getAccount,
      TransactionState.getAccountOptional, State.State.getAccountOptional]
  · simp [exampleState, TransactionState.ofBlock, TransactionState.getAccount,
      TransactionState.getAccountOptional, State.State.getAccountOptional, h, State.EMPTY_ACCOUNT]

/-- No account of `exampleState` holds code. -/
theorem example_no_code (address : Nat) : ¬HasCode exampleState address := by
  rintro ⟨code, hcode, hsize⟩
  rw [example_empty] at hcode
  simp [TransactionState.getCode] at hcode
  subst hcode
  exact hsize rfl

/-- Every slot of `exampleState` holds 0. -/
theorem example_slot (slot : Nat) : slotWord exampleState exampleRegistry slot = 0 := by
  simp [slotWord, exampleState, TransactionState.ofBlock, TransactionState.getStorage,
    State.State.getStorage, State.StorageMap.slot]

/-- `exampleMessage` in `exampleState` meets the hypotheses that the end theorems share, with the
requested call data and word of gas. -/
theorem example_hypotheses {fork : Fork} (data : ByteArray) {G : Nat} (hg : G < 2 ^ 256) :
    (exampleMessage fork data G).code = CODE ∧ (exampleMessage fork data G).data = data ∧
      (exampleMessage fork data G).value = 0 ∧
      precompileAddress fork (exampleMessage fork data G) = none ∧
      PrecompileReady (exampleMessage fork data G) exampleState (toAddressMasked 1) ∧
      (exampleMessage fork data G).isStatic = false ∧
      (exampleState.getAccountOptional (exampleMessage fork data G).currentTarget).isSome = true ∧
      (exampleMessage fork data G).depth + 1 ≤ STACK_DEPTH_LIMIT ∧
      G ≤ (exampleMessage fork data G).gas ∧ (exampleMessage fork data G).gas < 2 ^ 256 := by
  refine ⟨rfl, rfl, rfl, rfl, ⟨rfl, example_empty _⟩, rfl, example_account, ?_, Nat.le_refl _, hg⟩
  change 0 + 1 ≤ STACK_DEPTH_LIMIT
  decide

/-! ## A signature for the example

No proof evaluates ECRECOVER, so no theorem says that some signature meets `ecdsaAuthorizes`. The
check below runs it, at build time: a test key's signature of one revocation, for the chain and
the account of `exampleMessage`. -/

/-- The address of a test key. -/
def EXAMPLE_ISSUER : Nat := 0x70997970c51812dc3a010c7d01b50e0d17dc79c8

/-- An identifier to revoke. -/
def EXAMPLE_ID : Nat := 0x2222222222222222222222222222222222222222222222222222222222222222

/-- The test key's signature of `Revocation(EXAMPLE_ISSUER, EXAMPLE_ID)` under the domain of
chain 1 and `exampleRegistry`: `r`, `s`, then `v`. -/
def EXAMPLE_SIGNATURE : ByteArray :=
  word 0x8c61e807ba815cad1d879f78415f5ea3f2a8f22fba8eb3851c3ac3d7c71e6c3f ++
    word 0x5a567f45cc48b5f1ff0ba6285241be83e27fceed7c5bedd0254d0ca99d282740 ++ beBytes 1 0x1c

instance (issuer hash : Nat) (signature : ByteArray) :
    Decidable (ecdsaAuthorizes issuer hash signature) := by
  unfold ecdsaAuthorizes
  infer_instance

#guard decide (ecdsaAuthorizes EXAMPLE_ISSUER
  (digest 1 exampleRegistry.toU256.toNat EXAMPLE_ISSUER EXAMPLE_ID) EXAMPLE_SIGNATURE)

end AuthorizationRevocationRegistry
