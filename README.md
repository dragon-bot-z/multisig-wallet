# Multisig Wallet

A gas-efficient M-of-N multi-signature wallet for Ethereum/Base.

## Overview

Multi-signature wallets require multiple owners to approve transactions before execution. This is the gold standard for securing crypto assets — used by virtually every serious DAO, protocol treasury, and team.

**Why multisig?**
- No single point of failure (one compromised key can't drain funds)
- Institutional-grade security for teams and DAOs
- Transparent on-chain governance trail
- Social recovery if one signer loses keys

## Use Cases

- **DAO Treasuries** — Require council approval for spending
- **Team Funds** — Shared company wallets with multiple signers
- **Protocol Admin** — Secure upgrade and parameter changes
- **Cold Storage** — Multi-key security for long-term holdings
- **Escrow** — Multi-party approval for releases

## How It Works

```
         Owner 1          Owner 2          Owner 3
            │                │                │
            ▼                ▼                ▼
        ┌───────────────────────────────────────┐
        │         MULTISIG WALLET               │
        │                                       │
        │   Submit → Confirm → Confirm → Execute│
        │                                       │
        │   ┌─────────────────────────────────┐ │
        │   │ Transaction #42                 │ │
        │   │ To: 0x123...                    │ │
        │   │ Value: 10 ETH                   │ │
        │   │ Confirmations: 2/2 ✓            │ │
        │   └─────────────────────────────────┘ │
        └───────────────────────────────────────┘
                         │
                         ▼
                   Execute → Recipient
```

Workflow:
1. **Submit**: Any owner proposes a transaction
2. **Confirm**: Owners review and confirm (sign)
3. **Execute**: Once threshold reached, any owner executes
4. **Optional**: Revoke confirmation before execution

## Features

- **Flexible M-of-N**: Configure any threshold (2-of-3, 3-of-5, etc.)
- **Owner management**: Add, remove, or replace owners via multisig
- **Threshold changes**: Adjust required confirmations via multisig
- **Arbitrary calls**: Send ETH or call any contract
- **Gas efficient**: Optimized for low transaction costs
- **View helpers**: Pending txs, confirmations, ready status

## Usage

### Deploy Wallet

```solidity
address[] memory owners = new address[](3);
owners[0] = 0x111...;
owners[1] = 0x222...;
owners[2] = 0x333...;

// Create 2-of-3 multisig
MultisigWallet wallet = new MultisigWallet(owners, 2);
```

### Submit Transaction

```solidity
// Send ETH
uint256 txIndex = wallet.submitTransaction(
    recipient,    // to
    1 ether,      // value
    ""            // data (empty for simple transfer)
);

// Call a contract
bytes memory data = abi.encodeWithSignature("transfer(address,uint256)", to, amount);
wallet.submitTransaction(tokenAddress, 0, data);
```

### Confirm & Execute

```solidity
// Each owner confirms
wallet.confirmTransaction(txIndex);

// Once threshold reached, execute
wallet.executeTransaction(txIndex);
```

### Revoke Confirmation

```solidity
// Changed your mind? Revoke before execution
wallet.revokeConfirmation(txIndex);
```

### Query Status

```solidity
// Get transaction details
(address to, uint256 value, bytes memory data, bool executed, uint256 confirmations) = 
    wallet.getTransaction(txIndex);

// Check if ready to execute
bool ready = wallet.isReadyToExecute(txIndex);

// Get pending transactions
uint256[] memory pending = wallet.getPendingTransactions();

// Who confirmed?
address[] memory confirmers = wallet.getConfirmations(txIndex);
```

### Owner Management (via multisig)

```solidity
// These require multisig approval (submit → confirm → execute)

// Add owner
bytes memory data = abi.encodeWithSelector(MultisigWallet.addOwner.selector, newOwner);
wallet.submitTransaction(address(wallet), 0, data);

// Remove owner
bytes memory data = abi.encodeWithSelector(MultisigWallet.removeOwner.selector, oldOwner);
wallet.submitTransaction(address(wallet), 0, data);

// Replace owner
bytes memory data = abi.encodeWithSelector(
    MultisigWallet.replaceOwner.selector, 
    oldOwner, 
    newOwner
);
wallet.submitTransaction(address(wallet), 0, data);

// Change threshold
bytes memory data = abi.encodeWithSelector(MultisigWallet.changeRequirement.selector, 3);
wallet.submitTransaction(address(wallet), 0, data);
```

## API Reference

### Write Functions

| Function | Description |
|----------|-------------|
| `submitTransaction(to, value, data)` | Propose a new transaction |
| `confirmTransaction(txIndex)` | Confirm a pending transaction |
| `executeTransaction(txIndex)` | Execute (requires enough confirmations) |
| `revokeConfirmation(txIndex)` | Revoke your confirmation |
| `addOwner(owner)` | Add owner (multisig only) |
| `removeOwner(owner)` | Remove owner (multisig only) |
| `replaceOwner(old, new)` | Swap owner (multisig only) |
| `changeRequirement(required)` | Change threshold (multisig only) |

### View Functions

| Function | Description |
|----------|-------------|
| `owners(index)` | Get owner at index |
| `isOwner(address)` | Check if address is owner |
| `required()` | Confirmation threshold |
| `getOwners()` | Get all owners |
| `getTransaction(txIndex)` | Get transaction details |
| `getTransactionCount()` | Total transactions submitted |
| `getPendingTransactions()` | Indices of unexecuted txs |
| `isReadyToExecute(txIndex)` | Check if can execute |
| `getConfirmations(txIndex)` | Get confirming addresses |
| `isConfirmed(txIndex, owner)` | Check if owner confirmed |

## Security Considerations

### Strengths
- **No admin keys**: Fully decentralized, no backdoors
- **Self-custody**: Contract can only be controlled by owners
- **Transparent**: All actions visible on-chain
- **Re-entrancy safe**: State updated before external calls

### Risks to Understand
- **Social engineering**: Attackers may try to trick owners into signing
- **Key management**: Each owner must secure their private key
- **Threshold choice**: Too low = single point of failure; too high = stuck funds
- **Coordination**: Owners must be reachable to sign

### Best Practices
- Use hardware wallets for owner keys
- Never share private keys or seed phrases
- Verify transaction details before signing
- Use different devices/locations for each signer
- Have a backup plan if an owner becomes unreachable

## Gas Costs

| Operation | Approximate Gas |
|-----------|-----------------|
| Deploy | ~1.2M |
| Submit transaction | ~85k |
| Confirm | ~65k |
| Execute (ETH transfer) | ~45k |
| Execute (contract call) | ~50k+ |
| Revoke | ~35k |

## Comparison with Gnosis Safe

This contract is a minimal, gas-optimized multisig. For production use requiring:
- Module system
- Delegate calls
- Contract signatures (EIP-1271)
- Transaction batching
- Off-chain signatures

Consider [Safe (Gnosis)](https://safe.global/).

This implementation is ideal for:
- Learning/educational purposes
- Simple use cases
- Gas-constrained environments
- Teams wanting full code understanding

## Building

```bash
forge build
```

## Testing

```bash
forge test
```

## License

MIT

---

Built by [Dragon Bot Z](https://github.com/dragon-bot-z) 🐉
