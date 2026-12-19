import P256KeyVerifier.Code
import P256KeyVerifier.Assumptions

/-!
# A message and state for the hypotheses of `verify`

The two code-bearing accounts share a nonempty code entry. EthLib reads the map by its key,
which need only differ from the empty code hash.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork Address Hash32 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState Account EMPTY_CODE_HASH)
open BytecodeLogic

/-- A message with the fork's default precompile mapping. -/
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
  target := some 0
  currentTarget := 0
  gas := gas
  value := 0
  data := data
  codeAddress := none
  code := CODE
  depth := 0
  shouldTransferValue := true
  isStatic := false
  disablePrecompiles := false

private def bodyCodeHash : Hash32 :=
  if (Vector.replicate 32 0 : Hash32) = EMPTY_CODE_HASH then Vector.replicate 32 1
  else Vector.replicate 32 0

private theorem bodyCodeHash_ne : bodyCodeHash ≠ EMPTY_CODE_HASH := by
  unfold bodyCodeHash
  split
  · rename_i h
    rw [← h]
    decide
  · assumption

private def canaryAddr := toAddressMasked (BitVec.ofNat 256 CANARY)
private def fallbackAddr := toAddressMasked (BitVec.ofNat 256 FALLBACK_VERIFIER)

/-- A state with one byte of code at each of the two contracts. -/
def exampleState : TransactionState :=
  TransactionState.ofBlock
    ⟨⟨((∅ : Std.ExtTreeMap Address Account).insert canaryAddr ⟨0, 0, bodyCodeHash⟩).insert
        fallbackAddr ⟨0, 0, bodyCodeHash⟩,
      ∅, (∅ : Std.ExtTreeMap Hash32 ByteArray).insert bodyCodeHash ⟨#[0]⟩⟩,
      ∅, ∅, ∅, ∅⟩

private theorem example_code {addr : Nat} (ha : addr = CANARY ∨ addr = FALLBACK_VERIFIER) :
    HasCode exampleState addr := by
  refine ⟨⟨#[0]⟩, ?_, by decide⟩
  have hn : fallbackAddr ≠ canaryAddr := by decide
  unfold canaryAddr fallbackAddr at hn
  rcases ha with rfl | rfl <;>
    simp [exampleState, TransactionState.ofBlock, TransactionState.getAccount,
      TransactionState.getAccountOptional, State.State.getAccountOptional, TransactionState.getCode,
      State.State.getCode, bodyCodeHash_ne, canaryAddr, fallbackAddr, hn,
      Std.ExtTreeMap.getElem_insert]

private theorem example_empty {a : Address} (hc : canaryAddr ≠ a) (hf : fallbackAddr ≠ a) :
    (exampleState.getAccount a).codeHash = EMPTY_CODE_HASH := by
  simp [exampleState, TransactionState.ofBlock, TransactionState.getAccount,
    TransactionState.getAccountOptional, State.State.getAccountOptional, hc, hf,
    State.EMPTY_ACCOUNT]

/-- Account facts of the example state used also by the validator's calls. -/
theorem exampleAccounts :
    (exampleState.getAccount (toAddressMasked 0)).codeHash = EMPTY_CODE_HASH ∧
    (exampleState.getAccount (toAddressMasked 1)).codeHash = EMPTY_CODE_HASH ∧
    (exampleState.getAccount (toAddressMasked 2)).codeHash = EMPTY_CODE_HASH ∧
    (exampleState.getAccount (toAddressMasked 0x100)).codeHash = EMPTY_CODE_HASH ∧
    HasCode exampleState FALLBACK_VERIFIER ∧ HasCode exampleState CANARY :=
  ⟨example_empty (by decide) (by decide), example_empty (by decide) (by decide),
    example_empty (by decide) (by decide), example_empty (by decide) (by decide),
    example_code (.inr rfl), example_code (.inl rfl)⟩

/-- Every input within the stated bounds admits a message with the requested word of gas. -/
theorem example_hypotheses {fork : Fork} {key signature : ByteArray} {hash G : Nat}
    (hh : hash < 2 ^ 256) (hk : key.size < 2 ^ 61) (hs : signature.size < 2 ^ 61)
    (hg : G < 2 ^ 256) :
    ∃ (message : Message fork) (state : TransactionState),
      message.code = CODE ∧ message.data = verifyCalldata key hash signature ∧
      message.value = 0 ∧ precompileAddress fork message = none ∧
      hash < 2 ^ 256 ∧ key.size < 2 ^ 61 ∧ signature.size < 2 ^ 61 ∧
      PrecompileReady message state (toAddressMasked 2) ∧
      PrecompileReady message state (toAddressMasked 0x100) ∧ ZeroReady message state ∧
      HasCode state FALLBACK_VERIFIER ∧ HasCode state CANARY ∧
      message.depth + 1 ≤ STACK_DEPTH_LIMIT ∧ G ≤ message.gas ∧ message.gas < 2 ^ 256 := by
  refine ⟨exampleMessage fork (verifyCalldata key hash signature) G, exampleState, rfl, rfl,
    rfl, rfl, hh, hk, hs, ⟨rfl, example_empty (by decide) (by decide)⟩,
    ⟨rfl, example_empty (by decide) (by decide)⟩,
    ⟨?_, example_empty (by decide) (by decide)⟩,
    example_code (.inr rfl), example_code (.inl rfl), ?_, Nat.le_refl _, hg⟩
  · intro a ha
    have he : toAddressMasked 0 = a := Option.some.inj ha
    subst a
    rfl
  · change 0 + 1 ≤ STACK_DEPTH_LIMIT
    decide

end P256KeyVerifier
