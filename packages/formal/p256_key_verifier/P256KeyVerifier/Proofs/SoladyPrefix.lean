import P256KeyVerifier.Proofs.SoladyStart

/-!
# The challenge prefix

The length slot temporarily carries the thirteen bytes immediately before the challenge.
Both hash ranges contain that prefix followed by the same 43 encoded bytes.
-/

namespace P256KeyVerifier

open EthLib.Base (Fork U256 byteAtOrZero)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open GasCosts
open BytecodeLogic

variable {fork : Fork} {message : Message fork} {state : TransactionState}
  {substate : Substate} {rd : ByteArray} {size g : Nat} {rest : List U256}
  {facts : List (Nat × ByteArray)}

variable {h x y r s L T : Nat} {a t : ByteArray}

local macro "walk_to " n:num : tactic =>
  `(tactic| repeat (fail_if_at_pc $n
                    gstep))

def challengeLiteral : U256 := 0x226368616c6c656e6765223a22#256

def challengeBytes (h : Nat) : ByteArray :=
  memoryReadBytes (wordBytes challengeLiteral) 19 13 ++ base64url (word h)

theorem challenge_size (h : Nat) : (challengeBytes h).size = 56 := by
  rw [challengeBytes, ByteArray.size_append, solady_encoded_size,
    size_memoryReadBytes (by rw [size_wordBytes]; decide)]

theorem challenge_client {M : ByteArray} (hc : Holds M (CLIENT_DATA_AT + 32) (clientData h t)) :
    Holds M (CLIENT_DATA_AT + 32 + 23) (challengeBytes h) := by
  unfold clientData at hc
  have hp := hc.left.left.read (offset := 23) (length := 13) (by decide)
  have he : memoryReadBytes CLIENT_DATA_PREFIX 23 13 =
      memoryReadBytes (wordBytes challengeLiteral) 19 13 := by decide
  rw [he] at hp
  exact hp.append (by rw [size_memoryReadBytes (by rw [size_wordBytes]; decide)]
                      exact hc.left.right)

def soladyCheckStack (x y L T : Nat) (rest : List U256) : List U256 :=
  w 56 :: w 43 :: w 1 :: w 23 :: w (79 + T) :: w (CLIENT_DATA_AT + 32) ::
    w (soladyFmp L T) :: 0 :: 0 :: w y :: w x :: w (structAt L T) :: 1#256 ::
      w (challengeAt L T) :: 2384#256 :: rest

def soladyCompare (h r s : Nat) (a t : ByteArray) : List (Nat × ByteArray) :=
  (soladyFmp a.size t.size + 19, challengeBytes h) ::
    (CLIENT_DATA_AT + 32 + 23, challengeBytes h) :: soladyCore h r s a t

-- The five loads select words of the struct, the client data and the encoded string.
set_option maxHeartbeats 2600000 in
/-- Load the two indices and form the contiguous challenge comparison. -/
theorem solady_prefix (hfork : .fusaka ≤ fork) (hn : a.size + t.size < 2 ^ 31)
    (hroom : rest.length + 24 ≤ 1024) (hs : soladyFmp a.size t.size + 107 ≤ size)
    (hg : 92 ≤ g) :
    HoareGA fork (Known CODE message 0xc1c (w (soladyFmp a.size t.size) :: 0 :: 0 :: 0 ::
        w y :: w x :: w (structAt a.size t.size) :: 1#256 ::
          w (challengeAt a.size t.size) :: 2384#256 :: rest)
        size ((soladyFmp a.size t.size, word 43 ++ base64url (word h)) :: soladyCore h r s a t)
        g state substate rd)
      (Known CODE message 0xc62 (soladyCheckStack x y a.size t.size rest)
        size (soladyCompare h r s a t) (g - 92) state substate rd) := by
  have hf : soladyFmp a.size t.size + 108 < 2 ^ 32 := by
    unfold soladyFmp structAt challengeAt passkeyFmp authAt CLIENT_DATA_AT padded
    omega
  have hb : structAt a.size t.size + 192 < 2 ^ 32 := by unfold soladyFmp at hf; omega
  walk_to 3107
  rw [add_w]
  refine Triple.seq (mload_wGA (word := w CLIENT_DATA_AT) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by right; right; left) (by omega)) ?_
  gstep
  refine Triple.seq (mload_wGA (word := w (79 + t.size)) (by decide)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by simp [soladyCore]) (by omega)) ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  walk_to 3120
  rw [add_w]
  refine Triple.seq (mload_wGA (word := w 23) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by simp [soladyCore]) (by omega)) ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  walk_to 3125
  rw [add_w]
  refine Triple.seq (mload_wGA (word := w 1) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by simp [soladyCore]) (by omega)) ?_
  gstep
  refine Triple.seq (peek_load (x := w 43) (by omega)
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (fun _ hall => by rw [wordBytes_w (by decide)]; exact (hall _ List.mem_cons_self).left)
    (by omega)) ?_
  simp only [Nat.sub_sub, Nat.reduceAdd]
  walk_to 3169
  refine Triple.seq (mstore_inGA (by evm_code [CODE, CODE_NAT, CODE_SIZE])
    (by evm_code [CODE, CODE_NAT, CODE_SIZE]) (by rw [w_toNat (by omega)]; omega)
    (by omega)) ?_
  rw [w_toNat (by omega), keep_cons_tail (by omega) (by omega)
    (by rw [ByteArray.size_append, size_word, solady_encoded_size]; omega),
    keep_apart (fun q hq => .inl (solady_apart _ _ _ _ _ q hq))]
  have hh : memoryReadBytes (word 43 ++ base64url (word h)) 32 43 =
      base64url (word h) := by
    have hh := (holds_self (word 43 ++ base64url (word h))).right
    rw [size_word] at hh
    have hr := hh.2
    rw [solady_encoded_size] at hr
    exact hr
  simp only [ByteArray.size_append, size_word, solady_encoded_size, Nat.reduceAdd,
    Nat.add_sub_cancel_left, show ∀ z : Nat, z + 75 - (z + 32) = 43 by intro z; omega, hh,
    Nat.sub_sub]
  refine Triple.of_imp fun e hk => ⟨hk.1, hk.2.1, hk.2.2.1, ?_⟩
  have hw : Holds e.memory (soladyFmp a.size t.size) (wordBytes challengeLiteral) :=
    hk.2.2.2 _ List.mem_cons_self
  have ha := hw.read (offset := 19) (length := 13) (by rw [size_wordBytes]; decide)
  have hc : HoldsAll e.memory (soladyCore h r s a t) :=
    fun _ hq => hk.2.2.2 _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hq))
  intro q hq
  rcases List.mem_cons.mp hq with rfl | hq
  · exact ha.append (by rw [size_memoryReadBytes (by rw [size_wordBytes]; decide),
                            Nat.add_assoc]; exact hk.2.2.2 _ (by right; left))
  rcases List.mem_cons.mp hq with rfl | hq
  · exact challenge_client (hc (CLIENT_DATA_AT + 32, clientData h t) (by simp [soladyCore]))
  · exact hc _ hq

end P256KeyVerifier
