import BytecodeLogic.Signatures

/-! The message format of WeightedValidator and the configuration of its caller. -/

namespace WeightedValidator

open EthLib.Base (Address U256 byteAtOrZero)
open EthLib.Execution.Evm (keccak)
open EthLib.Execution.State (TransactionState)
open BytecodeLogic

def messageCalldata (sender hash : Nat) (signature : ByteArray) : ByteArray :=
  beBytes 4 0xf551e2ee ++ word sender ++ word hash ++ word 96 ++ encodeBytes signature

def messageWord (accepted : Bool) : ByteArray :=
  word ((if accepted then 0x1626ba7e else 0xffffffff) * 2 ^ 224)

def DOMAIN_TYPEHASH : Nat := 0x91ab3d17e3a50a9d89e63fd30b92be7f5336b03b287bb946787a83a9d62a2766
def NAME_HASH : Nat := 0x428d091a20e2572bb91a5f782fd623849bd5f61ab1387b2847b6d49b40e3cba7
def VERSION_HASH : Nat := 0xae209a0b48f21c054280f2455d32cf309387644879d9acbd8ffc199163811885
def MESSAGE_TYPEHASH : Nat := 0xc4c9df17a4d0fd60cdd9ba8e9c34c204777211b0b636a8fdb5b62ab772a3ec5a

/-- WeightedMessage under the domain without a chain id. -/
def digest (self hash installHash : Nat) : Nat :=
  (keccak (beBytes 2 0x1901 ++
    word (keccak (word DOMAIN_TYPEHASH ++ word NAME_HASH ++ word VERSION_HASH ++ word self)).toNat ++
    word (keccak (word MESSAGE_TYPEHASH ++ word hash ++ word installHash)).toNat)).toNat

structure Configuration where
  threshold : Nat
  installHash : Nat
  weight : Nat → Nat

/-- Slots of weightedStorage, installHash and owners[signer][account], respectively.
The threshold follows the uint24 total weight. An owner's weight starts at bit zero. -/
def installed (state : TransactionState) (self account : Address) : Configuration :=
  let read (slot : Nat) :=
    (state.getStorage self (U256.toBeBytes (keccak (word account.toU256.toNat ++ word slot)))).toNat
  { threshold := read 0 / 2 ^ 24 % 2 ^ 24
    installHash := read 3
    weight := fun signer => read (keccak (word signer ++ word 1)).toNat % 2 ^ 24 }

inductive Approval where
  | wallet (signature : ByteArray)
  | key (signer signature : ByteArray)

/-- One approval and the first offset after it. Both key lengths count bytes, big-endian. -/
def nextApproval (data : ByteArray) (pos : Nat) : Option (Approval × Nat) :=
  match (byteAtOrZero data pos).toNat with
  | 0 => if pos + 66 ≤ data.size then
           some (.wallet (slice data (pos + 1) (pos + 66)), pos + 66)
         else none
  | 1 =>
    let n := beAt data (pos + 1) 2
    let stop := pos + 3 + n
    let last := stop + 2 + beAt data stop 2
    if 20 < n ∧ last ≤ data.size then
      some (.key (slice data (pos + 3) stop) (slice data (stop + 2) last), last)
    else none
  | _ => none

/-- Parsing consumes the entire signature. -/
inductive Parsed (data : ByteArray) : Nat → List Approval → Prop where
  | done : Parsed data data.size []
  | more {pos next a rest} : nextApproval data pos = some (a, next) →
      Parsed data next rest → Parsed data pos (a :: rest)

def signerId (bound : Nat) : Approval → Nat
  | .wallet sig => recovered bound sig % 2 ^ 160
  | .key signer _ => (keccak signer).toNat % 2 ^ 160

def confirmed (answers : Nat → ByteArray → Bool) (bound : Nat) : Approval → Prop
  | .wallet _ => True
  | .key signer sig => answers (beAt signer 0 20)
      (verifyCalldata (slice signer 20 signer.size) bound sig) = true

/-- Nonzero, strictly increasing IDs, positive weights, and the first crossing on the last
approval. The caller's configuration supplies both the weights and the bound install hash. -/
def accepts (answers : Nat → ByteArray → Bool) (self hash : Nat) (cfg : Configuration)
    (signature : ByteArray) : Prop :=
  let bound := digest self hash cfg.installHash
  ∃ prior last, Parsed signature 0 (prior ++ [last]) ∧
    (0 :: (prior ++ [last]).map (signerId bound)).Pairwise (· < ·) ∧
    (∀ a ∈ prior ++ [last], 0 < cfg.weight (signerId bound a) ∧ confirmed answers bound a) ∧
    let total := (prior.map (fun a => cfg.weight (signerId bound a))).sum
    total < cfg.threshold ∧ cfg.threshold ≤ total + cfg.weight (signerId bound last)

end WeightedValidator
