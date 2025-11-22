# Blueprint-Royalty-Manager
# Blueprint Royalty Manager

A Clarity smart contract for managing intellectual property (IP) rights and royalty payments for manufacturing blueprints on the Stacks blockchain.

## Overview

The Blueprint Royalty Manager enables designers to tokenize their blueprint designs as NFTs and earn royalties when manufacturers produce goods using their designs. The system provides a transparent, trustless mechanism for IP licensing and royalty distribution.

### Key Features

- **NFT-based IP Ownership**: Each blueprint is represented as a unique NFT, proving ownership
- **Flexible Licensing**: Blueprint owners can grant and revoke manufacturing licenses
- **Automated Royalty Collection**: Manufacturers report production and pay royalties in a single transaction
- **On-demand Payouts**: IP owners can claim accumulated royalties at any time
- **Adjustable Fees**: Royalty rates can be updated by the blueprint owner

## Architecture

```
┌─────────────────┐      ┌──────────────────────┐      ┌─────────────────┐
│    Designer     │      │  Blueprint Royalty   │      │  Manufacturer   │
│   (IP Owner)    │      │       Manager        │      │                 │
├─────────────────┤      ├──────────────────────┤      ├─────────────────┤
│ Register BP     │─────▶│ Mint NFT + Metadata  │      │                 │
│ Grant License   │─────▶│ Track Licenses       │◀─────│ Check License   │
│ Revoke License  │─────▶│ Remove License       │      │                 │
│ Update Fee      │─────▶│ Update Metadata      │      │                 │
│ Claim Royalties │◀─────│ Transfer STX         │◀─────│ Pay Royalties   │
└─────────────────┘      └──────────────────────┘      └─────────────────┘
```

## Getting Started

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v0.31.1 or compatible
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for deployment)

### Installation

1. Clone the repository:
```bash
git clone <repository-url>
cd blueprint-royalty-manager
```

2. Verify the contract:
```bash
clarinet check
```

3. Run tests:
```bash
clarinet test
```

### Deployment

Deploy to testnet:
```bash
clarinet deploy --testnet
```

## Usage

### For Designers (IP Owners)

#### Register a Blueprint

Create a new blueprint and mint the ownership NFT:

```clarity
(contract-call? .blueprint-royalty-manager register-blueprint
  "Industrial Gear Design"
  u"ipfs://QmYourBlueprintHash..."
  u1000000) ;; 1 STX per unit royalty
```

**Parameters:**
- `name`: Blueprint name (max 64 ASCII characters)
- `uri`: Link to blueprint data, e.g., IPFS hash (max 256 UTF-8 characters)
- `royalty-per-unit-stx`: Royalty fee in micro-STX (1 STX = 1,000,000 micro-STX)

#### Grant a License

Allow a manufacturer to use your blueprint:

```clarity
(contract-call? .blueprint-royalty-manager grant-license
  u1  ;; blueprint-id
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7) ;; manufacturer address
```

#### Revoke a License

Remove manufacturing rights from a licensee:

```clarity
(contract-call? .blueprint-royalty-manager revoke-license
  u1  ;; blueprint-id
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7) ;; manufacturer address
```

#### Update Royalty Fee

Change the per-unit royalty rate:

```clarity
(contract-call? .blueprint-royalty-manager update-royalty-fee
  u1        ;; blueprint-id
  u2000000) ;; new fee: 2 STX per unit
```

#### Claim Royalties

Withdraw accumulated royalty payments:

```clarity
(contract-call? .blueprint-royalty-manager claim-royalties u1)
```

### For Manufacturers

#### Report Production and Pay Royalties

Report units produced and pay the corresponding royalties:

```clarity
(contract-call? .blueprint-royalty-manager report-production-and-pay-royalties
  u1    ;; blueprint-id
  u100) ;; units produced
```

> **Note**: Ensure you have sufficient STX balance. The transaction will transfer `units × royalty-per-unit` to the contract.

### Read-Only Queries

#### Get Blueprint Information

```clarity
(contract-call? .blueprint-royalty-manager get-blueprint-info u1)
;; Returns: (some { name: "...", uri: u"...", royalty-per-unit-stx: u... })
```

#### Check License Status

```clarity
(contract-call? .blueprint-royalty-manager is-licensed u1 'SP2J6...)
;; Returns: true or false
```

#### Check Unclaimed Royalties

```clarity
(contract-call? .blueprint-royalty-manager get-unclaimed-royalties u1)
;; Returns: uint (amount in micro-STX)
```

#### Check Blueprint Ownership

```clarity
(contract-call? .blueprint-royalty-manager is-blueprint-owner u1 'SP2J6...)
;; Returns: true or false
```

#### Get Latest Blueprint ID

```clarity
(contract-call? .blueprint-royalty-manager get-last-blueprint-id)
;; Returns: uint
```

## Data Structures

### Blueprint Metadata

```clarity
{
  name: (string-ascii 64),
  uri: (string-utf8 256),
  royalty-per-unit-stx: uint
}
```

### License Key

```clarity
{ blueprint-id: uint, manufacturer: principal }
```

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u500 | `ERR_UNAUTHORIZED` | Caller lacks required permissions |
| u501 | `ERR_BLUEPRINT_NOT_FOUND` | Blueprint ID does not exist |
| u502 | `ERR_LICENSE_ALREADY_EXISTS` | Manufacturer already has a license |
| u503 | `ERR_NOT_LICENSED` | Manufacturer lacks a valid license |
| u504 | `ERR_INSUFFICIENT_ROYALTY_PAYMENT` | Payment amount is insufficient |
| u505 | `ERR_NO_ROYALTIES_TO_CLAIM` | No royalties available to withdraw |
| u506 | `ERR_INVALID_ROYALTY_FEE` | Royalty fee must be greater than zero |
| u507 | `ERR_ZERO_PRODUCTION_UNITS` | Production units must be greater than zero |
| u508 | `ERR_NOT_OWNER` | Caller is not the blueprint owner |
| u509 | `ERR_TRANSFER_FAILED` | STX transfer operation failed |

## Events

The contract emits print events for key actions:

### Royalty Payment Received
```clarity
{ 
  type: "royalty-event", 
  event: "payment-received", 
  blueprint-id: uint, 
  manufacturer: principal, 
  units: uint,
  amount: uint 
}
```

### Royalties Claimed
```clarity
{ 
  type: "royalty-event", 
  event: "royalties-claimed", 
  blueprint-id: uint, 
  owner: principal, 
  amount: uint 
}
```

### Royalty Fee Updated
```clarity
{
  type: "royalty-event",
  event: "royalty-fee-updated",
  blueprint-id: uint,
  new-fee: uint
}
```

## Security Considerations

- **Checks-Effects-Interactions Pattern**: State changes occur before external calls to prevent reentrancy
- **Owner Verification**: All sensitive operations verify NFT ownership
- **Input Validation**: Zero-value inputs are rejected for royalty fees and production units
- **License Verification**: Production reports require valid, active licenses

## Testing

Run the test suite:

```bash
clarinet test
```

Example test scenarios to cover:
- Blueprint registration and NFT minting
- License granting and revocation
- Production reporting with correct royalty calculation
- Royalty claiming by owner
- Unauthorized access attempts
- Edge cases (zero values, non-existent blueprints)

## License

MIT License - see [LICENSE](LICENSE) for details.

## Contributing

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## Support

For questions and support, please open an issue in the GitHub repository.