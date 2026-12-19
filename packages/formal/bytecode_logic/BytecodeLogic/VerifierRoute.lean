import BytecodeLogic.Call
import BytecodeLogic.Messages

/-! Identifying the runtime of an ERC-7913 verifier in the state of the calling contract. -/

namespace BytecodeLogic

open EthLib.Base (Address Fork toAddressMasked)
open EthLib.Execution
open EthLib.Execution.Evm
open EthLib.Execution.Evm.Logic
open EthLib.Execution.State (TransactionState)
open EthLib.Execution.State.TransactionState (ReadsAs)

variable {fork : Fork} {top msg : Message fork} {start state : TransactionState}
  {verifier : Nat} {runtime data : ByteArray}

/-- The address holds the runtime, directly or through its EIP-7702 route, and the
transaction does not dispatch the code address to a precompile. -/
def VerifierCode (top : Message fork) (start : TransactionState) (verifier : Nat)
    (runtime : ByteArray) : Prop :=
  let v := toAddressMasked (BitVec.ofNat 256 verifier)
  ∃ code route, start.getCode (start.getAccount v).codeHash = .ok code ∧
    Routes fork start code route ∧ routeCode code route = runtime ∧
    ∀ a, top.txEnv.precompiles (routeAddr v route) = some a →
      Precompiles.isPrecompile fork a.toU256.toNat = false

private theorem route_unique {code : ByteArray} {r r' : Route}
    (h : Routes fork state code r) (h' : Routes fork state code r') : r = r' := by
  rcases r with _ | ⟨a, c⟩ <;> rcases r' with _ | ⟨b, d⟩
  · rfl
  · exact absurd (h h'.1) (by rw [h'.2.1]; simp)
  · exact absurd (h' h.1) (by rw [h.2.1]; simp)
  · obtain rfl := Option.some.inj (h.2.1.symm.trans h'.2.1)
    obtain rfl := Except.ok.inj (h.2.2.symm.trans h'.2.2)
    rfl

theorem HasCode.of_readsAs {address : Nat} (h : HasCode start address)
    (hr : ReadsAs state start) : HasCode state address := by
  obtain ⟨code, get, size⟩ := h
  exact ⟨code, by rw [hr.2, hr.1.getAccount_eq List.not_mem_nil]; exact get, size⟩

/-- A nested call in the same transaction sees the same runtime. -/
theorem VerifierCode.of_readsAs (h : VerifierCode top start verifier runtime)
    (htx : msg.txEnv = top.txEnv) (hr : ReadsAs state start) :
    VerifierCode msg state verifier runtime := by
  obtain ⟨code, route, get, routes, eq, pre⟩ := h
  refine ⟨code, route, ?_, routes.of_readsAs hr, eq, ?_⟩
  · rw [hr.2, hr.1.getAccount_eq List.not_mem_nil]
    exact get
  · rw [htx]
    exact pre

/-- The message has the named code, while ADDRESS remains the verifier even on delegation. -/
theorem VerifierCode.message (h : VerifierCode top start verifier runtime)
    (hr : ReadsAs state start)
    (hm : VerifierMessage top state (toAddressMasked (BitVec.ofNat 256 verifier)) data msg) :
    msg.code = runtime ∧ msg.data = data ∧ msg.value = 0 ∧ precompileAddress fork msg = none ∧
    msg.txEnv = top.txEnv ∧ msg.currentTarget = toAddressMasked (BitVec.ofNat 256 verifier) := by
  obtain ⟨code, route, get, routes, eq, pre⟩ := h.of_readsAs (msg := top) rfl hr
  obtain ⟨c, r, get', routes', sent⟩ := hm
  obtain rfl := Except.ok.inj (get.symm.trans get')
  obtain rfl := route_unique routes routes'
  rw [sent]
  refine ⟨eq, rfl, rfl, ?_, rfl, rfl⟩
  simp only [precompileAddress, Option.bind_some]
  split
  · rename_i a ha
    simp [pre a ha]
  · rfl

end BytecodeLogic
