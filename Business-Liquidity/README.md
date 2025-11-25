# Invoice Marketplace Smart Contract

## Overview

A decentralized invoice factoring platform built on the Stacks blockchain that enables businesses to receive immediate payment for outstanding invoices by selling them at a discount to investors. The platform facilitates competitive bidding, tracks participant creditworthiness, and automates payment settlements.

## Core Functionality

### How It Works

1. **Invoice Creation**: Sellers list invoices with face value, discount rate, and due date
2. **Funding**: Investors purchase invoices at a discount, providing immediate capital to sellers
3. **Settlement**: Debtors pay the full invoice value to investors at maturity
4. **Reputation**: The system tracks payment history and updates user reputation scores

## Key Features

### Invoice Management

- Create invoices with customizable discount rates (up to 20%)
- Automatic calculation of advance amounts after discount
- Invoice state tracking (pending, funded, settled, defaulted, cancelled)
- Support for metadata URLs (HTTPS or IPFS)

### Competitive Bidding System

- Investors can place competitive bids with custom discount rates
- Sellers can review and accept the most favorable bids
- Time-bound bid expiration
- Automatic fund transfer upon bid acceptance

### Reputation System

- Tracks total invoices issued and purchased per user
- Records successful payments and defaults
- Dynamic reputation scoring (0-100 scale)
- Reputation increases by 5 points for successful payments
- Reputation decreases by 10 points for defaults
- Verified user status through authorized verifiers

### Platform Economics

- Platform fee: 2.5% (250 basis points) on all transactions
- Maximum discount rate: 20% (2000 basis points)
- Fee collection and withdrawal by admin
- Volume and statistics tracking

## Contract Functions

### Read-Only Functions

**get-invoice** (id: uint)
- Retrieves invoice details by ID

**get-user** (address: principal)
- Retrieves user profile with reputation and transaction history

**get-bid** (invoice-id: uint, bidder: principal)
- Retrieves specific bid information

**calculate-advance** (face-value: uint, discount-bps: uint)
- Calculates the advance amount after applying discount

**calculate-fee** (amount: uint)
- Calculates platform fee for a given amount

**get-stats**
- Returns platform statistics (total invoices, fee balance, volume, pause status)

**is-overdue** (id: uint)
- Checks if an invoice has passed its due date

**is-verifier** (address: principal)
- Checks if an address is an authorized verifier

### Public Functions

#### Invoice Operations

**create-invoice** (debtor, face-value, discount-bps, due-block, metadata-url)
- Creates a new invoice listing
- Validates all input parameters
- Initializes invoice in pending state

**fund-invoice** (id: uint)
- Investor purchases an invoice at listed terms
- Transfers advance amount minus fee to seller
- Updates invoice state to funded

**pay-invoice** (id: uint)
- Debtor or seller pays full face value to investor
- Updates invoice state to settled
- Increases reputation for both parties

**cancel-invoice** (id: uint)
- Seller cancels an unfunded invoice
- Only available for pending invoices

**default-invoice** (id: uint)
- Marks overdue invoice as defaulted
- Callable by investor or admin
- Decreases seller's reputation

#### Bidding Operations

**place-bid** (id, discount-bps, expires-at)
- Investor submits competitive bid
- Must offer valid discount rate
- Bid must expire after current block

**accept-bid** (id, bidder)
- Seller accepts a specific bid
- Executes fund transfer
- Updates invoice to funded state

#### Administrative Functions

**verify-user** (address: principal)
- Admin or authorized verifier marks user as verified

**add-verifier** (address: principal)
- Admin authorizes new identity verifier

**remove-verifier** (address: principal)
- Admin removes verifier authorization

**pause**
- Admin activates emergency pause
- Prevents new transactions

**resume**
- Admin resumes normal operations

**withdraw-fees** (amount: uint)
- Admin withdraws accumulated platform fees

## Security Features

### Input Validation

- Principal address validation (prevents burn address and admin self-transactions)
- Amount validation (must be positive)
- Discount rate validation (0-20% range)
- Due date validation (must be future block)
- Metadata URL validation (HTTPS or IPFS only)

### State Management

- Strict state transition controls
- Prevention of double-funding
- Overdue invoice detection
- Self-transaction prevention

### Access Controls

- Role-based permissions (admin, verifier, seller, investor)
- Function-specific authorization checks
- Emergency pause mechanism

### Error Handling

Comprehensive error codes:
- ERR-UNAUTHORIZED (u401): Access denied
- ERR-NOT-FOUND (u404): Resource not found
- ERR-ALREADY-EXISTS (u409): Duplicate resource
- ERR-INVALID-AMOUNT (u400): Invalid amount
- ERR-INVALID-DISCOUNT (u402): Invalid discount rate
- ERR-ALREADY-FUNDED (u410): Invoice already funded
- ERR-NOT-FUNDED (u411): Invoice not yet funded
- ERR-EXPIRED (u412): Resource expired
- ERR-INSUFFICIENT-BALANCE (u413): Insufficient balance
- ERR-ALREADY-PAID (u414): Invoice already paid
- ERR-INVALID-STATE (u415): Invalid state transition
- ERR-FORBIDDEN (u403): Operation forbidden
- ERR-INVALID-DUE-DATE (u416): Invalid due date
- ERR-SELF-TRANSACTION (u417): Self-transaction attempted
- ERR-INVALID-PRINCIPAL (u418): Invalid principal address
- ERR-INVALID-METADATA (u419): Invalid metadata format

## Data Structures

### Invoice Record
```
{
  seller: principal,
  debtor: principal,
  face-value: uint,
  discount-bps: uint,
  advance-amount: uint,
  due-block: uint,
  created-at: uint,
  state: uint,
  buyer: (optional principal),
  funded-at: (optional uint),
  paid-at: (optional uint),
  metadata-url: (string-utf8 256)
}
```

### User Profile
```
{
  total-issued: uint,
  total-purchased: uint,
  successful-payments: uint,
  defaults: uint,
  reputation-score: uint,
  verified: bool
}
```

### Bid Record
```
{
  discount-bps: uint,
  offer-amount: uint,
  expires-at: uint,
  active: bool
}
```

## Usage Examples

### Creating an Invoice
```clarity
(contract-call? .invoice-marketplace create-invoice 
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7  ;; debtor
  u100000000                                      ;; 100 STX face value
  u1000                                           ;; 10% discount
  u1000                                           ;; due at block 1000
  u"https://example.com/invoice.pdf"             ;; metadata
)
```

### Funding an Invoice
```clarity
(contract-call? .invoice-marketplace fund-invoice u1)
```

### Placing a Bid
```clarity
(contract-call? .invoice-marketplace place-bid
  u1      ;; invoice ID
  u800    ;; 8% discount
  u500    ;; expires at block 500
)
```

### Accepting a Bid
```clarity
(contract-call? .invoice-marketplace accept-bid
  u1                                              ;; invoice ID
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7    ;; bidder address
)
```

## Platform Statistics

The contract maintains:
- Total number of invoices created
- Accumulated platform fees
- Total transaction volume
- Pause status

## Reputation System Details

**Initial Score**: New users start with a reputation score of 50

**Score Adjustments**:
- Successful payment: +5 points (capped at 100)
- Default: -10 points (minimum 0)

**Benefits of High Reputation**:
- Builds trust with potential investors
- Demonstrates payment reliability
- Can be used by external systems for risk assessment

## Administrative Controls

The contract deployer (admin) has special privileges:
- Pause/resume platform operations
- Add/remove identity verifiers
- Mark invoices as defaulted
- Withdraw accumulated fees