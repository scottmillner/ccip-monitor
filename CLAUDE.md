# CCIP Monitor

Cross-chain message monitoring service built on Chainlink CCIP. Monitors messages sent from Ethereum Sepolia to Avalanche Fuji.

## Project Structure

- `contracts/` — Foundry project with Sender.sol (source chain) and Receiver.sol (destination chain)
- `monitor/` — Rust backend service that tracks message lifecycle end-to-end

## Tech Stack

| Layer | Choice |
|---|---|
| Smart contracts | Solidity + Foundry |
| Backend service | Rust |
| Source chain | Ethereum Sepolia (selector: `16015286601757825753`) |
| Destination chain | Avalanche Fuji (selector: `14767482510784806043`) |

## Build Commands

```bash
# Contracts
cd contracts && forge build
cd contracts && forge test

# Rust monitor
cd monitor && cargo build
cd monitor && cargo test
```

## CCIP Architecture

### Onchain Components

- **Router** — entry point on every chain. Sender calls `ccipSend()`, Router delivers to Receiver on destination.
- **OnRamp** — source chain. Validates, handles fees, emits `CCIPMessageSent` with `messageId`.
- **OffRamp** — destination chain. Verifies Merkle proofs, delivers message, emits `ExecutionStateChanged`.
- **Fee Quoter** — computes fees via `Router.getFee()`.
- **Commit DON** — offchain oracle network that commits Merkle roots to OffRamp.
- **RMN (Risk Management Network)** — independent verification layer. Can curse a lane to halt transactions.
- **Executing DON** — triggers execution on destination after Commit DON + RMN approval.

### Message Lifecycle

1. Sender calls `Router.getFee()` then `Router.ccipSend()`
2. OnRamp validates, emits `CCIPMessageSent`
3. Commit DON commits Merkle root to OffRamp on destination
4. RMN blesses the commitment
5. Executing DON submits execute report with Merkle proofs
6. OffRamp delivers message to Receiver, emits `ExecutionStateChanged`

### ExecutionState Values

- `0` = UNTOUCHED
- `1` = IN_PROGRESS
- `2` = SUCCESS
- `3` = FAILURE

## Database Schema (PostgreSQL)

State persisted to Postgres with write-ahead pattern. On crash: query checkpoints for last block, resume.

```sql
-- messages: one row per cross-chain message, updated as state progresses
CREATE TABLE messages (
    message_id    BYTEA        PRIMARY KEY,  -- 32 bytes, from OnRamp
    source_chain  BIGINT       NOT NULL,     -- chain selector
    dest_chain    BIGINT       NOT NULL,     -- chain selector
    sender        BYTEA        NOT NULL,     -- 20 bytes
    receiver      BYTEA        NOT NULL,     -- 20 bytes
    data          BYTEA,
    state         SMALLINT     NOT NULL DEFAULT 0,  -- 0=Untouched,1=InProgress,2=Success,3=Failure
    retry_count   INTEGER      NOT NULL DEFAULT 0,
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ  NOT NULL DEFAULT now()
);
CREATE INDEX idx_messages_state ON messages (state);
CREATE INDEX idx_messages_state_updated ON messages (state, updated_at);

-- checkpoints: last processed block per chain
CREATE TABLE checkpoints (
    chain_selector  BIGINT       PRIMARY KEY,
    last_block      BIGINT       NOT NULL,
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT now()
);
```

## Core Rust Types

```rust
enum ExecutionState {
    Untouched,   // 0
    InProgress,  // 1
    Success,     // 2
    Failure,     // 3
}

struct CcipMessage {
    message_id: [u8; 32],
    source_chain: u64,       // chain selector, not chain ID
    dest_chain: u64,
    sender: Address,
    receiver: Address,
    data: Vec<u8>,
    state: ExecutionState,
    retry_count: u32,
    // created_at and updated_at managed by Postgres
}
```

## Design Principles

- **Idempotency** — processing the same event twice must be safe (messageId as key)
- **Event sourcing** — state derived from event log, not mutated in place
- **Circuit breaker** — fail fast on degraded RPCs
- **Dead letter queue** — failed messages after max retries go for manual intervention

## Reference Docs

- CCIP Architecture: https://docs.chain.link/ccip/concepts/architecture/onchain/evm/overview
- CCIP Components: https://docs.chain.link/ccip/concepts/architecture/onchain/evm/components
- CCIP Testnet Directory: https://docs.chain.link/ccip/directory/testnet
- CCIP Getting Started: https://docs.chain.link/ccip/getting-started/evm

## Conventions

- Rust: use Result types, proper error handling, no `unwrap()` in production paths
- Chain selectors are u64, not chain IDs
- Always refer to official Chainlink docs, don't assume
