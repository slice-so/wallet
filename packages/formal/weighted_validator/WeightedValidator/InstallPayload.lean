import WeightedValidator.Install

/-! Canonical ABI encoding of the two arrays, uint24 threshold and bytes32 salt. -/

namespace WeightedValidator.Config.Install

open EthLib.Base (U256)
open EthLib.Execution EthLib.Execution.Evm
open BytecodeLogic

def pack : List Nat → ByteArray
  | [] => .empty
  | x :: xs => wordBytes (w x) ++ pack xs

def payload (xs : List Pair) (target : Nat) (salt : U256) :=
  pack ([128, 160 + 32 * xs.length, target, salt.toNat, xs.length] ++
    xs.map Prod.fst ++ [xs.length] ++ xs.map Prod.snd)

end WeightedValidator.Config.Install
