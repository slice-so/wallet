// Share the three-member list invariant and the public signer reader.
import "WeightedSigner.spec";
use invariant recordsAgree;

methods {
    function installId(bytes) external returns (bytes32) envfree;
    function requested(bytes,address,address) external returns (uint256,uint24,address,bool,uint24,address,bytes32) envfree;
}

// A skipped or reverted removal leaves total weight set. This holds even
// without assuming a consistent list or a particular replacement encoding.
rule retainedConfigurationBlocksInstall(env e, bytes data) {
    require currentContract._configurations[installId(data)][e.msg.sender].totalWeight > 0;
    onInstall@withrevert(e,data);
    assert lastReverted;
}

// An arbitrary signer, including an old signer omitted from the new list,
// must have exactly the weight and link implied by the replacement.
rule installedSigners(env e, bytes data, address probe, bool cleanup) {
    bytes32 id = installId(data);
    address a = e.msg.sender;
    requireInvariant recordsAgree(id,a,probe);
    if (cleanup) {
        onUninstall(e,data);
        assert currentContract._configurations[id][a].totalWeight == 0 && agrees(id,a,probe);
    }
    onInstall(e,data);
    uint256 total; uint24 threshold; address first; bool single;
    uint24 weight; address next; bytes32 digest;
    total,threshold,first,single,weight,next,digest = requested@withrevert(data,a,probe);
    assert !lastReverted;
    assert currentContract._configurations[id][a].totalWeight == total &&
        currentContract._configurations[id][a].threshold == threshold &&
        currentContract._configurations[id][a].firstSigner == first &&
        currentContract._configurations[id][a].single == single &&
        currentContract.configurationHash[id][a] == digest;
    uint24 actual; address link;
    actual,link = signers(probe,id,a);
    assert actual == weight && link == next;
    assert single => currentContract._signerRecords[probe][id][a].weight == 0 &&
        currentContract._signerRecords[probe][id][a].nextSigner == 0;
}
