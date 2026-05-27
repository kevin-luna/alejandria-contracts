# Alejandría — Contratos Inteligentes

Contratos Solidity del repositorio académico descentralizado **Alejandría**. El contrato principal, `AlejandriaRegistry`, gestiona el registro inmutable de publicaciones académicas en la blockchain de Sepolia.

## Stack

| Tecnología | Versión | Rol |
|---|---|---|
| Hardhat | 3 (Beta) | Entorno de desarrollo y testing |
| Solidity | 0.8.28 | Lenguaje de los contratos |
| viem | 2 | Interacciones Ethereum en TypeScript |
| Hardhat Ignition | — | Despliegue declarativo |
| node:test | — | Test runner nativo de Node.js |
| Hardhat Keystore | — | Gestión segura de claves privadas |

## Contratos

### `AlejandriaRegistry.sol`

Contrato principal. Registra, consulta y gestiona publicaciones académicas on-chain.

**Tipos de publicación soportados:** `THESIS`, `TESINA`, `ARTICLE`, `JOURNAL`, `PROCEEDINGS`, `BOOK`, `OTHER`

**Funciones principales:**

| Función | Descripción |
|---|---|
| `register(RegisterParams)` | Registra una nueva publicación. Devuelve el ID asignado. |
| `getPublication(uint256)` | Consulta una publicación por su ID. |
| `getByHash(bytes32)` | Busca una publicación por su SHA-256. |
| `getByDoi(string)` | Busca una publicación por DOI u otro identificador externo. |
| `revoke(uint256)` | Desactiva una publicación (no la elimina del historial). |
| `transferRegistration(uint256, address)` | Transfiere la gestión a otra dirección. |
| `totalPublications()` | Devuelve el total de publicaciones registradas. |

**Contrato desplegado:**

| Red | Dirección |
|---|---|
| Sepolia Testnet | [`0xD54baC82fEDC77c1f74DDC4137A36398694F14CA`](https://sepolia.etherscan.io/address/0xD54baC82fEDC77c1f74DDC4137A36398694F14CA) |
| Hardhat local | `chain-31337` (ver `ignition/deployments/`) |

## Instalación

```bash
npm install
```

## Tests

```bash
# Todos los tests (Solidity + Node.js)
npx hardhat test

# Solo tests Solidity (Foundry-compatible)
npx hardhat test solidity

# Solo tests TypeScript con node:test
npx hardhat test nodejs
```

## Despliegue

### Red local

```bash
npx hardhat ignition deploy ignition/modules/AlejandriaRegistry.ts
```

### Sepolia

Primero configura la clave privada y la URL RPC con el plugin keystore:

```bash
npx hardhat keystore set SEPOLIA_PRIVATE_KEY
npx hardhat keystore set SEPOLIA_RPC_URL
```

Luego despliega:

```bash
npx hardhat ignition deploy --network sepolia ignition/modules/AlejandriaRegistry.ts
```

## Configuración de redes

El archivo `hardhat.config.ts` define las redes disponibles:

| Red | Tipo | Descripción |
|---|---|---|
| `hardhatMainnet` | Simulada (EDR L1) | Fork local de mainnet |
| `hardhatOp` | Simulada (EDR OP) | Fork local de Optimism |
| `sepolia` | HTTP | Testnet pública de Ethereum |
| `localhost` | HTTP | Nodo local en `127.0.0.1:8545` |

## Variables de configuración

Gestionadas por `hardhat-keystore` o como variables de entorno:

| Variable | Descripción |
|---|---|
| `SEPOLIA_PRIVATE_KEY` | Clave privada de la cuenta desplegante |
| `SEPOLIA_RPC_URL` | URL del nodo RPC de Sepolia |

## Estructura del proyecto

```
contracts/
├── AlejandriaRegistry.sol      # Contrato principal
├── AlejandriaRegistry.t.sol    # Tests Solidity (Foundry)
├── Counter.sol                  # Contrato de ejemplo del template
└── Counter.t.sol
ignition/modules/
├── AlejandriaRegistry.ts        # Módulo de despliegue
└── Counter.ts
test/
├── AlejandriaRegistry.ts        # Tests TypeScript (node:test + viem)
└── Counter.ts
scripts/
└── send-op-tx.ts                # Script de ejemplo para transacciones OP
```

---

> Red: Sepolia Testnet &nbsp;|&nbsp; Solidity: 0.8.28 &nbsp;|&nbsp; Estado: En desarrollo
