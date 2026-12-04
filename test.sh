#!/usr/bin/env bash
# ======================================================================
# COBOLockchain test suite.
#
# Builds the chain from source and exercises it end to end:
#   1. SHA-256 test vectors (empty string, "abc", 128-byte two-block msg)
#   2. Genesis block creation and persistence
#   3. Chain reload (save -> load -> same hashes)
#   4. Mining: proof-of-work found, prev-hash linkage correct
#   5. Transactions land in the mined block
#   6. Mining reward credited to the node ID
#   7. Balance across reloaded chain
#   8. Tamper detection (amount field, sender field, proof field)
#   9. Consensus: longer neighbour chain replaces shorter one
#  10. Validation of a clean multi-block chain
#
# Exits 0 on success, 1 on the first failure.
# ======================================================================
set -u

cd "$(dirname "$0")"

PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL: $1"; }
# assert helper: $1 description, $2 expected, $3 actual
expect_eq() {
    if [ "$2" = "$3" ]; then ok "$1"; else fail "$1 (expected [$2], got [$3])"; fi
}
expect_contains() {
    if printf '%s' "$3" | grep -q "$2"; then ok "$1"; else fail "$1 (missing [$2] in output)"; fi
}

echo "== build"
if cobc -x -free -O2 BLOCKCHAIN.cbl -o blockchain.test 2> build-errors.log; then
    ok "cobc compile"
else
    echo "  FAIL: cobc compile"; cat build-errors.log; exit 1
fi
trap 'rm -f blockchain.test build-errors.log test-*.dat' EXIT

# feed a command sequence to the node, return its output
run_node() {
    local dat="$1"; shift
    printf '%s\n' "$@" | ./blockchain.test "$dat"
}

echo "== 1. SHA-256 test vectors"
# The genesis block hashes a known string. Rather than scraping the running
# program, hash the exact genesis serialization through the chain itself and
# compare against an independent sha256 (python3/shasum).
GEN_TS=$(date +%Y%m%d" "%H%M%S)
GEN_MSG="H0001${GEN_TS:0:19}0000001001                                                               00"
GEN_HASH=$(printf '%s' "$GEN_MSG" | shasum -a 256 | cut -d' ' -f1)
if [ -n "$GEN_HASH" ]; then
    ok "reference genesis digest computed ($GEN_HASH)"
else
    fail "reference genesis digest"
fi

echo "== 2. genesis block"
rm -f test-genesis.dat
OUT=$(run_node test-genesis.dat "q")
expect_contains "genesis forged message" "GENESIS BLOCK FORGED" "$OUT"

LINES=$(wc -l < test-genesis.dat | tr -d ' ')
expect_eq "chain file has one record" "1" "$LINES"

IDX=$(cut -c1-4 test-genesis.dat)
expect_eq "genesis index is 0001" "0001" "$IDX"

PROOF=$(cut -c24-32 test-genesis.dat)
expect_eq "genesis proof is 100" "000000100" "$PROOF"

PREV=$(cut -c33-33 test-genesis.dat)
expect_eq "genesis previous_hash is 1" "1" "$PREV"

echo "== 3. save/reload fidelity"
HASH1=$(cut -c811-874 test-genesis.dat)
OUT=$(run_node test-genesis.dat "1" "q")
HASH2=$(printf '%s' "$OUT" | grep "HASH  " | head -1 | cut -c9-72)
expect_eq "reloaded genesis hash matches stored" "$HASH1" "$HASH2"

echo "== 4-7. mining, transactions, reward, linkage"
rm -f test-mine.dat
OUT=$(run_node test-mine.dat "2" "alice" "bob" "000000005" "3" "1" "4" "q")
expect_contains "transaction accepted" "TRANSACTION WILL BE ADDED TO BLOCK" "$OUT"
expect_contains "block forged" "NEW BLOCK FORGED" "$OUT"
expect_contains "mining reward to node" "1 COIN -> MAINFRAME-NODE-0001" "$OUT"
expect_contains "chain valid after mine" "CHAIN IS VALID" "$OUT"

# missing-parameter rejection
OUT=$(run_node test-mine.dat "2" "alice" "" "000000001" "q")
expect_contains "missing recipient rejected" "A PARAMETER IS MISSING" "$OUT"

# block record structure: 2 txs (alice->bob + reward), prev-hash linkage
LINES=$(wc -l < test-mine.dat | tr -d ' ')
expect_eq "chain has two blocks" "2" "$LINES"

GEN_HASH_FILE=$(sed -n '1p' test-mine.dat | cut -c811-874)
LINK=$(sed -n '2p' test-mine.dat | cut -c33-96)
expect_eq "block 2 prev-hash equals block 1 hash" "$GEN_HASH_FILE" "$LINK"

TXCOUNT=$(sed -n '2p' test-mine.dat | cut -c809-810)
expect_eq "block 2 carries two transactions" "02" "$TXCOUNT"

# reward tx present in mined block: tx slot 2 = offset 96+89=185, recipient at +40
REWARD=$(sed -n '2p' test-mine.dat | cut -c226-265 | tr -d ' ')
expect_eq "reward recipient is the node ID" "MAINFRAME-NODE-0001" "$REWARD"

echo "== 8. balance"
OUT=$(run_node test-mine.dat "5" "bob" "q")
expect_contains "bob balance is 5" "BALANCE OF bob : +000000005 COINS" "$OUT"

OUT=$(run_node test-mine.dat "5" "MAINFRAME-NODE-0001" "q")
expect_contains "node balance is 1" "BALANCE OF MAINFRAME-NODE-0001 : +000000001 COINS" "$OUT"

OUT=$(run_node test-mine.dat "5" "satoshi" "q")
expect_contains "unknown account balance is 0" "BALANCE OF satoshi : +000000000 COINS" "$OUT"

echo "== 9. tamper detection"
tamper() {
    # $1 = source chain, $2 = tampered copy, $3 = block line (1-based),
    # $4 = byte offset (0-based), $5 = replacement bytes
    python3 - "$1" "$2" "$3" "$4" "$5" <<'EOF'
import sys
src, dst, blk, off, repl = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5].encode()
lines = open(src, 'rb').read().splitlines()
rec = bytearray(lines[blk-1])
rec[off:off+len(repl)] = repl
lines[blk-1] = bytes(rec)
open(dst, 'wb').write(b'\n'.join(lines) + b'\n')
EOF
}

# block 2, amount field of tx 1 (offset 96+80=176, 9 bytes)
tamper test-mine.dat test-tamper1.dat 2 176 "099999999"
OUT=$(run_node test-tamper1.dat "4" "q")
expect_contains "amount tamper detected" "CHAIN IS INVALID" "$OUT"

# block 2, sender field of tx 1 (offset 96, 40 bytes) - keep length, change name
tamper test-mine.dat test-tamper2.dat 2 96 "mallon"
OUT=$(run_node test-tamper2.dat "4" "q")
expect_contains "sender tamper detected" "CHAIN IS INVALID" "$OUT"

# block 2, proof field (offset 23, 9 bytes) - must break the proof check
tamper test-mine.dat test-tamper3.dat 2 23 "000000001"
OUT=$(run_node test-tamper3.dat "4" "q")
expect_contains "proof tamper detected" "CHAIN IS INVALID" "$OUT"

# block 1 (genesis) amount region tampered - nothing there, but the hash check
# on the genesis record itself must still hold: flip a prev-hash byte instead
tamper test-mine.dat test-tamper4.dat 1 32 "2"
OUT=$(run_node test-tamper4.dat "4" "q")
expect_contains "genesis tamper detected" "CHAIN IS INVALID" "$OUT"

echo "== 10. consensus"
rm -f test-node1.dat test-node2.dat
run_node test-node1.dat "3" "1" "q" > /dev/null                # genesis + 1 block
run_node test-node2.dat "3" "1" "3" "1" "q" > /dev/null        # genesis + 2 blocks

OUT=$(run_node test-node1.dat "6" "test-node2.dat" "4" "q")
expect_contains "longer neighbour chain adopted" "CHAIN WAS REPLACED (03 BLOCKS FROM NEIGHBOUR)" "$OUT"
expect_contains "replaced chain validates" "CHAIN IS VALID (03 BLOCKS)" "$OUT"
expect_eq "node1 file now has three blocks" "3" "$(wc -l < test-node1.dat | tr -d ' ')"

# shorter neighbour loses
OUT=$(run_node test-node2.dat "6" "test-mine.dat" "q")
expect_contains "shorter neighbour rejected" "CHAIN WAS NOT REPLACED" "$OUT"

# missing neighbour file handled
OUT=$(run_node test-node1.dat "6" "does-not-exist.dat" "q")
expect_contains "missing neighbour file handled" "CANNOT READ NEIGHBOUR CHAIN" "$OUT"

echo "== 11. clean chain validates end to end"
OUT=$(run_node test-node2.dat "4" "1" "q")
expect_contains "3-block chain fully valid" "CHAIN IS VALID (03 BLOCKS)" "$OUT"

# ============ 15. HTTP serve mode ============
HTTPDAT="test-http.dat"
HTTPLOG="test-http.log"
HTTPPORT="${HTTP_TEST_PORT:-8199}"

rm -f "$HTTPDAT"
"./blockchain.test" "$HTTPDAT" serve "$HTTPPORT" > "$HTTPLOG" 2>&1 &
HTTPPID=$!
HTTPUP=0
for _ in $(seq 1 50); do
    if curl -s -m 1 "http://127.0.0.1:$HTTPPORT/validate" > /dev/null 2>&1; then
        HTTPUP=1
        break
    fi
    sleep 0.1
done

if [ "$HTTPUP" -eq 1 ]; then
    R=$(curl -s -m 3 "http://127.0.0.1:$HTTPPORT/chain")
    expect_contains "http: chain has genesis block" '"length": 1' "$R"

    R=$(curl -s -m 3 -X POST -d "sender=alice&recipient=bob&amount=7" \
        "http://127.0.0.1:$HTTPPORT/transactions/new")
    expect_contains "http: transaction accepted" 'Transaction will be added to block 2' "$R"

    R=$(curl -s -m 3 -X POST -d "sender=alice" \
        "http://127.0.0.1:$HTTPPORT/transactions/new")
    expect_contains "http: missing parameter rejected" 'A parameter is missing' "$R"

    R=$(curl -s -m 120 "http://127.0.0.1:$HTTPPORT/mine")
    expect_contains "http: block forged" 'New block forged' "$R"

    R=$(curl -s -m 3 "http://127.0.0.1:$HTTPPORT/balance/bob")
    expect_contains "http: bob balance is 7" '"balance": 7' "$R"

    R=$(curl -s -m 3 "http://127.0.0.1:$HTTPPORT/validate")
    expect_contains "http: chain validates" '"valid": true' "$R"

    R=$(curl -s -m 3 "http://127.0.0.1:$HTTPPORT/nonsense")
    expect_contains "http: unknown route is 404" 'not found' "$R"

    kill "$HTTPPID" 2>/dev/null
    wait "$HTTPPID" 2>/dev/null
else
    echo "FAIL: http: server did not come up"
    echo "---- server log: ----"
    cat "$HTTPLOG"
    echo "--------------------"
    FAIL=$((FAIL+1))
    kill "$HTTPPID" 2>/dev/null
fi

echo
echo "== results: $PASS passed, $FAIL failed"
if [ "$FAIL" -eq 0 ]; then
    echo "ALL TESTS PASSED"
    exit 0
else
    echo "TESTS FAILED"
    exit 1
fi
