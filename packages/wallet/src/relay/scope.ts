import type { Address, Hex } from "viem"
import {
  getSliceWalletAccountTargetScope,
  holdsSliceWalletAccountTarget
} from "../accountTarget"
import { sliceWalletAccountTargetVersionKey } from "../protocol/accountTargetMarkers"
import type {
  SliceWalletAccountTarget,
  SliceWalletAccountTargetRow,
  SliceWalletRegisteredRootCredential
} from "../protocol/index"
import { getSliceWalletOwnerId } from "../protocol/ownerKey"
import {
  sliceWalletChainRotationNonceKey,
  sliceWalletReplayableRotationNonceKey
} from "../protocol/rotationNonce"
import { getSliceWalletRecoveryNonceKey } from "../recovery"
import { getSliceWalletRecoveryStopNonceKey } from "../recoveryStop"
import type { SliceWalletRecoveryStop } from "../types/recoveryStop"
import type {
  SliceWalletRelayCreation,
  SliceWalletRelayPasskey
} from "../types/relay"
import type {
  SliceWalletAccountChangeScope,
  SliceWalletAccountState
} from "../types/rotation"
import { sliceWalletRelayLimits } from "./limits"

const sorted = <Value extends bigint | string>(values: Iterable<Value>) =>
  [...new Set(values)].sort((left, right) =>
    left < right ? -1 : left > right ? 1 : 0
  )

export { getSliceWalletRelayCreation } from "../rotation/creation"

/**
 * What a relay knows of the account's creation, as the target's own
 * functions take it: how the account stands where it has no code, and its
 * recovery method as the one a chain may hold besides the target's.
 */
export const targetReadingOf = (creation: SliceWalletRelayCreation | null) => ({
  ...(creation === null
    ? {}
    : { creation: { owners: creation.owners, recovery: creation.recovery } }),
  recoveryMethods:
    creation === null || creation.recovery === null ? [] : [creation.recovery]
})

/**
 * Whether the chain `state` was read from is in line with the account's
 * `target`: the state shows every field applied
 * (`holdsSliceWalletAccountTarget`), read as a relay reads a chain
 * (`getSliceWalletRelayScope`). A deployed chain must also be past every
 * removed owner's add copy. A marker alone never proves the settings
 * were applied.
 */
export const holdsSliceWalletRelayTarget = ({
  creation,
  state,
  target
}: {
  creation: SliceWalletRelayCreation | null
  state: SliceWalletAccountState
  target: SliceWalletAccountTarget
}) =>
  holdsSliceWalletAccountTarget({ ...targetReadingOf(creation), state, target })

/**
 * What the one read of a chain covers for a relay
 * (`readSliceWalletAccountState`'s scope): both rotation keys and the
 * target's version marker; the owner slot of each of `passkeys` (every
 * operation's signer), of the creation's owners and of each stop's signer;
 * when the account has a target, its markers and everything it touches
 * (`getSliceWalletAccountTargetScope`, with the creation's recovery method
 * as the one a chain may still hold); and for each of `stops` (the stop the
 * request names for the chain, and the account's stored ones) the stop's
 * own key and the key of the request it ends. Bounded by the request's own
 * bounds and the stored stops', whatever the account went through.
 */
export const getSliceWalletRelayScope = ({
  creation,
  passkeys,
  row,
  stops = []
}: {
  creation: SliceWalletRelayCreation | null
  passkeys: readonly Pick<SliceWalletRelayPasskey, "credential">[]
  row: SliceWalletAccountTargetRow | null
  stops?: readonly Pick<SliceWalletRecoveryStop, "request" | "signer">[]
}): SliceWalletAccountChangeScope => {
  // One stop of the request and the stored ones, at most.
  if (stops.length > sliceWalletRelayLimits.storedStops + 1)
    throw new Error("One read covers no more stops than an account keeps.")
  const covered: SliceWalletRegisteredRootCredential[] = [
    ...passkeys.map(({ credential }) => credential),
    ...(creation?.owners ?? []),
    ...stops.map(({ signer }) => ({
      credentialIdHash: signer.credentialIdHash,
      publicKey: signer.publicKey
    }))
  ]
  const stopKeys = stops.flatMap(({ request }) => [
    getSliceWalletRecoveryStopNonceKey({ requestKey: request.requestKey }),
    getSliceWalletRecoveryNonceKey(request)
  ])
  if (row !== null) {
    const scope = getSliceWalletAccountTargetScope({
      passkeys: covered,
      recoveryMethods: targetReadingOf(creation).recoveryMethods,
      target: row.target
    })
    return { ...scope, keys: sorted([...scope.keys, ...stopKeys]) }
  }
  // No target: no target marker, and the creation's recovery method alone.
  return {
    guardians: [],
    installNonceKeys: [sliceWalletAccountTargetVersionKey],
    keys: sorted([
      sliceWalletChainRotationNonceKey,
      sliceWalletReplayableRotationNonceKey,
      ...stopKeys
    ]),
    owners: sorted(
      covered.map(
        ({ publicKey }) =>
          getSliceWalletOwnerId(publicKey).toLowerCase() as Address
      )
    ),
    permissionIds:
      creation?.recovery == null
        ? []
        : [creation.recovery.permissionId.toLowerCase() as Hex],
    proposals: []
  }
}
