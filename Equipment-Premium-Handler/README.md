# Decentralized Mining Equipment Insurance Platform

## Overview

This smart contract implements a blockchain-based insurance system for mining equipment on the Stacks blockchain. The platform enables automated policy creation, premium collection, claim submission, and payout processing with transparent verification and instant settlement mechanisms.

## Features

- Automated policy creation and management
- Risk-based premium calculation
- Decentralized claim submission and processing
- Authorized assessor system for claim evaluation
- Transparent fund management
- Multi-policy support per policyholder

## Contract Architecture

### Core Components

**Policy Management**
- Create insurance policies with customizable coverage amounts
- Support for three risk tiers: low, medium, and high
- Automatic premium calculation based on coverage, risk, and duration
- Policy lifecycle tracking (active, expired, cancelled)

**Claim Processing**
- Damage claim submission with incident documentation
- Multi-stage claim workflow (pending, approved, rejected, paid)
- Authorized assessor review system
- Automated payout execution

**Premium System**
- Initial premium payment on policy creation
- Recurring monthly premium payments
- Grace period for overdue premiums
- Minimum premium threshold enforcement

## Risk Tiers

The contract supports three equipment risk classifications:

- **Low Risk (tier 1)**: 1x base premium multiplier
- **Medium Risk (tier 2)**: 2x base premium multiplier
- **High Risk (tier 3)**: 3x base premium multiplier

## Premium Calculation

Premium amounts are calculated using the formula:

```
base_rate = coverage_amount / 100
risk_multiplier = 1 (low) | 2 (medium) | 3 (high)
time_factor = coverage_duration_blocks / 2100
premium = base_rate * risk_multiplier * time_factor
```

## Public Functions

### Policy Management

**initiate-policy**
```clarity
(initiate-policy 
  (desired-coverage-amount uint)
  (equipment-risk-classification uint)
  (coverage-duration-blocks uint)
  (mining-site-location (string-ascii 100))
  (equipment-total-value uint))
```
Creates a new insurance policy with specified parameters. Requires initial premium payment.

**submit-premium-payment**
```clarity
(submit-premium-payment (policy-identifier uint))
```
Processes recurring monthly premium payment for an active policy.

**terminate-policy**
```clarity
(terminate-policy (policy-identifier uint))
```
Cancels an active insurance policy. Only callable by the policyholder.

### Claim Management

**file-damage-claim**
```clarity
(file-damage-claim
  (policy-identifier uint)
  (requested-claim-amount uint)
  (incident-details (string-ascii 500))
  (incident-block-height uint))
```
Submits a new damage claim for insured equipment. Requires active policy with current premiums.

**evaluate-claim**
```clarity
(evaluate-claim
  (claim-identifier uint)
  (approval-decision bool)
  (authorized-payout-amount uint))
```
Evaluates a pending claim and approves or rejects it. Only callable by authorized assessors.

### Administrative Functions

**authorize-assessor**
```clarity
(authorize-assessor (new-assessor-address principal))
```
Grants claim evaluation privileges to a new assessor. Administrator only.

**extract-contract-funds**
```clarity
(extract-contract-funds (withdrawal-amount uint))
```
Withdraws surplus funds from the insurance pool. Administrator only.

**adjust-minimum-premium**
```clarity
(adjust-minimum-premium (updated-minimum-amount uint))
```
Modifies the minimum premium threshold. Administrator only.

## Read-Only Functions

**fetch-policy-data**
```clarity
(fetch-policy-data (policy-identifier uint))
```
Retrieves complete policy information.

**fetch-claim-data**
```clarity
(fetch-claim-data (claim-identifier uint))
```
Retrieves complete claim information.

**fetch-holder-policies**
```clarity
(fetch-holder-policies (holder-principal principal))
```
Returns all policy identifiers owned by a specific address.

**verify-assessor-authorization**
```clarity
(verify-assessor-authorization (assessor-principal principal))
```
Checks if an address is an authorized claim assessor.

**fetch-fund-balance**
```clarity
(fetch-fund-balance)
```
Returns the current insurance fund balance.

**validate-policy-standing**
```clarity
(validate-policy-standing (policy-identifier uint))
```
Verifies if a policy is active and premiums are current.

**estimate-premium-cost**
```clarity
(estimate-premium-cost
  (coverage-value uint)
  (risk-classification uint)
  (coverage-duration-blocks uint))
```
Calculates estimated premium for specified coverage parameters.

## Error Codes

### Access Control
- `ERR-ADMINISTRATOR-ONLY (u100)`: Operation requires administrator privileges
- `ERR-UNAUTHORIZED-ACCESS (u110)`: Caller lacks required permissions

### Policy Operations
- `ERR-POLICY-NOT-FOUND (u101)`: Policy identifier does not exist
- `ERR-POLICY-ALREADY-EXISTS (u102)`: Policy already exists for identifier
- `ERR-POLICY-EXPIRED (u104)`: Policy coverage period has ended
- `ERR-POLICY-NOT-ACTIVE (u105)`: Policy is not in active status

### Financial Operations
- `ERR-INSUFFICIENT-BALANCE (u103)`: Insufficient funds for operation
- `ERR-INVALID-AMOUNT (u109)`: Amount parameter is invalid
- `ERR-PREMIUM-PAYMENT-OVERDUE (u108)`: Premium payments are not current

### Claim Processing
- `ERR-CLAIM-ALREADY-PROCESSED (u106)`: Claim has already been evaluated
- `ERR-INVALID-CLAIM-DATA (u107)`: Claim data is invalid or inconsistent

### Input Validation
- `ERR-INVALID-INPUT-DATA (u111)`: Input parameters are malformed

## Usage Examples

### Creating a Policy

```clarity
(contract-call? .insurance-contract initiate-policy
  u100000000  ;; 100 STX coverage
  u2          ;; Medium risk tier
  u43200      ;; ~30 days duration
  "Mine Site Alpha, Section 7"
  u120000000) ;; 120 STX equipment value
```

### Filing a Claim

```clarity
(contract-call? .insurance-contract file-damage-claim
  u1  ;; Policy ID
  u50000000  ;; 50 STX claim amount
  "Equipment damaged due to power surge during operation"
  u12345)  ;; Block height of incident
```

### Evaluating a Claim (as assessor)

```clarity
(contract-call? .insurance-contract evaluate-claim
  u1     ;; Claim ID
  true   ;; Approve claim
  u45000000)  ;; Approved payout: 45 STX
```

## Security Considerations

- All financial operations use STX transfers with error handling
- Policy and claim validation prevents unauthorized access
- Assessor authorization prevents claim manipulation
- Premium payment verification ensures policy validity
- Grace period prevents immediate policy cancellation for late payments
- Administrator functions restricted to contract deployer

## Time Constants

- Blocks per month: 4320 (approximately 30 days)
- Premium grace period: 1440 blocks (approximately 10 days)