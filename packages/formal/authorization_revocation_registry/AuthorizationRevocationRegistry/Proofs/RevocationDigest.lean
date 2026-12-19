import AuthorizationRevocationRegistry.Proofs.Steps
import BytecodeLogic.ByteStrings
import BytecodeLogic.Reads

/-! # The three hashes of a revocation

The memory fragments at each KECCAK256 spell the domain, the revocation and their EIP-712
envelope. The hash operations stay symbolic.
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
  {substate : Substate}

macro "revocationUntil " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n; gstep))

private theorem revocationBytes {p d n v c a i j s : U256} {chain issuer id : Nat}
    (hp : memoryReadBytes (wordBytes p) 0 2 = beBytes 2 0x1901) (hd : d.toNat = DOMAIN_TYPEHASH)
    (hn : n.toNat = NAME_HASH) (hv : v.toNat = VERSION_HASH) (hc : c.toNat = chain)
    (ha : a.toNat = REVOKE_TYPEHASH) (hi : i.toNat = issuer) (hj : j.toNat = id) :
    keccak (memoryReadBytes (wordBytes p) 0 2 ++
      (wordBytes (keccak (wordBytes d ++ (wordBytes n ++ (wordBytes v ++
        (wordBytes c ++ wordBytes s))))) ++
        wordBytes (keccak (wordBytes a ++ (wordBytes i ++ wordBytes j))))) =
      w (digest chain s.toNat issuer id) := by
  rw [hp]
  simp only [wordBytes_toNat, hd, hn, hv, hc, ha, hi, hj, digest, ByteArray.append_assoc]
  simp [w]
-- Each of the 147 instructions normalizes a frame with up to eighteen memory facts.
set_option maxHeartbeats 4000000 in
/-- From the decoded arguments to the entry of the issuer signature check. -/
theorem revocationDigest (hf : .shapella ≤ fork) {g issuer id len off : Nat}
    (hi : issuer < 2 ^ 160) (hj : id < 2 ^ 256) (hg : 634 ≤ g) :
    HoareGA fork (Known CODE message 0x329
      [w len, w off, w id, w issuer, w 0x101, w REVOKE_BY_SIG_SELECTOR]
      96 [(64, wordBytes 128#256)] g state substate .empty)
      (let hash := digest message.blockEnv.chainId.toNat message.currentTarget.toU256.toNat
              issuer id
       Known CODE message 0x4dd
         [w len, w off, w hash, w issuer, w 0x489, w hash, w len, w off, w id, w issuer,
          w 0x101, w REVOKE_BY_SIG_SELECTOR] 576 [(64, wordBytes (w 546))]
         (g - 634) state substate .empty) := by
  have hf' : Fork.istanbul ≤ fork := Nat.le_trans (by decide) hf
  ggo []
  refine' Triple.seq (Known.of_atGA fun _ =>
    push_of_readFrameGA (cost := 2) (byte := 0x46) ?lt ?op
    (ofByte_of_decode (op := .chainid) rfl hf') (instruction_chainid hf')
    (fun _ _ hm _ _ => by rw [hm]) ?gas ?room) ?next
  case lt => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case op => evm_code [CODE, CODE_NAT, CODE_SIZE]
  case gas => evm_gas
  case room => evm_room
  evm_tidyK
  have mask : bitwiseAnd (w issuer) 1461501637330902918203684832716283019655932542975#256 =
      w issuer := (BitVec.and_comm ..).trans (and_mask160 (Nat.mod_eq_of_lt hi))
  revocationUntil 1245
  refine Triple.of_imp fun e h => ?_
  have hc : message.blockEnv.chainId.toNat < 2 ^ 256 := by
    have := message.blockEnv.chainId.toNat_lt
    omega
  have hp : memoryReadBytes (wordBytes
      0x1901000000000000000000000000000000000000000000000000000000000000#256) 0 2 =
      beBytes 2 0x1901 := by decide
  rw [mask, revocationBytes hp rfl rfl rfl (w_toNat hc) rfl (w_toNat (by omega : issuer < 2 ^ 256))
    (w_toNat hj)] at h
  exact h.mono (by simp [w])

end AuthorizationRevocationRegistry
