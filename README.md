<div align="center">

# COBOLockchain

### The blockchain for ambitious mainframes.

<p>
<img src="https://img.shields.io/badge/COBOL-since%201959-0a3d91?style=flat-square" alt="COBOL since 1959">
<img src="https://img.shields.io/badge/SHA--256-hand%20rolled-success?style=flat-square" alt="SHA-256: hand rolled">
<img src="https://img.shields.io/badge/proof--of--work-0000-orange?style=flat-square" alt="Proof of work: 0000">
<img src="https://img.shields.io/badge/dependency-zero-informational?style=flat-square" alt="Dependencies: zero">
<img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="License: MIT">
</p>

**Fintech-grade trust, batch-job energy.**

</div>

---

A simple blockchain in COBOL — a port of [paoloo/blockchain](https://github.com/paoloo/blockchain)
(Clojure), which is itself a port of *"Learn Blockchains by Building One"*, with the
everything-uppercase, 80-column-card energy of
[pihedy/laravel-cobol](https://github.com/pihedy/laravel-cobol).

While other consensus mechanisms are still establishing their place in enterprise
environments, COBOL has been successfully processing critical financial transactions
**since 1959**.

|                    | A "modern" chain | COBOLockchain            |
| ------------------ | ---------------- | ------------------------ |
| Language age       | weeks            | **decades**              |
| Runs the banks     | aspirationally   | **already does**         |
| Uppercase keywords | optional         | **mandatory, and proud** |
| Dependencies       | 47 crates        | **zero**                 |
| Y2K compliance     | untested         | **survived one**         |

## Features

- Genesis block — `proof = 100`, `previous_hash = 1`, like the Founders Intended
- Transaction pool, cleared on mine
- Proof-of-work: find `P` such that `SHA256(last_proof || P)` starts with `0000`
- **SHA-256 implemented in pure COBOL** — no libc, no system calls; the mainframe
  trusts nobody
- Full-chain validation: re-hash every block, verify the hash linkage
  (`hash(n) == previous_hash(n+1)`) and re-verify every block's proof
- Persistence: one line-sequential record per block, as God and the punch card intended
- Balance inquiry across the whole ledger, pending transactions included
- Consensus: resolve conflicts against a neighbouring node's chain file and keep the
  longer chain — the entire consensus protocol of the original paper, un-gold-plated
- HTTP JSON API in serve mode: `/chain`, `/mine`, `/transactions/new`, `/validate`,
  `/balance/<name>` — sockets parsed by hand, REST interpreted generously

## Getting started

Requires [GnuCOBOL](https://gnucobol.sourceforge.io/) 3.x.

```bash
# macOS
brew install gnucobol

# Debian / Ubuntu
sudo apt install gnucobol
```

Build and run:

```bash
cobc -x -free -O2 BLOCKCHAIN.cbl -o blockchain
./blockchain                # stores the chain in ./BLOCKCHAIN.DAT
./blockchain MYLEDGER.DAT   # or any path you like
```

## Usage

An interactive menu:

```text
  ==================================================
  COBOL CHAIN -- NODE MAINFRAME-NODE-0001
  01 BLOCK(S), 00 PENDING TX
  ==================================================
   1) CHAIN     PRINT THE BLOCKCHAIN
   2) NEW TX    ADD A TRANSACTION
   3) MINE      PROOF OF WORK + NEW BLOCK
   4) VALIDATE  CHECK CHAIN INTEGRITY
   5) BALANCE   ACCOUNT BALANCE
   6) RESOLVE   CONSENSUS WITH A NEIGHBOUR NODE
   Q) QUIT      SAVE AND EXIT
  CHOICE       :
```

A productive day on the chain:

```text
Choice: 2            add a transaction
  SENDER    : alice
  RECIPIENT : bob
  AMOUNT    : 5
  TRANSACTION WILL BE ADDED TO BLOCK 0002

Choice: 3            mine
  NEW BLOCK FORGED
    INDEX      : 0002
    PROOF      : 000083705
    PREV HASH  : 2E066046DCF5E54F0A9A3E706A9BCF67C71893C12D20D9DD845DC3A33370059C
    HASH       : 8709503A70BA2E53FB56B244E5199A5602E5F197DE34A8B501395556C4A632C7
    TXS        : 01
    REWARD     : 1 COIN -> MAINFRAME-NODE-0001

Choice: 4            validate
  CHAIN IS VALID (02 BLOCKS)

Choice: 5            balance
  ACCOUNT   : bob
  BALANCE OF bob : +000000005 COINS
```

Consensus between two nodes is file-based, because shared disk *is* the network:

```bash
./blockchain NODE1.DAT   # mine a couple of blocks here...
./blockchain NODE2.DAT   # ...and more blocks over there

# in NODE1's session: option 6, enter NODE2.DAT
  CHAIN WAS REPLACED (03 BLOCKS FROM NEIGHBOUR)
```

Tamper with a byte in the ledger file and option 4 reports:

```text
  CHAIN IS INVALID AT BLOCK 0002
```

## HTTP endpoint

For operators who insist on clicking things: pass `serve` and the node opens a
tiny HTTP/1.0 JSON API, hand-rolled on libc sockets — no web framework was
harmed (none would survive this anyway).

```bash
./blockchain MYLEDGER.DAT serve        # default port 8090
./blockchain MYLEDGER.DAT serve 3000   # or your own port
```

```bash
# the whole chain
curl http://127.0.0.1:8090/chain

# add a transaction (form-encoded body)
curl -X POST -d "sender=alice&recipient=bob&amount=5" \
     http://127.0.0.1:8090/transactions/new

# proof-of-work, forge a block
curl http://127.0.0.1:8090/mine

# chain integrity verdict
curl http://127.0.0.1:8090/validate

# account balance
curl http://127.0.0.1:8090/balance/bob
```

## Proof it works

Server node with the HTTP endpoint listening, forging blocks as the curls
arrive (note `NEW BLOCK FORGED` and the reward line):

![server side](docs/server-side.png)

The curl side: `/chain` shows three linked blocks, `/transactions/new`,
`/balance/bob` and `/validate` all live:

![curl side](docs/curl-side.png)

## Implementation notes

- One block record is a fixed 875-byte line: index, timestamp, proof,
  previous hash, up to 8 transactions (sender 40, recipient 40, amount 9),
  transaction count, block hash, and a `~` sentinel byte (GnuCOBOL's
  line-sequential writer trims trailing spaces; the sentinel keeps the hash
  field intact).
- Capacity: 50 blocks × 8 transactions. It is 1959 somewhere; be grateful.
- All SHA-256 temporaries are unsigned `COMP-5`. The `B-AND` / `B-OR` / `B-XOR`
  operators misbehave on signed operands with the high bit set — a lesson
  purchased with several hours of debugging.
- Rotations are `(x >> n) OR (x << (32 - n))` via `B-SHIFT-L` / `B-SHIFT-R`
  (GnuCOBOL's `mf` aliases; a plain `B-ROTATE` is reserved but not implemented).
- Validates strictly: the recomputed hash of every block must match its stored
  hash, every `previous_hash` must match the real hash of its predecessor, and
  every adjacent proof pair must satisfy the `0000` work requirement.

## Tests

```bash
./test.sh
```

Covers SHA-256 test vectors (`abc`, the empty string, a 128-byte two-block
message), genesis integrity, mining, tamper detection at multiple offsets,
balances, and consensus. Exits non-zero on the first failure.

## Project layout

```text
BLOCKCHAIN.cbl            the entire chain, one file, as tradition demands
test.sh                   end-to-end test suite (30 assertions)
.github/workflows/test.yml  CI: builds with GnuCOBOL on Ubuntu + macOS
```

## Continuous integration

GitHub Actions builds with GnuCOBOL on Ubuntu and runs `./test.sh` on every push
and pull request — see `.github/workflows/test.yml`.

## License

MIT
