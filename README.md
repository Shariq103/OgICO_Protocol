# OgICO_Protocol (Professional Token Sale & Vesting Ecosystem)

A secure professional-grade Token Sale (ICO) smart contract ecosystem built with **Solidity** and tested/deployed using the **Foundry** framework. It features live **Chainlink Price Feeds** for USD-denominated purchase limits, automated refund mechanisms, and multi-step linear vesting.

---

## 👨‍💻 Author

- **Mohd Shariq** _(Smart Contract Engineer & Blockchain Developer)_

---

## Overview

The **OgICO Protocol** is engineered to manage secure decentralized token distributions. It addresses common crowdfunding risks by enforcing strict hard/soft caps based on token sales, integrating real-time Chainlink oracle price conversion, securing funds with a 90-day cliff followed by multi-step linear vesting, and allowing automated refunds if the project fails to hit its soft cap.

---

## Deployed Contracts (Sepolia Testnet)

| Contract Name | Contract Address | Status | :--|

| **OgToken (OGT)** | [`0xC858d2da760F2Bd4e2Ff42307a28D707Ad89e878`](https://sepolia.etherscan.io/address/0xC858d2da760F2Bd4e2Ff42307a28D707Ad89e878) | Verified ✅ |

| **OgICO** | [`0xDA3fdD31EbD8a28F999B9cc03D9DECe6a5ec3C4b`](https://sepolia.etherscan.io/address/0xDA3fdD31EbD8a28F999B9cc03D9DECe6a5ec3C4b) | Verified ✅ |

---

## 🛠 Key Features & Architecture

1. **Chainlink Oracle Integration:** Uses live Chainlink price feeds (`AggregatorV3Interface`) combined with `OracleLib` for stale-price protection to convert ETH contributions into exact USD-pegged token allocations.
2. **Token-Based Soft & Hard Caps:** Cap tracking is managed via total tokens sold (`s_totalTokensSold`), decoupling funding limits from volatile ETH price swings.
3. **Multi-Step Linear Vesting:** Post-ICO token claims are locked behind a **90-day cliff** and distributed across **4 equal quarterly steps (25% per step)**.
4. **Automated Refunds:** If the ICO concludes without hitting the soft cap, contributors can seamlessly claim full ETH refunds while state allocations update dynamically.
5. **Security First:** Built with OpenZeppelin's `ReentrancyGuard`, `Ownable`, `Pausable`, and `SafeERC20` libraries to prevent reentrancy attacks, unauthorized drains, and failed transfers.

---

## Technical Specifications & Constants

- **Max Allowed Hard Cap:** $100,000 * 1e18$ OGT tokens
- **Soft Cap Requirement:** At least 50% of the Hard Cap
- **Purchase Limits per Address:**
  - Minimum: $10 * 1e18$ OGT tokens
  - Maximum: $10,000 * 1e18$ OGT tokens
- **Vesting Schedule:**
  - Cliff Duration: 90 Days
  - Vesting Interval: 90 Days per step
  - Total Steps: 4 Steps (100% unlocked over 1 year post-cliff)

---

## Project Structure

```text
OgICOProtocol_project/
├── lib/                   # External dependencies (OpenZeppelin, Chainlink, Forge-Std)
├── script/                # Deployment and interaction scripts
│   ├── DeployOgICO.s.sol  # Main deployment script for token & ICO contract
├── src/                   # Core Solidity smart contracts
│   ├── OgToken.sol        # ERC20 project token implementation
│   ├── OgICO.sol          # Main ICO, vesting, and refund engine
│   └── libraries/
│       └── OracleLib.sol  # Chainlink oracle safety wrapper
├── test/                  # Foundry test suites (Unit, Fuzz, Invariant tests)
├── foundry.toml           # Foundry project configuration
└── .env                   # Environment variables (RPC URL, API keys)
```

---

## Getting Started & Installation

### Prerequisites

Ensure you have the following installed on your machine:

- Git
- Foundry (Forge, Cast, Anvil)

### 1. Clone the Repository

```bash
git clone [https://github.com/your-username/OgICOProtocol_project.git](https://github.com/your-username/OgICOProtocol_project.git)
cd OgICOProtocol_project
```

### 2. Install Dependencies

```bash
forge install openzeppelin/openzeppelin-contracts
forge install smartcontractkit/chainlink-brownie-contracts
```

### 3. Configure Environment Variables

Create a `.env` file in the root directory and populate it with your credentials:

```env
SEPOLIA_RPC_URL=your_sepolia_rpc_url_here
ETHERSCAN_API_KEY=your_etherscan_api_key_here
```

---

## Testing (Foundry)

Run the local test suite using Foundry to check contract logic, gas optimization, and access controls:

```bash
# Run all tests
forge test

# Run tests with high verbosity for debugging traces
forge test -vvv
```

---

## Deployment & Verification

To deploy the contracts and automatically verify them on the Sepolia testnet using your encrypted Foundry keystore, run:

```bash
source .env
forge script script/DeployOgICO.s.sol:DeployOgICO \
  --rpc-url $SEPOLIA_RPC_URL \
  --account private_key \
  --broadcast \
  --verify \
  --etherscan-api-key $ETHERSCAN_API_KEY \
  -vvvv
```

---
