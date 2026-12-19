import AuthorizationRevocationRegistry.Proofs.EnterView
import BytecodeLogic.McopyReturn
import BytecodeLogic.Addresses
import AuthorizationRevocationRegistry.Gas
import BytecodeLogic.ByteStrings
import BytecodeLogic.Copies

/-!
# The domain encoder and the two string copies
-/

namespace AuthorizationRevocationRegistry

open EthLib.Base (Fork U256 toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {stopped : Evm fork Nat}

-- The encoder runs through two calls of the string routine.
set_option maxHeartbeats 4500000 in
private theorem domainBody (hfork : .dencun ≤ fork) {gas : Nat} (hg : 781 ≤ gas) :
    HoareGA fork (Known CODE message 0x103 [w EIP712_DOMAIN_SELECTOR] 96
        [(64, wordBytes 128#256)] gas state substate .empty)
      (fun e => e.running = false ∧ e.error = none ∧
        e.output =
          domainOutput message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat ∧
        e.state = state ∧ e.substate = substate) := by
  ggo []
  have hi : .istanbul ≤ fork := Nat.le_trans (by decide) hfork
  refine Triple.seq (Known.of_atGA fun _ =>
    push_of_readFrameGA (cost := 2) (byte := 0x46) (op := .chainid)
      (word := w message.blockEnv.chainId.toNat)
      (by evm_code [CODE, CODE_NAT, CODE_SIZE])
      (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (ofByte_of_decode rfl hi)
      (instruction_chainid hi) (fun _ _ hm _ _ => by rw [hm]) (by omega) (by decide)) ?_
  clear hi
  evm_tidy
  ggo []
  refine Triple.seq (mcopy_wGA hfork (dst := 544) (src := 160) (len := 28)
    (by decide) (by decide) (by decide) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (copy_read (len := 28) (base := 160)
      (data := wordBytes
        31354931647677769765815232467089431570948079084308805181566196943050076323840#256)
      (by evm_fact) (by decide) (by decide)) (by decide)
    (by change 9 ≤ _; omega)) ?_
  simp only [show memSize 544 (544 + 28) = 576 by decide,
    show 3 + 3 * wordCount 28 + growth 544 (544 + 28) = 9 by decide]
  evm_tidyK
  ggo []
  refine Triple.seq (mcopy_wGA hfork (dst := 608) (src := 224) (len := 1)
    (by decide) (by decide) (by decide) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (copy_read (len := 1) (base := 224)
      (data := wordBytes
        22163329580580053030292883849319169862539958002407764210677428189014622470144#256)
      (by evm_fact) (by decide) (by decide)) (by decide)
    (by change 9 ≤ _; omega)) ?_
  simp only [show memSize 608 (608 + 1) = 640 by decide,
    show 3 + 3 * wordCount 1 + growth 608 (608 + 1) = 9 by decide]
  evm_tidyK
  ggo []
  refine Triple.consequence (return_known_readGA
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_read)) (fun _ h => h) ?_
  rintro e ⟨hr, -, he, ho, -, hs, hu⟩
  refine ⟨hr, he, ?_, hs, hu⟩
  rw [ho]
  have hc : message.blockEnv.chainId.toNat < 2 ^ 256 := by
    have := message.blockEnv.chainId.toNat_lt
    omega
  have ha : message.currentTarget.toU256.toNat < 2 ^ 160 := address_lt _
  have mask : bitwiseAnd message.currentTarget.toU256
      1461501637330902918203684832716283019655932542975#256 =
      w message.currentTarget.toU256.toNat := by
    rw [bitwiseAnd, BitVec.and_comm]
    simpa [bitwiseAnd] using and_mask160 (Nat.mod_eq_of_lt ha)
  rw [mask]
  simp only [wordBytes_toNat, w_toNat hc, w_toNat (Nat.lt_trans ha (by decide : 2 ^ 160 < 2 ^ 256)),
    domainOutput, encodeBytes, ByteArray.append_assoc]
  rfl

private theorem domainView (message : Message fork) (hf : .dencun ≤ fork) :
    PureBody message EIP712_DOMAIN_SELECTOR 781
      (domainOutput message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat) := by
  intro state substate gas hg
  exact domainBody hf hg

/-- Every successful call returns the seven ABI fields of `eip712Domain()`. -/
theorem Proofs.eip712Domain_sound (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hselector : selector message.data = EIP712_DOMAIN_SELECTOR)
    (hrun : (processMessage fork message state substate).map Subtype.val = .ok stopped)
    (herr : stopped.error = none) :
    stopped.output =
        domainOutput message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  exact PureBody.sound (@domainView _ message hfork) (Nat.le_trans (by decide) hfork)
    hcode hvalue hprecompile hselector hrun herr

/-- The canonical call of `eip712Domain()` runs with the counted gas. -/
theorem Proofs.eip712Domain_runs (hfork : .dencun ≤ fork) (hcode : message.code = CODE)
    (hvalue : message.value = 0) (hprecompile : precompileAddress fork message = none)
    (hdata : message.data = beBytes 4 EIP712_DOMAIN_SELECTOR)
    (hgas : DOMAIN_GAS ≤ message.gas) :
    ∃ stopped : Evm fork Nat,
      (processMessage fork message state substate).map Subtype.val = .ok stopped ∧
      stopped.error = none ∧
      stopped.output =
        domainOutput message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat ∧
      ReadsAs stopped.state state ∧ stopped.substate.logs = substate.logs := by
  exact PureBody.runs (@domainView _ message hfork) (Nat.le_trans (by decide) hfork)
    hcode hvalue hprecompile hdata (by decide) (by decide) (Nat.le_trans (by decide) hgas)

end AuthorizationRevocationRegistry
