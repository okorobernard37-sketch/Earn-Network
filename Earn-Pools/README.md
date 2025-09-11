# RewardProtocol Smart Contract

## Overview

RewardProtocol is a comprehensive reward and staking system built on the Stacks blockchain. It implements a multi-tier reward system with staking capabilities, governance features, and dynamic reward calculations. Users can stake tokens in various pools, earn rewards based on their stake duration and amount, and participate in protocol governance.

## Features

### Core Functionality
- **Multi-Pool Staking**: Create and manage multiple reward pools with different parameters
- **Dynamic Rewards**: Reward calculations based on stake amount, duration, and multipliers
- **Flexible Staking Periods**: Configurable minimum and maximum staking periods per pool
- **Governance System**: Token-based voting on protocol proposals
- **Emergency Controls**: Administrative functions for protocol security

### Token Features
- **Native Token**: Built-in fungible token (RewardToken - RWT) with 6 decimals
- **Reward Distribution**: Automated reward minting and distribution
- **Transfer Functions**: Standard token transfer capabilities

### Governance Features
- **Proposal System**: Create and vote on protocol governance proposals
- **Voting Power**: Voting power based on token holdings
- **Proposal Types**: Support for different types of governance proposals
- **Time-Limited Voting**: Configurable voting periods for proposals

## Contract Architecture

### Constants
- `MIN-STAKE-AMOUNT`: 1,000,000 (1 token with 6 decimals)
- `MAX-POOLS`: 10 maximum pools
- `BLOCKS-PER-DAY`: 144 (assuming 10-minute blocks)
- `GOVERNANCE-THRESHOLD`: 1,000,000,000 (1000 tokens for proposals)

### Data Structures

#### Reward Pools
```clarity
{
  name: string-ascii 50,
  reward-rate: uint,
  total-staked: uint,
  min-stake-period: uint,
  max-stake-period: uint,
  active: bool,
  created-at: uint,
  creator: principal
}
```

#### User Stakes
```clarity
{
  amount: uint,
  stake-start: uint,
  stake-period: uint,
  last-claim: uint,
  multiplier: uint
}
```

#### User Rewards
```clarity
{
  total-earned: uint,
  total-claimed: uint,
  pending-rewards: uint,
  last-update: uint
}
```

## Functions

### Pool Management

#### `create-reward-pool`
Creates a new reward pool with specified parameters.

**Parameters:**
- `name`: Pool name (string-ascii 50)
- `reward-rate`: Rewards per block per unit staked
- `min-stake-period`: Minimum staking period in blocks
- `max-stake-period`: Maximum staking period in blocks

**Returns:** Pool ID (uint)

#### `get-pool-info`
Retrieves information about a specific pool.

**Parameters:**
- `pool-id`: The pool identifier

**Returns:** Pool information or none

### Staking Functions

#### `stake-tokens`
Stakes tokens in a specified pool for a given period.

**Parameters:**
- `pool-id`: Target pool identifier
- `amount`: Amount of tokens to stake
- `stake-period`: Staking duration in blocks

**Returns:** Success boolean

#### `unstake-tokens`
Unstakes tokens from a pool after the staking period ends.

**Parameters:**
- `pool-id`: Pool identifier
- `amount`: Amount to unstake

**Returns:** Success boolean

#### `claim-rewards`
Claims pending rewards from a staking pool.

**Parameters:**
- `pool-id`: Pool identifier

**Returns:** Amount of rewards claimed

### Reward Calculations

#### Stake Multipliers
- 1-7 days: 1.0x multiplier
- 8-30 days: 1.1x multiplier
- 31-90 days: 1.25x multiplier
- 91-365 days: 1.5x multiplier
- 365+ days: 2.0x multiplier

#### Reward Formula
```
base-reward = stake-amount × reward-rate × blocks-passed
final-reward = (base-reward × multiplier) / 100
```

### Governance Functions

#### `create-proposal`
Creates a new governance proposal.

**Parameters:**
- `title`: Proposal title (string-ascii 100)
- `description`: Proposal description (string-ascii 500)
- `proposal-type`: Type of proposal (string-ascii 50)
- `voting-period`: Voting duration in blocks

**Returns:** Proposal ID

#### `vote-on-proposal`
Votes on an active governance proposal.

**Parameters:**
- `proposal-id`: Proposal identifier
- `vote`: Vote choice (true for yes, false for no)

**Returns:** Success boolean

### Administrative Functions

#### `pause-contract` / `unpause-contract`
Emergency controls to pause/unpause contract operations.

#### `set-emergency-admin`
Sets an emergency administrator for the contract.

#### `update-pool-status`
Activates or deactivates a reward pool.

#### `update-protocol-fee`
Updates the protocol fee rate (max 10%).

### Read-Only Functions

#### `get-pending-rewards`
Calculates pending rewards for a user in a specific pool.

#### `get-user-stake-info`
Retrieves staking information for a user in a pool.

#### `get-protocol-info`
Returns general protocol information and statistics.

## Error Codes

- `ERR-NOT-AUTHORIZED` (u100): Insufficient permissions
- `ERR-INSUFFICIENT-BALANCE` (u101): Insufficient token balance
- `ERR-INVALID-AMOUNT` (u102): Invalid amount parameter
- `ERR-POOL-NOT-FOUND` (u103): Pool does not exist
- `ERR-ALREADY-EXISTS` (u104): Resource already exists
- `ERR-NOT-FOUND` (u105): Resource not found
- `ERR-STAKING-LOCKED` (u106): Staking period not completed
- `ERR-INVALID-PERIOD` (u107): Invalid time period
- `ERR-REWARD-CALCULATION-FAILED` (u108): Reward calculation error
- `ERR-GOVERNANCE-ACTIVE` (u109): Governance operation in progress
- `ERR-INVALID-PROPOSAL` (u110): Invalid proposal
- `ERR-INVALID-INPUT` (u111): Invalid input parameter

## Usage Examples

### Creating a Pool
```clarity
(contract-call? .reward-protocol create-reward-pool 
  "High Yield Pool" 
  u1000 
  u1440 
  u525600)
```

### Staking Tokens
```clarity
(contract-call? .reward-protocol stake-tokens 
  u1 
  u5000000 
  u43200)
```

### Claiming Rewards
```clarity
(contract-call? .reward-protocol claim-rewards u1)
```

### Creating a Proposal
```clarity
(contract-call? .reward-protocol create-proposal
  "Increase reward rates"
  "Proposal to increase base reward rates by 10%"
  "reward-adjustment"
  u14400)
```

## Security Considerations

### Access Control
- Contract owner has administrative privileges
- Emergency admin can be set for critical operations
- Pool creators have limited control over their pools

### Validation
- All inputs are validated for type and range
- Principal validation prevents contract self-interaction
- Amount validation ensures positive values

### Emergency Features
- Contract can be paused in emergency situations
- Emergency withdrawal functions for critical scenarios
- Administrative controls for pool management