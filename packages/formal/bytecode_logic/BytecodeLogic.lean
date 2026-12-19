import BytecodeLogic.Boundaries
import BytecodeLogic.VerifierCall
import BytecodeLogic.VerifierRoute
import BytecodeLogic.RecoverBytes
import BytecodeLogic.RecoverCall
import BytecodeLogic.ReturnWord
import BytecodeLogic.Bytes
import BytecodeLogic.Erc7913
import BytecodeLogic.Messages
import BytecodeLogic.Signatures
import BytecodeLogic.Words
import BytecodeLogic.Reads
import BytecodeLogic.ByteStrings
import BytecodeLogic.Calldata
import BytecodeLogic.CalldataWords
import BytecodeLogic.Memory
import BytecodeLogic.Low
import BytecodeLogic.Writes
import BytecodeLogic.Frames
import BytecodeLogic.Safe
import BytecodeLogic.Top
import BytecodeLogic.StaticCodes
import BytecodeLogic.Call
import BytecodeLogic.Precompile
import BytecodeLogic.PrecompileCall
import BytecodeLogic.Sha256Precompile
import BytecodeLogic.P256Verify
import BytecodeLogic.CodeSize
import BytecodeLogic.CodeHash
import BytecodeLogic.Modular
import BytecodeLogic.Copies
import BytecodeLogic.Mstore8
import BytecodeLogic.Unnamed
import BytecodeLogic.Layout
import BytecodeLogic.Peek
import BytecodeLogic.Sha256Call
import BytecodeLogic.EmptyCopy
import BytecodeLogic.StorageRead
import BytecodeLogic.StorageGas
import BytecodeLogic.StorageWrite
import BytecodeLogic.Logs
import BytecodeLogic.StaticLogs
import BytecodeLogic.SlotWords
import BytecodeLogic.McopyReturn
import BytecodeLogic.Addresses
import BytecodeLogic.Value

/-!
# Logic over EVM bytecode

What the proofs about a contract's runtime bytecode share and that speaks of no contract, on
EthLib's interpreter and program logic: byte strings and big-endian numbers (`Bytes`), the call data
and the result of an ERC-7913 verifier (`Erc7913`), the messages that a frame sends (`Messages`) and
the gas of a storage write (`StorageGas`), the only definitions that a specification or a hypothesis
uses; words read as numbers, the arguments in the call data of `verify` (`Calldata`,
`CalldataWords`), memory at offsets that are not numerals, runs at any gas over steps monotone in
gas, runs that end with no error (`Safe`) up to `processMessage`, static messages, calls, verifier
runtimes along direct and delegated routes (`VerifierRoute`), and calls
to precompiles (`Precompile`, `PrecompileCall`, with SHA-256 in `Sha256Precompile` and `Sha256Call`
and P256VERIFY in `P256Verify`); the size of an account's code (`CodeSize`), a copy of no return
data (`EmptyCopy`), modular arithmetic on words (`Modular`), copies of code and of memory
(`Copies`), single-byte stores (`Mstore8`), reads and restores of memory that no fact names
(`Unnamed`), data laid out at offsets that are not numerals (`Layout`), 32 bytes of memory read as a
word (`Peek`); SLOAD and SSTORE of a slot of the account that runs the code (`StorageRead`,
`StorageWrite`), the low bits of a storage word (`SlotWords`), LOG (`Logs`), the logs that a static
call keeps (`StaticLogs`), the return of a range that copies and stores assemble (`McopyReturn`),
addresses as words (`Addresses`), and messages that move value (`Value`).
-/
