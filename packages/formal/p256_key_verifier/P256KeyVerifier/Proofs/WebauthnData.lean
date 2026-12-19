import P256KeyVerifier.Proofs.Shapes

/-!
# Byte lengths of the WebAuthn inputs

The unpadded encoding uses four characters per triple and three for the last two bytes.
-/

namespace P256KeyVerifier

open BytecodeLogic

private theorem encoded_length (k : Nat) (xs : List UInt8) (hx : xs.length = 3 * k + 2) :
    (base64url.go xs).length = 4 * k + 3 := by
  induction k generalizing xs with
  | zero =>
    match xs with
    | [_, _] => rfl
    | [] | [_] | _ :: _ :: _ :: _ => simp at hx
  | succ k ih =>
    match xs with
    | [] | [_] | [_, _] => simp at hx
    | a :: b :: c :: rest =>
      simp only [List.length_cons] at hx
      rw [base64url.go, List.length_append, ih rest (by omega)]
      simp only [List.length_cons, List.length_nil]
      omega

/-- A 32-byte challenge has 43 unpadded characters. -/
theorem webauthn_encoded_size (h : Nat) : (base64url (word h)).size = 43 := by
  change (base64url.go (word h).data.toList).toArray.size = 43
  rw [List.size_toArray, encoded_length 10 _ (by
    rw [Array.length_toList]; exact size_word h)]

/-- The two fixed parts of the client data occupy 79 bytes. -/
theorem webauthn_client_size (h : Nat) (t : ByteArray) :
    (clientData h t).size = 79 + t.size := by
  rw [clientData, ByteArray.size_append, ByteArray.size_append, webauthn_encoded_size,
    show CLIENT_DATA_PREFIX.size = 36 by decide]

end P256KeyVerifier
