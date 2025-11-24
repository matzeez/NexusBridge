# NexusBridge Protocol

A cross-asset bridge protocol built on Stacks that enables users to bridge token pairs and receive liquidity provider credits.

## Overview

NexusBridge is a decentralized liquidity protocol that allows users to create bridging channels between token pairs. Users can provide liquidity, bridge assets, and earn credits representing their share of the liquidity pool. The protocol uses an automated market maker (AMM) style mechanism with a constant product formula for credit calculation.

## Key Features

- **Bridge Channels**: Create channels between any two token pairs
- **Liquidity Provision**: Seed channels with initial liquidity and receive credits
- **Asset Bridging**: Bridge tokens through channels and receive proportional credits
- **Flexible Exit**: Burn credits to withdraw proportional amounts of both tokens
- **Fee System**: Configurable toll rate (default 0.3%) on bridge transactions
- **Slippage Protection**: Minimum output parameters on all trading functions
- **Admin Controls**: Pausable contract with channel activation controls

## Architecture

### Data Structures

**Bridge Channels**
Each channel tracks:
- Origin and destination token principals
- Balance of each token in the channel
- Total credits issued
- Active status

**Traveler Credits**
Tracks each user's credit balance per channel, representing their share of the liquidity pool.

**Crossing History**
Records all bridge transactions including traveler, amount, credits received, and timestamp.

## Core Functions

### For Liquidity Providers

#### `establish-channel`
```clarity
(establish-channel (origin-token principal) (destination-token principal))
```
Creates a new bridge channel between two tokens. Only callable by contract owner.

**Parameters:**
- `origin-token`: Principal of the first token
- `destination-token`: Principal of the second token

**Returns:** Channel ID

#### `seed-channel`
```clarity
(seed-channel (channel-id uint) (origin-amount uint) (destination-amount uint))
```
Provides initial liquidity to a channel and receives initial credits.

**Parameters:**
- `channel-id`: The channel to seed
- `origin-amount`: Amount of origin token to deposit
- `destination-amount`: Amount of destination token to deposit

**Returns:** Initial credits minted (origin-amount × destination-amount)

**Requirements:**
- Channel must exist and be active
- Both amounts must be greater than zero
- Channel must not have been previously seeded

### For Bridge Users

#### `cross-bridge`
```clarity
(cross-bridge (channel-id uint) (bridge-amount uint) (min-credits-out uint))
```
Bridge tokens through a channel and receive credits.

**Parameters:**
- `channel-id`: The channel to bridge through
- `bridge-amount`: Total amount to bridge
- `min-credits-out`: Minimum credits expected (slippage protection)

**Returns:** Credits minted

**How it works:**
1. Bridge toll (0.3% default) is deducted from bridge amount
2. Remaining amount is split equally between origin and destination shares
3. Credits are calculated using the constant product formula
4. User's credit balance is updated

**Credit Calculation:**
```
toll = bridge-amount × toll-rate / 10000
amount-after-toll = bridge-amount - toll
origin-share = amount-after-toll / 2
destination-share = amount-after-toll / 2
credits-minted = (min(origin-share, destination-share) × total-credits) / max(origin-balance, destination-balance)
```

#### `exit-bridge`
```clarity
(exit-bridge (channel-id uint) (credits-to-burn uint) (min-amount-out uint))
```
Burn credits to withdraw proportional amounts of both tokens.

**Parameters:**
- `channel-id`: The channel to exit from
- `credits-to-burn`: Amount of credits to burn
- `min-amount-out`: Minimum total amount expected (slippage protection)

**Returns:** Total amount withdrawn

**How it works:**
1. Calculates proportional share of each token based on credits
2. Reduces channel balances and total credits
3. Updates user's credit balance

**Withdrawal Calculation:**
```
origin-out = (credits-to-burn × origin-balance) / total-credits
destination-out = (credits-to-burn × destination-balance) / total-credits
total-amount-out = origin-out + destination-out
```

### Read-Only Functions

#### `get-channel`
Returns all information about a specific channel.

#### `get-traveler-credits`
Returns a user's credit balance for a specific channel.

#### `calculate-bridge-credits`
Estimates credits that would be minted for a given bridge amount (preview function).

#### `get-bridge-toll-rate`
Returns the current toll rate in basis points.

#### `get-total-crossings`
Returns the total number of bridge transactions.

#### `get-crossing-history`
Returns details of a specific crossing transaction.

#### `is-paused`
Returns whether the contract is currently paused.

### Admin Functions

#### `set-bridge-toll`
```clarity
(set-bridge-toll (new-toll uint))
```
Updates the bridge toll rate. Maximum 10% (1000 basis points).

#### `set-nexus-treasury`
```clarity
(set-nexus-treasury (new-treasury principal))
```
Updates the treasury address (future fee collection).

#### `toggle-pause`
```clarity
(toggle-pause)
```
Pauses or unpauses the contract.

#### `deactivate-channel`
```clarity
(deactivate-channel (channel-id uint))
```
Deactivates a specific channel, preventing new transactions.

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | err-owner-only | Function restricted to contract owner |
| u101 | err-invalid-amount | Amount is zero or invalid |
| u102 | err-insufficient-balance | User has insufficient credits |
| u103 | err-bridge-not-found | Channel doesn't exist or is inactive |
| u104 | err-slippage-exceeded | Output below minimum specified |
| u105 | err-invalid-token | Invalid token configuration |
| u106 | err-already-initialized | Channel already seeded |
| u107 | err-not-initialized | Channel not yet seeded |
| u108 | err-transfer-failed | Token transfer failed |

## Usage Example

### Creating and Using a Channel

```clarity
;; 1. Owner establishes a channel
(contract-call? .nexusbridge establish-channel .token-a .token-b)
;; Returns: (ok true) with channel-id: u1

;; 2. User seeds the channel with initial liquidity
(contract-call? .nexusbridge seed-channel u1 u1000000 u1000000)
;; Returns: (ok u1000000000000) - initial credits

;; 3. Another user bridges tokens
(contract-call? .nexusbridge cross-bridge u1 u10000 u9500)
;; Bridges 10,000 tokens, expects at least 9,500 credits
;; Returns: (ok u9700) - actual credits minted

;; 4. User exits by burning credits
(contract-call? .nexusbridge exit-bridge u1 u5000 u9800)
;; Burns 5,000 credits, expects at least 9,800 tokens total
;; Returns: (ok u10050) - total tokens withdrawn
```

## Security Considerations

1. **Slippage Protection**: Always use appropriate `min-credits-out` and `min-amount-out` parameters to protect against front-running
2. **Channel Seeding**: Only the first seeder sets the initial price ratio
3. **Admin Controls**: Contract owner has significant control; ensure trusted ownership
4. **Token Approvals**: Users must approve token transfers before interacting with channels
5. **Pausability**: Contract can be paused by owner in emergency situations