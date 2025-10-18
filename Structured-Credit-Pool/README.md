# Structured Debt Securities Pool Smart Contract

## Overview

This Clarity smart contract implements a multi-tranche investment vehicle designed for diversified debt portfolios. It enables investors to participate in structured products with varying risk and return profiles through a waterfall payment distribution mechanism.

## Description

The contract manages a pool of underlying debt securities and divides investor capital into three tranches with distinct risk/return characteristics:

- **Senior Tranche**: Highest priority in payment waterfall, lowest risk, lowest returns (3% APR)
- **Mezzanine Tranche**: Intermediate priority, moderate risk/returns (6% APR)
- **Equity Tranche**: Lowest priority, highest risk, highest potential returns (12% APR)

Payment distributions follow a strict waterfall structure where senior tranches receive payments first, followed by mezzanine, and finally equity tranches absorb first losses while earning residual returns.

## Key Features

### Multi-Tranche Structure
- Three investment tranches with configurable capacity limits
- Waterfall payment priority system
- Individual interest rates per tranche based on risk profile

### Debt Asset Management
- Add multiple underlying debt securities to the pool
- Track issuer, principal, interest rate, maturity, and credit rating
- Mark defaulted assets with recovery rate adjustments
- Real-time pool valuation updates

### Investor Operations
- Invest in specific tranches up to capacity limits
- Track individual positions per tranche
- Calculate and claim accrued interest
- Withdraw principal after pool maturity

### Administrative Controls
- Pool initialization and lifecycle management
- Authorized manager system for delegated administration
- Emergency stop functionality
- Pool closure mechanisms

## Architecture

### Tranche Configuration

| Tranche | Type ID | Capacity | Interest Rate | Priority |
|---------|---------|----------|---------------|----------|
| Senior | 1 | 10,000,000,000 | 300 bps (3%) | 1 |
| Mezzanine | 2 | 5,000,000,000 | 600 bps (6%) | 2 |
| Equity | 3 | 2,000,000,000 | 1200 bps (12%) | 3 |

### Pool States

- **Active (1)**: Pool is open for investments and operational
- **Closed (2)**: Pool is closed to new investments
- **Defaulted (3)**: Emergency state, all operations halted

## Public Functions

### Pool Management

#### `initialize-pool`
```clarity
(initialize-pool (maturity-duration-blocks uint))
```
Initializes the pool with three tranches and sets maturity date. Only callable by contract owner once.

**Parameters:**
- `maturity-duration-blocks`: Number of blocks until pool maturity

**Returns:** `(ok true)` on success

#### `add-pool-asset`
```clarity
(add-pool-asset (issuer principal) (face-value uint) (interest-rate uint) (maturity-date uint) (credit-rating uint))
```
Adds a new debt security to the underlying asset pool.

**Parameters:**
- `issuer`: Principal address of debt issuer
- `face-value`: Face value of the debt instrument
- `interest-rate`: Annual interest rate in basis points
- `maturity-date`: Block height at which debt matures
- `credit-rating`: Credit quality rating (1-10 scale)

**Returns:** `(ok asset-id)` with new asset identifier

#### `mark-asset-default`
```clarity
(mark-asset-default (asset-id uint) (recovery-rate uint))
```
Marks an asset as defaulted and updates its value based on recovery rate.

**Parameters:**
- `asset-id`: Identifier of the defaulted asset
- `recovery-rate`: Expected recovery as basis points (0-10000)

**Returns:** `(ok true)` on success

### Investment Operations

#### `invest-in-tranche`
```clarity
(invest-in-tranche (tranche-type uint) (investment-amount uint))
```
Allows investors to add capital to a specific tranche.

**Parameters:**
- `tranche-type`: Tranche identifier (1=Senior, 2=Mezzanine, 3=Equity)
- `investment-amount`: Amount to invest

**Returns:** `(ok true)` on success

#### `claim-interest`
```clarity
(claim-interest (tranche-type uint))
```
Claims accrued interest for investor's position in specified tranche.

**Parameters:**
- `tranche-type`: Tranche identifier

**Returns:** `(ok interest-amount)` with claimed interest

#### `withdraw-investment`
```clarity
(withdraw-investment (tranche-type uint) (withdrawal-amount uint))
```
Withdraws principal from tranche after pool maturity.

**Parameters:**
- `tranche-type`: Tranche identifier
- `withdrawal-amount`: Amount to withdraw

**Returns:** `(ok withdrawal-amount)` on success

### Payment Distribution

#### `distribute-payments`
```clarity
(distribute-payments)
```
Executes waterfall payment distribution to all tranches based on available funds and priority levels.

**Returns:** `(ok true)` on success

### Administrative Functions

#### `add-authorized-manager`
```clarity
(add-authorized-manager (manager principal))
```
Grants administrative privileges to a new manager.

#### `remove-authorized-manager`
```clarity
(remove-authorized-manager (manager principal))
```
Revokes administrative privileges from a manager.

#### `close-pool`
```clarity
(close-pool)
```
Closes pool to new investments while maintaining existing operations.

#### `emergency-stop`
```clarity
(emergency-stop)
```
Emergency function to halt all pool operations.

## Read-Only Functions

### `get-pool-info`
Returns comprehensive pool information including status, value, and timing.

### `get-tranche-info`
```clarity
(get-tranche-info (tranche-type uint))
```
Returns detailed information for a specific tranche.

### `get-investor-position`
```clarity
(get-investor-position (investor principal) (tranche-type uint))
```
Returns investor's position details in specified tranche.

### `get-asset-info`
```clarity
(get-asset-info (asset-id uint))
```
Returns details for a specific underlying debt asset.

### `get-total-investor-balance`
```clarity
(get-total-investor-balance (investor principal))
```
Returns aggregate balance information across all tranches for an investor.

### `is-manager-authorized`
```clarity
(is-manager-authorized (manager principal))
```
Checks if a principal has manager authorization.

### `get-pool-utilization`
Returns utilization percentages for all tranches.

### `calculate-pool-yield`
Calculates overall pool yield based on asset-to-investment ratio.

### `get-time-to-maturity`
Returns remaining blocks until pool maturity.

### `calculate-investor-interest`
```clarity
(calculate-investor-interest (investor principal) (tranche-type uint))
```
Calculates accrued interest for a specific investor position.

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| 100 | ERR-OWNER-ONLY | Operation restricted to contract owner |
| 101 | ERR-UNAUTHORIZED-ACCESS | Caller lacks required permissions |
| 102 | ERR-INVALID-AMOUNT | Invalid amount parameter |
| 103 | ERR-INSUFFICIENT-BALANCE | Insufficient balance for operation |
| 104 | ERR-TRANCHE-NOT-FOUND | Specified tranche does not exist |
| 105 | ERR-POOL-CLOSED | Pool is closed to operations |
| 106 | ERR-INVALID-TRANCHE | Invalid tranche identifier |
| 107 | ERR-ALREADY-INITIALIZED | Pool already initialized |
| 108 | ERR-NOT-INITIALIZED | Pool not yet initialized |
| 109 | ERR-INVALID-MATURITY | Invalid maturity date |
| 110 | ERR-DISTRIBUTION-FAILED | Payment distribution failed |
| 111 | ERR-ASSET-NOT-FOUND | Asset identifier not found |
| 112 | ERR-INVALID-CREDIT-RATING | Credit rating outside valid range |
| 113 | ERR-INVALID-PRINCIPAL | Invalid principal address |
| 114 | ERR-INVALID-INTEREST-RATE | Interest rate outside valid range |

## Interest Calculation

Interest is calculated using simple interest formula:

```
Interest = (Principal × Rate × Time) / (10000 × 365)
```

Where:
- Principal: Invested amount
- Rate: Annual rate in basis points
- Time: Number of blocks elapsed
- 10000: Basis point divisor
- 365: Blocks per year normalization

## Waterfall Distribution Logic

Payments are distributed in strict priority order:

1. Senior tranche receives full interest due
2. Remaining funds go to mezzanine tranche interest
3. Remaining funds go to equity tranche interest
4. Any shortfall is absorbed by lower priority tranches

If available funds are insufficient to cover all obligations, higher priority tranches receive their full allocation first, and lower priority tranches receive proportionally reduced or zero payments.