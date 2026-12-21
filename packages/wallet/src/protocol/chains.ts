// Auto-generated from contracts deployment facts and wallet chain policy.
// Run: bun run generate:chains

import {
  getSliceServiceOrigin,
  isSliceLocalChainSponsored
} from "@slicekit/wallet/service-origins"
import type { Hex } from "viem"
import type {
  SliceWalletChainManifest,
  SliceWalletContractDeployments
} from "./types/chains"

const parseBigIntFields = (
  manifest: Omit<
    SliceWalletChainManifest,
    "appPermissions" | "executionSafety"
  > & {
    appPermissions: { readonly defaultFeeLimitWei: string }
    executionSafety: {
      readonly [Key in keyof SliceWalletChainManifest["executionSafety"]]: string
    }
  }
): SliceWalletChainManifest => ({
  ...manifest,
  appPermissions: Object.freeze({
    defaultFeeLimitWei: BigInt(manifest.appPermissions.defaultFeeLimitWei)
  }),
  executionSafety: Object.freeze({
    maxCallGasLimit: BigInt(manifest.executionSafety.maxCallGasLimit),
    maxFeePerGas: BigInt(manifest.executionSafety.maxFeePerGas),
    maxNativeCostWei: BigInt(manifest.executionSafety.maxNativeCostWei),
    maxPaymasterPostOpGasLimit: BigInt(
      manifest.executionSafety.maxPaymasterPostOpGasLimit
    ),
    maxPaymasterVerificationGasLimit: BigInt(
      manifest.executionSafety.maxPaymasterVerificationGasLimit
    ),
    maxPrefundWei: BigInt(manifest.executionSafety.maxPrefundWei),
    maxPreVerificationGas: BigInt(
      manifest.executionSafety.maxPreVerificationGas
    ),
    maxPriorityFeePerGas: BigInt(manifest.executionSafety.maxPriorityFeePerGas),
    maxVerificationGasLimit: BigInt(
      manifest.executionSafety.maxVerificationGasLimit
    )
  })
})

const freezeManifest = (manifest: SliceWalletChainManifest) => {
  Object.freeze(manifest.authorityAdmission)
  Object.freeze(manifest.chain.nativeCurrency)
  Object.freeze(manifest.chain.rpcUrls.default.http)
  Object.freeze(manifest.chain.rpcUrls.default)
  Object.freeze(manifest.chain.rpcUrls)
  Object.freeze(manifest.chain.contracts?.multicall3)
  Object.freeze(manifest.chain.contracts)
  if (manifest.chain.blockExplorers !== undefined) {
    Object.freeze(manifest.chain.blockExplorers.default)
    Object.freeze(manifest.chain.blockExplorers)
  }
  Object.freeze(manifest.chain)
  for (const contract of Object.values(manifest.contracts)) {
    Object.freeze(contract)
  }
  Object.freeze(manifest.contracts)
  Object.freeze(manifest.defaultTransports)
  Object.freeze(manifest.funding.sponsoredSecurityOperations)
  Object.freeze(manifest.funding)
  return Object.freeze(manifest)
}

const canonicalContracts = {
  entryPoint: {
    address: "0x433709009B8330FDa32311DF1C2AFA402eD8D009",
    version: "0.9"
  },
  sliceStaker: {
    owner: "0x49c037287Ee60231Ca049651c147c9eC5BAEc47F",
    address: "0x6A050D4D492735F8CDec62fdB118FDbeA59daAff",
    initCodeHash:
      "0x485ffaea1dcc864f553d3f562d3ce82fa19c39399595cb0d80ec749bccdc02a9"
  },
  kernelImplementation: {
    address: "0xC73f4209424B0c9D0b0BA9e6B8cd82c48818af07",
    initCodeHash:
      "0x34b29c267b63e68341f6e4522096da694cc999b751f9143c3f1d40662b3e0021",
    version: "0.4.0"
  },
  kernelImmutableEcdsa: {
    address: "0xb81bed869C07076b59528D40c08C804239955DD5",
    initCodeHash:
      "0xe226477008b2691fc1344bb134781be3efc7a9d445bf908803ef11b0c431d157"
  },
  kernelFactory: {
    address: "0x0b114d517D58D47085D74F78B7F47c862a06D53b",
    initCodeHash:
      "0x42a714d4c998ccc423ac73dc7b465857c60cb68e0bce21f4109259316296c559"
  },
  webAuthnSigner: {
    address: "0xfAaC6eB30Dc3f6A12AE24486F99EA4fEa82A886e"
  },
  erc6492BootstrapFactory: {
    address: "0x44c4910510C26E84670478d3538eCc1a810C3B7b"
  },
  timestampPolicy: {
    address: "0xB9f8f524bE6EcD8C945b1b87f9ae5C192FdCE20F"
  },
  rateLimitPolicy: {
    address: "0xf63d4139B25c836334edD76641356c6b74C86873"
  },
  denySignaturePolicy: {
    address: "0xEea907FdFC9e7155117993F8ff6494dC4eFb91e7"
  },
  p256Verifier: {
    address: "0xc2b78104907F722DABAc4C69f826a522B2754De4"
  },
  soladyP256Verifier: {
    address: "0x000000000000D01eA45F9eFD5c54f037Fa57Ea1a"
  },
  timelockPolicy: {
    address: "0x7dD71260813856eafFfF5D7C7E98cFfEB77074B2"
  },
  slicerRegistryHook: {
    address: "0x2812B9412EE1683d6bcfF6051Cc682b6A4041af7"
  },
  weightedValidator: {
    address: "0x83c81ad23A7dA2B73Cb81bd14A2D4CeEE3631866"
  },
  weightedSigner: {
    address: "0x477c2f1670Efec2f150f196ee92017c192f97404"
  },
  domainSignaturePolicy: {
    address: "0x015f01B7944C936Da3b5a6b34Cf33769C129652a"
  },
  spendingLimitHook: {
    address: "0xFdD9646783A7713EE672048D5132494Db276bc36"
  },
  parentExecutor: {
    address: "0x8EcdfA0A6381469372E7fCA40257fc337C4FfAD6"
  },
  scopedCallPolicy: {
    address: "0x9a6C5d80B4e17A81e178f0acCF5cEE5c3CB8c182"
  },
  gasPolicy: {
    address: "0xD7D40810CD4AB04349eFC235b5513010EFF3F2d8"
  },
  cosignedSessionSigner: {
    address: "0x33aDD413E552D9F691a3DDD229C9CFFD210F9c40"
  },
  grantSignaturePolicy: {
    address: "0x2fa575Cf8467A1077b0189a04a517906777410E9"
  },
  p256KeyVerifier: {
    address: "0x9081FB14d46a9502Dc06705524dA1881080eD6fb"
  },
  leanSphincsAdapter: {
    address: "0x567C52DC64AE0bcd66AEFfE7ADCa6c7224c08999"
  },
  compositeKeyVerifier: {
    address: "0xDFe90F3f030a9DD289DfdbE4a7431B7b56313E3E"
  },
  leanSphincsVerifier: {
    address: "0x2Fe529737fabbF54Bd0E27995B406a379DC8012F"
  }
} as const
const deployments = [
  {
    admitted: true,
    appPermissions: {
      defaultFeeLimitWei: "5000000000000000"
    },
    authorityAdmission: {
      checkout: false,
      generic: false,
      management: false
    },
    chain: {
      contracts: {
        multicall3: {
          address: "0xca11bde05977b3631167028862be2a173976ca11",
          blockCreated: 14353601
        }
      },
      blockExplorers: {
        default: {
          name: "Ethereum Explorer",
          url: "https://etherscan.io"
        }
      },
      blockTime: 12000,
      id: 1,
      name: "Ethereum",
      nativeCurrency: {
        decimals: 18,
        name: "Ether",
        symbol: "ETH"
      },
      rpcUrls: {
        default: {
          http: ["https://eth.merkle.io"]
        }
      }
    },
    defaultTransports: {
      bundlerUrl: "https://id-registry.slice.so/v1/wallet-rpc/1/bundler",
      paymasterUrl: "https://id-registry.slice.so/v1/wallet-rpc/1/paymaster",
      rpcUrl: "https://eth.merkle.io"
    },
    deploymentBlocks: {
      timelockPolicy: 26675114,
      weightedValidator: 26567320,
      weightedSigner: 26675115,
      scopedCallPolicy: 26675116,
      domainSignaturePolicy: 26445927,
      grantSignaturePolicy: 26588418,
      spendingLimitHook: 26491738,
      parentExecutor: 26445930,
      gasPolicy: 26493775
    },
    executionSafety: {
      maxCallGasLimit: "3000000",
      maxFeePerGas: "100000000000",
      maxNativeCostWei: "50000000000000000",
      maxPaymasterPostOpGasLimit: "500000",
      maxPaymasterVerificationGasLimit: "1000000",
      maxPrefundWei: "100000000000000000",
      maxPreVerificationGas: "5000000",
      maxPriorityFeePerGas: "5000000000",
      maxVerificationGasLimit: "5000000"
    },
    funding: {
      defaultPath: "self-funded-or-request-paymaster",
      sliceSponsorshipForExternalOrigins: false,
      sponsoredSecurityOperations: [
        "passkey-add",
        "passkey-remove",
        "recovery-cancel",
        "session-install"
      ]
    },
    rip7212Available: true,
    runtimeCodeHashes: {
      entryPoint:
        "0x14ee3fe0191de027aecf20ffd7dbd985f5023b898fa429485d2dfe2286b42750",
      sliceStaker:
        "0xe21613c42bf614cbd507e6d3b777d260a4ccad5ea457e763dee790797bb1ac43",
      kernelImplementation:
        "0xce3a4fa2f7ee8318be377f1d3b0c2315342e4d2c9dd2e77bf5038965a3eef9ba",
      kernelImmutableEcdsa:
        "0x98b43d6a9fc5d6fa1c4d3890e2042a80c1e9a5224f48f515e6c81322bae9af50",
      kernelFactory:
        "0xf697c838b76dd0bbcef3aedea443ca2a2e172dfb5f9d7cfbdffee8bec7c3d860",
      webAuthnSigner:
        "0x8193a72faf611507479c5d0c7cfd8d13ae4cc7c786b759f6c1bc46e31165fa50",
      erc6492BootstrapFactory:
        "0x4905c7e564164e541c88e8ffc20ba46052f4eb9e594d73eda2e254c7be4ace00",
      timestampPolicy:
        "0x1e7146c888fec3f757e9ed5473b766cdb8a782e1e10c39f65cbc68f4ab83c4d2",
      rateLimitPolicy:
        "0xb4fffdb494637e8e5bfc15d6500202c252392b498e518668f896dc6da0221183",
      denySignaturePolicy:
        "0x59bd2a7bcf409ca2c375e064f2e25f994db074facfcab0349b697cb50653e9c8",
      p256Verifier:
        "0x3cd725b6ba67b40b7979190c41a015e82cf21e098eb61832ba623f8538bab7fc",
      soladyP256Verifier:
        "0x9933b3f70809361dcfebe1f731b129890454cc29af5b32840dcae92400a8826b",
      timelockPolicy:
        "0xee7c7145e8b7a1732bd67570640a301f288cb192d8a954dcbd8c9ecbeb996782",
      slicerRegistryHook: null,
      weightedValidator:
        "0xa7e669299271abba6015e662ddbb280d7d28fea577d63f62ae63c4aff4eaa339",
      weightedSigner:
        "0x5fc0f5fe4537d5c1c3a4433c6c663a33d51592d111e7ea70e7502727b00f892f",
      domainSignaturePolicy:
        "0x60dc0c756698a440ae841dbfcf1ec34d8fb96816e4abda720e6597a98abc8d86",
      spendingLimitHook:
        "0x543fd73a23c9ee51e303d0f740b8d985e363bea43c07a2c0bb06327658f83e5e",
      parentExecutor:
        "0xb5c3ff8e141f91b7005496b9e3822636bd6c70bc31aedc5fd5afd8c538ed7fab",
      scopedCallPolicy:
        "0x6827e1e2352af4c8afadc097759e4d15ea1926dd7d184eb1845b12c55d97a2cd",
      gasPolicy:
        "0xcb70e32892c227a4f48e9056ffa1433f8197e1b55f80f0a6a664c9ff6c67ab93",
      cosignedSessionSigner: null,
      grantSignaturePolicy:
        "0xb6c91c2d82394769aadff3b42f327223defc48e74b461129dab21c6dc5973fd5",
      p256KeyVerifier:
        "0x8fbf2a15f491b36270cd29510f1cefb0af87452b08b17c42f71b19f9be4e5518",
      leanSphincsAdapter: null,
      compositeKeyVerifier:
        "0x1193ae65577d74b8a3ed51b451e89fa2b524027440630d483b79ea142cac7985",
      leanSphincsVerifier: null
    },
    supersededDeployments: {
      timelockPolicy: [],
      weightedValidator: [],
      weightedSigner: [],
      scopedCallPolicy: [],
      domainSignaturePolicy: [],
      grantSignaturePolicy: [],
      spendingLimitHook: [],
      parentExecutor: [],
      gasPolicy: []
    }
  },
  {
    admitted: true,
    appPermissions: {
      defaultFeeLimitWei: "1000000000000000"
    },
    authorityAdmission: {
      checkout: false,
      generic: false,
      management: false
    },
    chain: {
      contracts: {
        multicall3: {
          address: "0xca11bde05977b3631167028862be2a173976ca11",
          blockCreated: 4286263
        }
      },
      blockExplorers: {
        default: {
          name: "OP Mainnet Explorer",
          url: "https://optimistic.etherscan.io"
        }
      },
      blockTime: 2000,
      id: 10,
      name: "OP Mainnet",
      nativeCurrency: {
        decimals: 18,
        name: "Ether",
        symbol: "ETH"
      },
      rpcUrls: {
        default: {
          http: ["https://mainnet.optimism.io"]
        }
      }
    },
    defaultTransports: {
      bundlerUrl: "https://id-registry.slice.so/v1/wallet-rpc/10/bundler",
      paymasterUrl: "https://id-registry.slice.so/v1/wallet-rpc/10/paymaster",
      rpcUrl: "https://mainnet.optimism.io"
    },
    deploymentBlocks: {
      timelockPolicy: 161106700,
      weightedValidator: 160457626,
      weightedSigner: 161106701,
      scopedCallPolicy: 161106702,
      domainSignaturePolicy: 159727197,
      grantSignaturePolicy: 160584877,
      spendingLimitHook: 160002712,
      parentExecutor: 159727199,
      gasPolicy: 160014982
    },
    executionSafety: {
      maxCallGasLimit: "3000000",
      maxFeePerGas: "20000000000",
      maxNativeCostWei: "10000000000000000",
      maxPaymasterPostOpGasLimit: "500000",
      maxPaymasterVerificationGasLimit: "1000000",
      maxPrefundWei: "20000000000000000",
      maxPreVerificationGas: "5000000",
      maxPriorityFeePerGas: "2000000000",
      maxVerificationGasLimit: "5000000"
    },
    funding: {
      defaultPath: "self-funded-or-request-paymaster",
      sliceSponsorshipForExternalOrigins: false,
      sponsoredSecurityOperations: [
        "passkey-add",
        "passkey-remove",
        "recovery-cancel",
        "session-install"
      ]
    },
    rip7212Available: true,
    runtimeCodeHashes: {
      entryPoint:
        "0x8500fa816e3e71f78b1ad6e164b455c900b0b7f835e77916f8c43974a24050c2",
      sliceStaker:
        "0xe21613c42bf614cbd507e6d3b777d260a4ccad5ea457e763dee790797bb1ac43",
      kernelImplementation:
        "0xe7786ab2aace7a4f36e2ddbeabafdd4ac97620d87ccf1b0ff93c91834cd89805",
      kernelImmutableEcdsa:
        "0x3e4ba9f4cf585a443bfbbac8b25a9d028626fe36b626aeb504b6aa494d3f6c38",
      kernelFactory:
        "0xf697c838b76dd0bbcef3aedea443ca2a2e172dfb5f9d7cfbdffee8bec7c3d860",
      webAuthnSigner:
        "0x8193a72faf611507479c5d0c7cfd8d13ae4cc7c786b759f6c1bc46e31165fa50",
      erc6492BootstrapFactory:
        "0x4905c7e564164e541c88e8ffc20ba46052f4eb9e594d73eda2e254c7be4ace00",
      timestampPolicy:
        "0x1e7146c888fec3f757e9ed5473b766cdb8a782e1e10c39f65cbc68f4ab83c4d2",
      rateLimitPolicy:
        "0xb4fffdb494637e8e5bfc15d6500202c252392b498e518668f896dc6da0221183",
      denySignaturePolicy:
        "0x59bd2a7bcf409ca2c375e064f2e25f994db074facfcab0349b697cb50653e9c8",
      p256Verifier:
        "0x3cd725b6ba67b40b7979190c41a015e82cf21e098eb61832ba623f8538bab7fc",
      soladyP256Verifier:
        "0x9933b3f70809361dcfebe1f731b129890454cc29af5b32840dcae92400a8826b",
      timelockPolicy:
        "0xee7c7145e8b7a1732bd67570640a301f288cb192d8a954dcbd8c9ecbeb996782",
      slicerRegistryHook: null,
      weightedValidator:
        "0xdfb1331222b3148552a81d8de9bf16f107654d0f56eb1add529d39d2af5ea584",
      weightedSigner:
        "0x6d61cfabd4fdd638c3d1aac7f47ae93ba7cc88134cd25115b068a90a7eab8db5",
      domainSignaturePolicy:
        "0x60dc0c756698a440ae841dbfcf1ec34d8fb96816e4abda720e6597a98abc8d86",
      spendingLimitHook:
        "0x543fd73a23c9ee51e303d0f740b8d985e363bea43c07a2c0bb06327658f83e5e",
      parentExecutor:
        "0xb5c3ff8e141f91b7005496b9e3822636bd6c70bc31aedc5fd5afd8c538ed7fab",
      scopedCallPolicy:
        "0x6827e1e2352af4c8afadc097759e4d15ea1926dd7d184eb1845b12c55d97a2cd",
      gasPolicy:
        "0xcb70e32892c227a4f48e9056ffa1433f8197e1b55f80f0a6a664c9ff6c67ab93",
      cosignedSessionSigner: null,
      grantSignaturePolicy:
        "0xb6c91c2d82394769aadff3b42f327223defc48e74b461129dab21c6dc5973fd5",
      p256KeyVerifier:
        "0x8fbf2a15f491b36270cd29510f1cefb0af87452b08b17c42f71b19f9be4e5518",
      leanSphincsAdapter: null,
      compositeKeyVerifier:
        "0x1193ae65577d74b8a3ed51b451e89fa2b524027440630d483b79ea142cac7985",
      leanSphincsVerifier: null
    },
    supersededDeployments: {
      timelockPolicy: [],
      weightedValidator: [],
      weightedSigner: [],
      scopedCallPolicy: [],
      domainSignaturePolicy: [],
      grantSignaturePolicy: [],
      spendingLimitHook: [],
      parentExecutor: [],
      gasPolicy: []
    }
  },
  {
    admitted: true,
    appPermissions: {
      defaultFeeLimitWei: "1000000000000000"
    },
    authorityAdmission: {
      checkout: false,
      generic: false,
      management: false
    },
    chain: {
      contracts: {
        multicall3: {
          address: "0xca11bde05977b3631167028862be2a173976ca11",
          blockCreated: 5022
        }
      },
      blockExplorers: {
        default: {
          name: "Base Explorer",
          url: "https://basescan.org"
        }
      },
      blockTime: 200,
      id: 8453,
      name: "Base",
      nativeCurrency: {
        decimals: 18,
        name: "Ether",
        symbol: "ETH"
      },
      rpcUrls: {
        default: {
          http: ["https://mainnet.base.org"]
        }
      }
    },
    defaultTransports: {
      bundlerUrl: "https://id-registry.slice.so/v1/wallet-rpc/8453/bundler",
      paymasterUrl: "https://id-registry.slice.so/v1/wallet-rpc/8453/paymaster",
      rpcUrl: "https://mainnet.base.org"
    },
    deploymentBlocks: {
      timelockPolicy: 73109136,
      weightedValidator: 66618499,
      weightedSigner: 73109139,
      scopedCallPolicy: 73109151,
      domainSignaturePolicy: 59314201,
      grantSignaturePolicy: 67890933,
      spendingLimitHook: 62069241,
      parentExecutor: 59314221,
      gasPolicy: 62191954
    },
    executionSafety: {
      maxCallGasLimit: "3000000",
      maxFeePerGas: "20000000000",
      maxNativeCostWei: "10000000000000000",
      maxPaymasterPostOpGasLimit: "500000",
      maxPaymasterVerificationGasLimit: "1000000",
      maxPrefundWei: "20000000000000000",
      maxPreVerificationGas: "5000000",
      maxPriorityFeePerGas: "2000000000",
      maxVerificationGasLimit: "5000000"
    },
    funding: {
      defaultPath: "self-funded-or-request-paymaster",
      sliceSponsorshipForExternalOrigins: false,
      sponsoredSecurityOperations: [
        "passkey-add",
        "passkey-remove",
        "recovery-cancel",
        "session-install"
      ]
    },
    rip7212Available: true,
    runtimeCodeHashes: {
      entryPoint:
        "0x826b7ec542db9f3345234a25c2a6330a61f99483dedb6e6709928cc97e4e4d5d",
      sliceStaker:
        "0xe21613c42bf614cbd507e6d3b777d260a4ccad5ea457e763dee790797bb1ac43",
      kernelImplementation:
        "0x075a2402dbc18c449622bcf8263c16dda3db8677ed388ded909a8ebe7288ec99",
      kernelImmutableEcdsa:
        "0x252617828fe0473d2e5bf9ad2bf6f90c08637488371002cc3352a3eb296eb470",
      kernelFactory:
        "0xf697c838b76dd0bbcef3aedea443ca2a2e172dfb5f9d7cfbdffee8bec7c3d860",
      webAuthnSigner:
        "0x8193a72faf611507479c5d0c7cfd8d13ae4cc7c786b759f6c1bc46e31165fa50",
      erc6492BootstrapFactory:
        "0x4905c7e564164e541c88e8ffc20ba46052f4eb9e594d73eda2e254c7be4ace00",
      timestampPolicy:
        "0x1e7146c888fec3f757e9ed5473b766cdb8a782e1e10c39f65cbc68f4ab83c4d2",
      rateLimitPolicy:
        "0xb4fffdb494637e8e5bfc15d6500202c252392b498e518668f896dc6da0221183",
      denySignaturePolicy:
        "0x59bd2a7bcf409ca2c375e064f2e25f994db074facfcab0349b697cb50653e9c8",
      p256Verifier:
        "0x3cd725b6ba67b40b7979190c41a015e82cf21e098eb61832ba623f8538bab7fc",
      soladyP256Verifier:
        "0x9933b3f70809361dcfebe1f731b129890454cc29af5b32840dcae92400a8826b",
      timelockPolicy:
        "0xee7c7145e8b7a1732bd67570640a301f288cb192d8a954dcbd8c9ecbeb996782",
      slicerRegistryHook:
        "0xebb23baefd05d64772867195c74f2a9d3adb2be10e497325c0af01bda7ec18e1",
      weightedValidator:
        "0xc5fbf919338990d58d9508c9ddbd281374abaaa5560361a3ebd1c94f8e8fdb78",
      weightedSigner:
        "0x4dcdb5ee883d0ffb8ae3208fe77d9e3dd51e3df67bb89bdaa4710cf962774681",
      domainSignaturePolicy:
        "0x60dc0c756698a440ae841dbfcf1ec34d8fb96816e4abda720e6597a98abc8d86",
      spendingLimitHook:
        "0x543fd73a23c9ee51e303d0f740b8d985e363bea43c07a2c0bb06327658f83e5e",
      parentExecutor:
        "0xb5c3ff8e141f91b7005496b9e3822636bd6c70bc31aedc5fd5afd8c538ed7fab",
      scopedCallPolicy:
        "0x6827e1e2352af4c8afadc097759e4d15ea1926dd7d184eb1845b12c55d97a2cd",
      gasPolicy:
        "0xcb70e32892c227a4f48e9056ffa1433f8197e1b55f80f0a6a664c9ff6c67ab93",
      cosignedSessionSigner:
        "0x225b3492e22f24df2726db9e849b531793078048340e2202a6627f5222bafb53",
      grantSignaturePolicy:
        "0xb6c91c2d82394769aadff3b42f327223defc48e74b461129dab21c6dc5973fd5",
      p256KeyVerifier:
        "0x8fbf2a15f491b36270cd29510f1cefb0af87452b08b17c42f71b19f9be4e5518",
      leanSphincsAdapter: null,
      compositeKeyVerifier:
        "0x1193ae65577d74b8a3ed51b451e89fa2b524027440630d483b79ea142cac7985",
      leanSphincsVerifier: null
    },
    supersededDeployments: {
      timelockPolicy: [],
      weightedValidator: [],
      weightedSigner: [],
      scopedCallPolicy: [],
      domainSignaturePolicy: [],
      grantSignaturePolicy: [],
      spendingLimitHook: [],
      parentExecutor: [],
      gasPolicy: []
    }
  },
  {
    admitted: true,
    appPermissions: {
      defaultFeeLimitWei: "1000000000000000"
    },
    authorityAdmission: {
      checkout: false,
      generic: false,
      management: false
    },
    chain: {
      contracts: {
        multicall3: {
          address: "0xca11bde05977b3631167028862be2a173976ca11",
          blockCreated: 7654707
        }
      },
      blockExplorers: {
        default: {
          name: "Arbitrum One Explorer",
          url: "https://arbiscan.io"
        }
      },
      blockTime: 250,
      id: 42161,
      name: "Arbitrum One",
      nativeCurrency: {
        decimals: 18,
        name: "Ether",
        symbol: "ETH"
      },
      rpcUrls: {
        default: {
          http: ["https://arb1.arbitrum.io/rpc"]
        }
      }
    },
    defaultTransports: {
      bundlerUrl: "https://id-registry.slice.so/v1/wallet-rpc/42161/bundler",
      paymasterUrl:
        "https://id-registry.slice.so/v1/wallet-rpc/42161/paymaster",
      rpcUrl: "https://arb1.arbitrum.io/rpc"
    },
    deploymentBlocks: {
      timelockPolicy: 535207127,
      weightedValidator: 530601922,
      weightedSigner: 535207129,
      scopedCallPolicy: 535207131,
      domainSignaturePolicy: 525487146,
      grantSignaturePolicy: 531547414,
      spendingLimitHook: 527401081,
      parentExecutor: 525487149,
      gasPolicy: 527494509
    },
    executionSafety: {
      maxCallGasLimit: "3000000",
      maxFeePerGas: "20000000000",
      maxNativeCostWei: "10000000000000000",
      maxPaymasterPostOpGasLimit: "500000",
      maxPaymasterVerificationGasLimit: "1000000",
      maxPrefundWei: "20000000000000000",
      maxPreVerificationGas: "5000000",
      maxPriorityFeePerGas: "2000000000",
      maxVerificationGasLimit: "5000000"
    },
    funding: {
      defaultPath: "self-funded-or-request-paymaster",
      sliceSponsorshipForExternalOrigins: false,
      sponsoredSecurityOperations: [
        "passkey-add",
        "passkey-remove",
        "recovery-cancel",
        "session-install"
      ]
    },
    rip7212Available: true,
    runtimeCodeHashes: {
      entryPoint:
        "0x366bdda453c3f5701b236ddf48347220c1ea6404a7f01861d79a30d25bb6eb74",
      sliceStaker:
        "0xe21613c42bf614cbd507e6d3b777d260a4ccad5ea457e763dee790797bb1ac43",
      kernelImplementation:
        "0xd4e993d595eaee0c7c107b08d2086b1c5b6222a99763f6fc14f4c197288deebf",
      kernelImmutableEcdsa:
        "0x1fd14edaf85cabf14d2797479c0f4d0381803e835452008718f9d623dbca93e9",
      kernelFactory:
        "0xf697c838b76dd0bbcef3aedea443ca2a2e172dfb5f9d7cfbdffee8bec7c3d860",
      webAuthnSigner:
        "0x8193a72faf611507479c5d0c7cfd8d13ae4cc7c786b759f6c1bc46e31165fa50",
      erc6492BootstrapFactory:
        "0x4905c7e564164e541c88e8ffc20ba46052f4eb9e594d73eda2e254c7be4ace00",
      timestampPolicy:
        "0x1e7146c888fec3f757e9ed5473b766cdb8a782e1e10c39f65cbc68f4ab83c4d2",
      rateLimitPolicy:
        "0xb4fffdb494637e8e5bfc15d6500202c252392b498e518668f896dc6da0221183",
      denySignaturePolicy:
        "0x59bd2a7bcf409ca2c375e064f2e25f994db074facfcab0349b697cb50653e9c8",
      p256Verifier:
        "0x3cd725b6ba67b40b7979190c41a015e82cf21e098eb61832ba623f8538bab7fc",
      soladyP256Verifier:
        "0x9933b3f70809361dcfebe1f731b129890454cc29af5b32840dcae92400a8826b",
      timelockPolicy:
        "0xee7c7145e8b7a1732bd67570640a301f288cb192d8a954dcbd8c9ecbeb996782",
      slicerRegistryHook: null,
      weightedValidator:
        "0x3b3375c2271015dcff59bec86b7883850c3b0103097e7cdb0f12288449427ab2",
      weightedSigner:
        "0x832326bbc44a6a2f4e922284953ca2667b32c55fc9dc181f04ab01d9e59eccca",
      domainSignaturePolicy:
        "0x60dc0c756698a440ae841dbfcf1ec34d8fb96816e4abda720e6597a98abc8d86",
      spendingLimitHook:
        "0x543fd73a23c9ee51e303d0f740b8d985e363bea43c07a2c0bb06327658f83e5e",
      parentExecutor:
        "0xb5c3ff8e141f91b7005496b9e3822636bd6c70bc31aedc5fd5afd8c538ed7fab",
      scopedCallPolicy:
        "0x6827e1e2352af4c8afadc097759e4d15ea1926dd7d184eb1845b12c55d97a2cd",
      gasPolicy:
        "0xcb70e32892c227a4f48e9056ffa1433f8197e1b55f80f0a6a664c9ff6c67ab93",
      cosignedSessionSigner: null,
      grantSignaturePolicy:
        "0xb6c91c2d82394769aadff3b42f327223defc48e74b461129dab21c6dc5973fd5",
      p256KeyVerifier:
        "0x8fbf2a15f491b36270cd29510f1cefb0af87452b08b17c42f71b19f9be4e5518",
      leanSphincsAdapter: null,
      compositeKeyVerifier:
        "0x1193ae65577d74b8a3ed51b451e89fa2b524027440630d483b79ea142cac7985",
      leanSphincsVerifier: null
    },
    supersededDeployments: {
      timelockPolicy: [],
      weightedValidator: [],
      weightedSigner: [],
      scopedCallPolicy: [],
      domainSignaturePolicy: [],
      grantSignaturePolicy: [],
      spendingLimitHook: [],
      parentExecutor: [],
      gasPolicy: []
    }
  }
] as const

const buildContracts = (
  runtimeCodeHashes: Readonly<
    Record<keyof typeof canonicalContracts, Hex | null>
  >,
  deploymentBlocks: Readonly<
    Record<
      | "timelockPolicy"
      | "weightedValidator"
      | "weightedSigner"
      | "scopedCallPolicy"
      | "domainSignaturePolicy"
      | "grantSignaturePolicy"
      | "spendingLimitHook"
      | "parentExecutor"
      | "gasPolicy",
      number | null
    >
  >,
  supersededDeployments: Readonly<
    Record<
      | "timelockPolicy"
      | "weightedValidator"
      | "weightedSigner"
      | "scopedCallPolicy"
      | "domainSignaturePolicy"
      | "grantSignaturePolicy"
      | "spendingLimitHook"
      | "parentExecutor"
      | "gasPolicy",
      readonly { readonly address: Hex; readonly deploymentBlock: number }[]
    >
  >
) =>
  ({
    entryPoint: {
      ...canonicalContracts.entryPoint,
      runtimeCodeHash: runtimeCodeHashes.entryPoint ?? null
    },
    sliceStaker: {
      ...canonicalContracts.sliceStaker,
      runtimeCodeHash: runtimeCodeHashes.sliceStaker ?? null
    },
    kernelImplementation: {
      ...canonicalContracts.kernelImplementation,
      runtimeCodeHash: runtimeCodeHashes.kernelImplementation ?? null
    },
    kernelImmutableEcdsa: {
      ...canonicalContracts.kernelImmutableEcdsa,
      runtimeCodeHash: runtimeCodeHashes.kernelImmutableEcdsa ?? null
    },
    kernelFactory: {
      ...canonicalContracts.kernelFactory,
      runtimeCodeHash: runtimeCodeHashes.kernelFactory ?? null
    },
    webAuthnSigner: {
      ...canonicalContracts.webAuthnSigner,
      runtimeCodeHash: runtimeCodeHashes.webAuthnSigner ?? null
    },
    erc6492BootstrapFactory: {
      ...canonicalContracts.erc6492BootstrapFactory,
      runtimeCodeHash: runtimeCodeHashes.erc6492BootstrapFactory ?? null
    },
    timestampPolicy: {
      ...canonicalContracts.timestampPolicy,
      runtimeCodeHash: runtimeCodeHashes.timestampPolicy ?? null
    },
    rateLimitPolicy: {
      ...canonicalContracts.rateLimitPolicy,
      runtimeCodeHash: runtimeCodeHashes.rateLimitPolicy ?? null
    },
    denySignaturePolicy: {
      ...canonicalContracts.denySignaturePolicy,
      runtimeCodeHash: runtimeCodeHashes.denySignaturePolicy ?? null
    },
    p256Verifier: {
      ...canonicalContracts.p256Verifier,
      runtimeCodeHash: runtimeCodeHashes.p256Verifier ?? null
    },
    soladyP256Verifier: {
      ...canonicalContracts.soladyP256Verifier,
      runtimeCodeHash: runtimeCodeHashes.soladyP256Verifier ?? null
    },
    timelockPolicy: {
      ...canonicalContracts.timelockPolicy,
      runtimeCodeHash: runtimeCodeHashes.timelockPolicy ?? null,
      deploymentBlock: deploymentBlocks.timelockPolicy,
      superseded: supersededDeployments.timelockPolicy
    },
    slicerRegistryHook: {
      ...canonicalContracts.slicerRegistryHook,
      runtimeCodeHash: runtimeCodeHashes.slicerRegistryHook ?? null
    },
    weightedValidator: {
      ...canonicalContracts.weightedValidator,
      runtimeCodeHash: runtimeCodeHashes.weightedValidator ?? null,
      deploymentBlock: deploymentBlocks.weightedValidator,
      superseded: supersededDeployments.weightedValidator
    },
    weightedSigner: {
      ...canonicalContracts.weightedSigner,
      runtimeCodeHash: runtimeCodeHashes.weightedSigner ?? null,
      deploymentBlock: deploymentBlocks.weightedSigner,
      superseded: supersededDeployments.weightedSigner
    },
    domainSignaturePolicy: {
      ...canonicalContracts.domainSignaturePolicy,
      runtimeCodeHash: runtimeCodeHashes.domainSignaturePolicy ?? null,
      deploymentBlock: deploymentBlocks.domainSignaturePolicy,
      superseded: supersededDeployments.domainSignaturePolicy
    },
    spendingLimitHook: {
      ...canonicalContracts.spendingLimitHook,
      runtimeCodeHash: runtimeCodeHashes.spendingLimitHook ?? null,
      deploymentBlock: deploymentBlocks.spendingLimitHook,
      superseded: supersededDeployments.spendingLimitHook
    },
    parentExecutor: {
      ...canonicalContracts.parentExecutor,
      runtimeCodeHash: runtimeCodeHashes.parentExecutor ?? null,
      deploymentBlock: deploymentBlocks.parentExecutor,
      superseded: supersededDeployments.parentExecutor
    },
    scopedCallPolicy: {
      ...canonicalContracts.scopedCallPolicy,
      runtimeCodeHash: runtimeCodeHashes.scopedCallPolicy ?? null,
      deploymentBlock: deploymentBlocks.scopedCallPolicy,
      superseded: supersededDeployments.scopedCallPolicy
    },
    gasPolicy: {
      ...canonicalContracts.gasPolicy,
      runtimeCodeHash: runtimeCodeHashes.gasPolicy ?? null,
      deploymentBlock: deploymentBlocks.gasPolicy,
      superseded: supersededDeployments.gasPolicy
    },
    cosignedSessionSigner: {
      ...canonicalContracts.cosignedSessionSigner,
      runtimeCodeHash: runtimeCodeHashes.cosignedSessionSigner ?? null
    },
    grantSignaturePolicy: {
      ...canonicalContracts.grantSignaturePolicy,
      runtimeCodeHash: runtimeCodeHashes.grantSignaturePolicy ?? null,
      deploymentBlock: deploymentBlocks.grantSignaturePolicy,
      superseded: supersededDeployments.grantSignaturePolicy
    },
    p256KeyVerifier: {
      ...canonicalContracts.p256KeyVerifier,
      runtimeCodeHash: runtimeCodeHashes.p256KeyVerifier ?? null
    },
    leanSphincsAdapter: {
      ...canonicalContracts.leanSphincsAdapter,
      runtimeCodeHash: runtimeCodeHashes.leanSphincsAdapter ?? null
    },
    compositeKeyVerifier: {
      ...canonicalContracts.compositeKeyVerifier,
      runtimeCodeHash: runtimeCodeHashes.compositeKeyVerifier ?? null
    },
    leanSphincsVerifier: {
      ...canonicalContracts.leanSphincsVerifier,
      runtimeCodeHash: runtimeCodeHashes.leanSphincsVerifier ?? null
    }
  }) satisfies SliceWalletContractDeployments

const productionManifests = Object.fromEntries(
  deployments.map(
    ({
      deploymentBlocks,
      runtimeCodeHashes,
      supersededDeployments,
      ...deployment
    }) => {
      const manifest = {
        ...deployment,
        contracts: buildContracts(
          runtimeCodeHashes,
          deploymentBlocks,
          supersededDeployments
        )
      }
      return [manifest.chain.id, freezeManifest(parseBigIntFields(manifest))]
    }
  )
) as Readonly<Record<number, SliceWalletChainManifest>>

const canonicalDevelopmentManifest = productionManifests[8453]
if (canonicalDevelopmentManifest === undefined) {
  throw new Error("The canonical Base wallet manifest is missing.")
}

// Their runtimes hold the chain each was created on, so Base's hashes don't
// describe a local chain's copies.
const chainBoundContractNames = new Set<string>([
  "entryPoint",
  "kernelImplementation",
  "kernelImmutableEcdsa",
  "weightedValidator",
  "weightedSigner",
  "cosignedSessionSigner"
])
// The indexer reads these from their deployment block.
const indexedContractNames = new Set<string>([
  "timelockPolicy",
  "weightedValidator",
  "weightedSigner",
  "scopedCallPolicy",
  "domainSignaturePolicy",
  "grantSignaturePolicy",
  "spendingLimitHook",
  "parentExecutor",
  "gasPolicy"
])

const developmentManifest = freezeManifest({
  ...canonicalDevelopmentManifest,
  admitted: true,
  authorityAdmission: { checkout: true, generic: true, management: true },
  chain: {
    id: 31337,
    name: "Anvil",
    nativeCurrency: {
      decimals: 18,
      name: "Ether",
      symbol: "ETH"
    },
    rpcUrls: {
      default: {
        http: ["http://127.0.0.1:8545"]
      }
    },
    blockTime: 1000,
    blockExplorers: {
      default: {
        name: "Anvil RPC",
        url: "http://127.0.0.1:8545"
      }
    },
    contracts: {
      multicall3: {
        address: "0xca11bde05977b3631167028862be2a173976ca11",
        blockCreated: 0
      }
    }
  },
  contracts: Object.fromEntries(
    Object.entries(canonicalDevelopmentManifest.contracts).map(
      ([name, contract]) => [
        name,
        name === "sliceStaker"
          ? // Anvil's Staker is owned by Anvil's first account, which seeds it.
            {
              owner: "0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266",
              address: "0x9D5Bf6104639B9B7Ea2a36e244b64C2C2b92a929",
              initCodeHash:
                "0x7b9879e21027005e86f379d1bf207de161e6ca7a01286a920e1eb4ae55b56cc5",
              runtimeCodeHash: null
            }
          : {
              ...contract,
              runtimeCodeHash: chainBoundContractNames.has(name)
                ? null
                : contract.runtimeCodeHash,
              // Anvil's wallet contracts are read from its genesis, at the
              // addresses of this release.
              ...(indexedContractNames.has(name)
                ? { deploymentBlock: 0, superseded: [] }
                : {})
            }
      ]
    )
  ) as SliceWalletChainManifest["contracts"],
  defaultTransports: {
    bundlerUrl: "http://127.0.0.1:4337",
    paymasterUrl: "http://127.0.0.1:4338",
    rpcUrl: "http://127.0.0.1:8545"
  },
  rip7212Available: false
})

export const sliceWalletChainManifests = Object.freeze({
  ...productionManifests,
  [developmentManifest.chain.id]: developmentManifest
} as Readonly<Record<number, SliceWalletChainManifest>>)

/**
 * The authorization chain's contracts, Slice ID's revocation registry and
 * delegation verifier, deployed beside the wallet's at one address on every
 * chain. No wallet manifest lists them; they are the wallet's own all the
 * same, and no app call or grant's call rule may reach them.
 */
export const sliceWalletAuthorizationContractAddresses = Object.freeze({
  authorizationRevocationRegistry: "0xB2A9330825D6AabBf7Cc7004Bc0916291C3322AD",
  delegationVerifier: "0xb834E10D8CD7B7dC0b1CA71fe8522262591eEFB0"
} as const)

/**
 * The addresses the wallet's contracts, the authorization chain's included,
 * had in earlier releases. An account keeps the modules it installed, so
 * they stay the wallet's own.
 */
export const sliceWalletSupersededContractAddresses: readonly Hex[] =
  Object.freeze([] as const)

export const sliceWalletSupportedChainIds = Object.freeze(
  deployments
    .filter((deployment) => deployment.admitted)
    .map((deployment) => deployment.chain.id)
)

export const sliceWalletDevelopmentChainIds = Object.freeze([
  developmentManifest.chain.id
])

export const getSliceWalletChainManifest = (chainId: number) => {
  const manifest = sliceWalletChainManifests[chainId]
  if (manifest === undefined || !manifest.admitted) {
    throw new Error(`Slice Wallet chain ${chainId} is not provisioned.`)
  }
  return manifest
}

/**
 * Slice ID's paymaster on a chain where it sponsors operations (its manifest
 * lists sponsored ones), so any app using Slice ID can ask for sponsorship
 * without a paymaster of its own. None where Slice ID sponsors nothing, or on
 * a development chain, unless Slice's local stack sponsors it.
 */
export const getSliceWalletPaymasterUrl = (chainId: number) => {
  const manifest = sliceWalletChainManifests[chainId]
  if (
    manifest === undefined ||
    manifest.funding.sponsoredSecurityOperations.length === 0
  )
    return undefined
  if (!sliceWalletDevelopmentChainIds.some((id) => id === chainId))
    return manifest.defaultTransports.paymasterUrl
  return isSliceLocalChainSponsored()
    ? new URL(
        `/v1/wallet-rpc/${chainId}/paymaster`,
        getSliceServiceOrigin("registry")
      ).href
    : undefined
}

export const getSliceWalletChainPolicy = (chainId: number) => {
  const manifest = sliceWalletChainManifests[chainId]
  if (manifest === undefined) {
    throw new Error(`Slice Wallet chain ${chainId} is unsupported.`)
  }
  return manifest
}

export const assertSliceWalletAuthorityDeployment = ({
  authority,
  chainId
}: {
  authority: keyof SliceWalletChainManifest["authorityAdmission"]
  chainId: number
}) => {
  const manifest = getSliceWalletChainManifest(chainId)
  if (!manifest.authorityAdmission[authority]) {
    throw new Error(
      `Slice Wallet ${authority} authority is not verified on chain ${chainId}.`
    )
  }
  return manifest
}
