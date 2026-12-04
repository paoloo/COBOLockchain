      *> ==================================================================
      *> BLOCKCHAIN.CBL -- a simple blockchain, in COBOL.
      *>
      *> A port of paoloo/blockchain (Clojure), itself a port of
      *> "Learn Blockchains by Building One". Kept the everything-
      *> uppercase energy; it suits us.
      *>
      *> Features (parity with the Clojure original):
      *>   - genesis block (proof=100, previous_hash=1)
      *>   - pending transactions, cleared on mine
      *>   - proof-of-work: hash(last_proof, proof) starts with "0000"
      *>   - SHA-256 block hashing (implemented in COBOL, naturally)
      *>   - full-chain validation incl. per-block proof re-check
      *>   - persistence to a line-sequential disk file
      *>   - balance inquiry
      *>   - bonus: consensus with a neighbour node's chain file
      *>     (the original resolves conflicts over HTTP; we do it
      *>     the mainframe way, over a shared disk)
      *>
      *> Build:  cobc -x -free -O2 BLOCKCHAIN.cbl -o blockchain
      *> Run:    ./blockchain [chain-file]
      *>
      *> Yes, the mining reward is one whole COIN. Always was.
      *> ==================================================================
       IDENTIFICATION DIVISION.
       PROGRAM-ID. BLOCKCHAIN.

       ENVIRONMENT DIVISION.
       INPUT-OUTPUT SECTION.
       FILE-CONTROL.
           SELECT CHAIN-FILE ASSIGN TO DYNAMIC WS-CHAIN-PATH
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-CHAIN-FS.
           SELECT NODE-FILE ASSIGN TO DYNAMIC WS-NODE-PATH
               ORGANIZATION IS LINE SEQUENTIAL
               FILE STATUS IS WS-NODE-FS.

       DATA DIVISION.
       FILE SECTION.
       FD  CHAIN-FILE.
       01  FD-BLOCK-REC.
           05  FD-BLOCK-BODY        PIC X(874).
           05  FD-BLOCK-SENTINEL    PIC X     VALUE "~".

       FD  NODE-FILE.
       01  FD-NODE-REC.
           05  FD-NODE-BODY         PIC X(874).
           05  FD-NODE-SENTINEL     PIC X     VALUE "~".

       WORKING-STORAGE SECTION.

      *> ------------------------------------------------------------------
      *> The chain: 50 blocks of history, 8 transactions per block.
      *> It is 1959 somewhere.
      *> ------------------------------------------------------------------
       01  WS-CHAIN-TABLE.
           05  WS-BLOCK-ENTRY OCCURS 50 TIMES.
               10  BLK-INDEX        PIC 9(4).
               10  BLK-TIMESTAMP    PIC X(19).
               10  BLK-PROOF        PIC 9(9).
               10  BLK-PREV-HASH    PIC X(64).
               10  BLK-TX OCCURS 8 TIMES.
                   15  BLK-TX-SENDER    PIC X(40).
                   15  BLK-TX-RECIPIENT PIC X(40).
                   15  BLK-TX-AMOUNT    PIC 9(9).
               10  BLK-TX-COUNT     PIC 9(2).
               10  BLK-HASH         PIC X(64).

       01  WS-BLOCK-COUNT         PIC 9(2) VALUE ZERO.

      *> ------------------------------------------------------------------
      *> Pending transactions
      *> ------------------------------------------------------------------
       01  WS-PENDING.
           05  WS-PENDING-ENTRY OCCURS 8 TIMES.
               10  PEN-SENDER       PIC X(40).
               10  PEN-RECIPIENT    PIC X(40).
               10  PEN-AMOUNT       PIC 9(9).

       01  WS-PENDING-COUNT        PIC 9(2) VALUE ZERO.

      *> ------------------------------------------------------------------
      *> Neighbour node's chain (for consensus)
      *> ------------------------------------------------------------------
       01  WS-OTHER.
           05  WS-OTHER-BLOCK       PIC X(874)    OCCURS 50 TIMES.
       01  WS-OTHER-COUNT          PIC 9(2) VALUE ZERO.

      *> ------------------------------------------------------------------
      *> State, loops, misc
      *> ------------------------------------------------------------------
       01  WS-CHOICE               PIC X     VALUE SPACE.
       01  WS-QUIT-FLAG            PIC X     VALUE "N".
       01  WS-EOF-FLAG             PIC X     VALUE "N".
       01  WS-FOUND-FLAG           PIC X     VALUE "N".
       01  WS-VALID-FLAG           PIC X     VALUE "Y".
       01  WS-CHAIN-FS             PIC XX    VALUE "00".
       01  WS-NODE-FS              PIC XX    VALUE "00".
       01  WS-CHAIN-PATH           PIC X(64) VALUE "BLOCKCHAIN.DAT".
       01  WS-NODE-PATH            PIC X(64)
                                   VALUE "BLOCKCHAIN.NEIGHBOUR.DAT".
       01  WS-ARG                  PIC X(64) VALUE SPACES.
       01  WS-I                    PIC 9(4)  VALUE ZERO.
       01  WS-J                    PIC 9(2)  VALUE ZERO.
       01  WS-NEXT-BLK             PIC 9(4)  VALUE ZERO.
       01  WS-BI                   PIC 9(4)  VALUE ZERO.
      *> SHA-internal indices; MUST NOT be the outer loop variables, because
      *> PERFORM THRU would otherwise eat the caller's loop counters.
       01  SH-I                    PIC 9(4)  VALUE ZERO.
       01  SH-J                    PIC 9(2)  VALUE ZERO.
       01  SH-OFF                  PIC 9(4)  VALUE 1.
       01  SH-NK                   PIC 9(4)  VALUE ZERO.
       01  SH-HPTR                 PIC 9(4)  VALUE 1.
       01  SH-EXP                  PIC 9(4)  VALUE ZERO.
       01  SH-DIV                  PIC 9(10) VALUE 1.
       01  WS-STOR-HASH            PIC X(64) VALUE SPACES.
       01  WS-BAD-BLK              PIC 9(4)  VALUE ZERO.

      *> ------------------------------------------------------------------
      *> Node identity and the mining reward. Parity with the original:
      *> the network pays node-identifier one coin per block.
      *> ------------------------------------------------------------------
       01  WS-NODE-ID              PIC X(40) VALUE "MAINFRAME-NODE-0001".
       01  WS-COIN                 PIC 9(9)  VALUE 1.

      *> ------------------------------------------------------------------
      *> HTTP serve mode ("serve" argument)
      *> ------------------------------------------------------------------
       01  WS-SERVE-MODE           PIC X     VALUE "N".
       01  WS-HTTP-PORT            PIC 9(5)  VALUE 8090.
       01  WS-CMDLINE              PIC X(256) VALUE SPACES.
       01  WS-TOKEN                PIC X(64) VALUE SPACES.
       01  WS-ARG2                 PIC X(64) VALUE SPACES.
       01  WS-ARG3                 PIC X(64) VALUE SPACES.

      *> socket workspace
       01  HTTP-SRV-FD             PIC S9(9) COMP.
       01  HTTP-CONN-FD            PIC S9(9) COMP.
       01  HTTP-RC                 PIC S9(9) COMP.
       01  HTTP-OPTVAL             PIC S9(9) COMP VALUE 1.
       01  HTTP-SOCKADDR.
           05  HTTP-SA-FAMILY      PIC X(2)  VALUE X"0002".
           05  HTTP-SA-PORT        PIC X(2)  VALUE X"1F9A".
           05  HTTP-SA-ADDR        PIC X(4)  VALUE X"00000000".
           05  HTTP-SA-PAD         PIC X(8)  VALUE X"0000000000000000".
       01  HTTP-BUF                PIC X(8192).
       01  HTTP-RESP               PIC X(16384).
       01  HTTP-BODY               PIC X(12288).
       01  HTTP-NREAD              PIC S9(9) COMP.
       01  HTTP-NSENT              PIC S9(9) COMP.
       01  HTTP-RPTR               PIC 9(9)  COMP.
       01  HTTP-BLEN-D             PIC Z(8)9.
       01  HTTP-BLEN-X REDEFINES HTTP-BLEN-D PIC X(9).
       01  HTTP-BLEN               PIC 9(9)  COMP.
       01  HTTP-METHOD             PIC X(7)  VALUE SPACES.
       01  HTTP-PATH               PIC X(32) VALUE SPACES.
       01  HTTP-JSON-TX            PIC X(120) VALUE SPACES.
       01  HTTP-STATUS-LINE        PIC X(30) VALUE SPACES.
       01  HTTP-PORT-HI            PIC 9(5)  COMP.
       01  HTTP-PORT-LO            PIC 9(5)  COMP.
       01  HTTP-PORT-NET           PIC 9(4) COMP-5.
       01  HTTP-PORT-NET-X REDEFINES HTTP-PORT-NET PIC X(2).
       01  HTTP-NUM-D              PIC Z(8)9.
       01  HTTP-NUM-X REDEFINES HTTP-NUM-D PIC X(9).
       01  WS-FORM-SENDER          PIC X(40) VALUE SPACES.
       01  WS-FORM-RECIPIENT       PIC X(40) VALUE SPACES.
       01  WS-FORM-AMOUNT          PIC 9(9)  VALUE ZERO.
       01  WS-FIELD-START          PIC 9(9)  VALUE ZERO.
       01  WS-HTTP-AMOUNT-X        PIC 9(9).
       01  WS-ARG-COUNT            PIC 9(2)  VALUE 1.
       01  WS-TOKLEN               PIC 9(4)  VALUE ZERO.

      *> proof-of-work
       01  WS-PROOF                PIC 9(9)  VALUE ZERO.

      *> new-tx input
       01  WS-SENDER               PIC X(40) VALUE SPACES.
       01  WS-RECIPIENT            PIC X(40) VALUE SPACES.
       01  WS-AMOUNT-X             PIC X(9)  VALUE SPACES.
       01  WS-AMOUNT               PIC 9(9)  VALUE ZERO.

      *> balance
       01  WS-NAME                 PIC X(40) VALUE SPACES.
       01  WS-BALANCE              PIC S9(9) VALUE ZERO.

      *> ------------------------------------------------------------------
      *> Message buffer for SHA-256. Holds message + padding; supports
      *> messages up to ~950 bytes (a full block with 8 transactions).
      *> ------------------------------------------------------------------
       01  WS-MSG                  PIC X(1024) VALUE SPACES.
       01  WS-MSG-LEN              PIC 9(4)   VALUE ZERO.
       01  WS-PTR                  PIC 9(4)   VALUE 1.
       01  WS-NUM9                 PIC 9(9)   VALUE ZERO.
       01  WS-DISPLAY-MSG          PIC X(72)  VALUE SPACES.

      *> ------------------------------------------------------------------
      *> SHA-256 state
      *> ------------------------------------------------------------------
       01  WS-HV                   PIC 9(9) COMP-5 OCCURS 8 TIMES.
       01  WS-W                    PIC 9(9) COMP-5 OCCURS 64 TIMES.
       01  WS-KVAL                 PIC 9(9) COMP-5 OCCURS 64 TIMES.
       01  WS-RA                   PIC 9(9) COMP-5.
       01  WS-RB                   PIC 9(9) COMP-5.
       01  WS-RC                   PIC 9(9) COMP-5.
       01  WS-RD                   PIC 9(9) COMP-5.
       01  WS-RE                   PIC 9(9) COMP-5.
       01  WS-RF                   PIC 9(9) COMP-5.
       01  WS-RG                   PIC 9(9) COMP-5.
       01  WS-RH                   PIC 9(9) COMP-5.
       01  WS-T1                   PIC 9(10) COMP-5.
       01  WS-T2                   PIC 9(10) COMP-5.
       01  WS-S0                   PIC 9(10) COMP-5.
       01  WS-S1                   PIC 9(10) COMP-5.
       01  WS-CHV                  PIC 9(9) COMP-5.
       01  WS-MAJ                  PIC 9(9) COMP-5.
       01  WS-A32                  PIC 9(9) COMP-5.
       01  WS-B32                  PIC 9(9) COMP-5.
       01  WS-SUM                  PIC 9(10) COMP-5.

      *> temporaries for sigma / maj / ch chains (2 operands at a time)
      *> NOTE: unsigned 9(9) COMP-5 everywhere; the B-* logical operators
      *> misbehave on signed (S) operands whose value exceeds 2**31.
       01  WS-TA                   PIC 9(9) COMP-5.
       01  WS-TB                   PIC 9(9) COMP-5.
       01  WS-TC                   PIC 9(9) COMP-5.
       01  WS-TD                   PIC 9(9) COMP-5.
       01  WS-TE                   PIC 9(9) COMP-5.
       01  WS-TF                   PIC 9(9) COMP-5.
       01  WS-TX                   PIC 9(9) COMP-5.
       01  WS-RT                   PIC 9(9) COMP-5.
       01  WS-RTT                  PIC 9(10) COMP-5.
       01  WS-RTS                  PIC 9(10) COMP-5.
       01  WS-ONES                 PIC 9(9) COMP-5 VALUE 4294967295.

      *> rotate workspace
       01  WS-ROT-N                PIC 9(4)  COMP-5.

      *> padding workspace
       01  BD-N                    PIC 9(4)  VALUE ZERO.
       01  BD-NP                   PIC 9(4)  VALUE ZERO.
       01  BD-PAD                  PIC 9(4)  VALUE ZERO.
       01  WS-OFF                  PIC 9(4)  VALUE 1.
       01  WS-NUM                  PIC S9(10) COMP-5.
       01  WS-U                    PIC 9(10) COMP-5.
       01  WS-LEN-B1               PIC 9(4)  VALUE ZERO.
       01  WS-LEN-B2               PIC 9(4)  VALUE ZERO.
       01  WS-LEN-B3               PIC 9(4)  VALUE ZERO.
       01  WS-LEN-B4               PIC 9(4)  VALUE ZERO.
       01  WS-LEN-NIB              PIC 9(4)  VALUE ZERO.
       01  WS-LEN-X                PIC X     VALUE X"00".
       01  WS-Q                    PIC S9(10) COMP-5.
       01  WS-DIVISOR              PIC 9(10) VALUE 1.
       01  WS-NIBV                 PIC 9(4)  VALUE ZERO.
       01  WS-NIB                  PIC 9(4)  VALUE ZERO.
       01  WS-CH                   PIC X     VALUE SPACE.
       01  WS-HEX                  PIC X(16) VALUE "0123456789ABCDEF".
       01  WS-HEX8                 PIC X(8)  VALUE SPACES.
       01  WS-DIGEST-HEX           PIC X(64) VALUE SPACES.
       01  WS-HPTR                 PIC 9(4)  VALUE 1.
       01  WS-NK                   PIC 9(4)  VALUE ZERO.
       01  WS-EXP                  PIC 9(4)  VALUE ZERO.
       01  WS-BYTE-VAL             PIC S9(10) COMP-5.

      *> K constants as hex text, converted to numbers at startup
       01  K-TAB-VALUES.
           05  FILLER PIC X(8) VALUE "428A2F98".
           05  FILLER PIC X(8) VALUE "71374491".
           05  FILLER PIC X(8) VALUE "B5C0FBCF".
           05  FILLER PIC X(8) VALUE "E9B5DBA5".
           05  FILLER PIC X(8) VALUE "3956C25B".
           05  FILLER PIC X(8) VALUE "59F111F1".
           05  FILLER PIC X(8) VALUE "923F82A4".
           05  FILLER PIC X(8) VALUE "AB1C5ED5".
           05  FILLER PIC X(8) VALUE "D807AA98".
           05  FILLER PIC X(8) VALUE "12835B01".
           05  FILLER PIC X(8) VALUE "243185BE".
           05  FILLER PIC X(8) VALUE "550C7DC3".
           05  FILLER PIC X(8) VALUE "72BE5D74".
           05  FILLER PIC X(8) VALUE "80DEB1FE".
           05  FILLER PIC X(8) VALUE "9BDC06A7".
           05  FILLER PIC X(8) VALUE "C19BF174".
           05  FILLER PIC X(8) VALUE "E49B69C1".
           05  FILLER PIC X(8) VALUE "EFBE4786".
           05  FILLER PIC X(8) VALUE "0FC19DC6".
           05  FILLER PIC X(8) VALUE "240CA1CC".
           05  FILLER PIC X(8) VALUE "2DE92C6F".
           05  FILLER PIC X(8) VALUE "4A7484AA".
           05  FILLER PIC X(8) VALUE "5CB0A9DC".
           05  FILLER PIC X(8) VALUE "76F988DA".
           05  FILLER PIC X(8) VALUE "983E5152".
           05  FILLER PIC X(8) VALUE "A831C66D".
           05  FILLER PIC X(8) VALUE "B00327C8".
           05  FILLER PIC X(8) VALUE "BF597FC7".
           05  FILLER PIC X(8) VALUE "C6E00BF3".
           05  FILLER PIC X(8) VALUE "D5A79147".
           05  FILLER PIC X(8) VALUE "06CA6351".
           05  FILLER PIC X(8) VALUE "14292967".
           05  FILLER PIC X(8) VALUE "27B70A85".
           05  FILLER PIC X(8) VALUE "2E1B2138".
           05  FILLER PIC X(8) VALUE "4D2C6DFC".
           05  FILLER PIC X(8) VALUE "53380D13".
           05  FILLER PIC X(8) VALUE "650A7354".
           05  FILLER PIC X(8) VALUE "766A0ABB".
           05  FILLER PIC X(8) VALUE "81C2C92E".
           05  FILLER PIC X(8) VALUE "92722C85".
           05  FILLER PIC X(8) VALUE "A2BFE8A1".
           05  FILLER PIC X(8) VALUE "A81A664B".
           05  FILLER PIC X(8) VALUE "C24B8B70".
           05  FILLER PIC X(8) VALUE "C76C51A3".
           05  FILLER PIC X(8) VALUE "D192E819".
           05  FILLER PIC X(8) VALUE "D6990624".
           05  FILLER PIC X(8) VALUE "F40E3585".
           05  FILLER PIC X(8) VALUE "106AA070".
           05  FILLER PIC X(8) VALUE "19A4C116".
           05  FILLER PIC X(8) VALUE "1E376C08".
           05  FILLER PIC X(8) VALUE "2748774C".
           05  FILLER PIC X(8) VALUE "34B0BCB5".
           05  FILLER PIC X(8) VALUE "391C0CB3".
           05  FILLER PIC X(8) VALUE "4ED8AA4A".
           05  FILLER PIC X(8) VALUE "5B9CCA4F".
           05  FILLER PIC X(8) VALUE "682E6FF3".
           05  FILLER PIC X(8) VALUE "748F82EE".
           05  FILLER PIC X(8) VALUE "78A5636F".
           05  FILLER PIC X(8) VALUE "84C87814".
           05  FILLER PIC X(8) VALUE "8CC70208".
           05  FILLER PIC X(8) VALUE "90BEFFFA".
           05  FILLER PIC X(8) VALUE "A4506CEB".
           05  FILLER PIC X(8) VALUE "BEF9A3F7".
           05  FILLER PIC X(8) VALUE "C67178F2".
       01  K-TAB REDEFINES K-TAB-VALUES.
           05  WS-K-WORD PIC X(8) OCCURS 64 TIMES.

       PROCEDURE DIVISION.
      *> ==================================================================
      *> MAIN: init, load chain (or genesis), dispatch the menu.
      *> Mode arg: "serve" runs the HTTP endpoint instead of the TUI:
      *>   ./blockchain CHAIN.DAT serve [port]
      *> ==================================================================
       MAIN-PARA.
           PERFORM INIT-DATA
           PERFORM K-FILL
           PERFORM LOAD-CHAIN
           PERFORM PRINT-BANNER
           IF WS-SERVE-MODE = "Y"
               PERFORM HTTP-SERVE
               PERFORM SAVE-CHAIN
               STOP RUN
           END-IF
           PERFORM UNTIL WS-QUIT-FLAG = "Y"
               PERFORM PRINT-MENU
               ACCEPT WS-CHOICE
               EVALUATE WS-CHOICE
                   WHEN "1" PERFORM PRINT-CHAIN
                   WHEN "2" PERFORM NEW-TX-PROMPT
                   WHEN "3" PERFORM DO-MINE
                   WHEN "4" PERFORM DO-VALIDATE
                   WHEN "5" PERFORM DO-BALANCE
                   WHEN "6" PERFORM DO-RESOLVE
                   WHEN "Q" PERFORM QUIT-NOW
                   WHEN "q" PERFORM QUIT-NOW
                   WHEN OTHER
                       DISPLAY "  * UNKNOWN OPTION, TRY AGAIN *"
               END-EVALUATE
           END-PERFORM
           PERFORM SAVE-CHAIN
           DISPLAY "  CHAIN SAVED TO " FUNCTION TRIM(WS-CHAIN-PATH)
           STOP RUN.

       QUIT-NOW.
           MOVE "Y" TO WS-QUIT-FLAG.

      *> ------------------------------------------------------------------
      *> INIT-DATA: argv(1) overrides the data file path.
      *> argv(2) = "serve" selects HTTP mode; argv(3) = port.
      *> ------------------------------------------------------------------
       INIT-DATA.
           ACCEPT WS-ARG FROM COMMAND-LINE
           IF WS-ARG NOT = SPACES
               MOVE FUNCTION TRIM(WS-ARG) TO WS-CHAIN-PATH
           END-IF
      *>     second argument: "serve" (argument reading is sequential; the
      *>     trick is to re-read COMMAND-LINE into a full buffer and parse)
           MOVE SPACES TO WS-CMDLINE
           ACCEPT WS-CMDLINE FROM COMMAND-LINE
           PERFORM PARSE-ARGS.

      *> ==================================================================
      *> K-FILL: turn the hex K-constant table into numbers. Doing this
      *> at runtime because VALUE clauses and 32-bit words do not mix.
      *> ==================================================================
       K-FILL.
           PERFORM VARYING WS-I FROM 1 BY 1 UNTIL WS-I > 64
               MOVE ZERO TO WS-KVAL(WS-I)
               PERFORM VARYING WS-J FROM 1 BY 1 UNTIL WS-J > 8
                   MOVE WS-K-WORD(WS-I)(WS-J:1) TO WS-CH
                   PERFORM HEX-NIB
                   COMPUTE WS-KVAL(WS-I) =
                       WS-KVAL(WS-I) * 16 + WS-NIB
               END-PERFORM
           END-PERFORM.

      *> ------------------------------------------------------------------
      *> HEX-NIB: WS-CH (a hex digit) to WS-NIB (0-15)
      *> ------------------------------------------------------------------
       HEX-NIB.
           MOVE ZERO TO WS-NIB
           IF WS-CH >= "0" AND WS-CH <= "9"
               COMPUTE WS-NIB = FUNCTION ORD(WS-CH)
                               - FUNCTION ORD("0")
           ELSE
               COMPUTE WS-NIB = FUNCTION ORD(FUNCTION UPPER-CASE(WS-CH))
                                - FUNCTION ORD("A") + 10
           END-IF.

      *> ------------------------------------------------------------------
      *> LEN-BYTE-SLOT: WS-LEN-NIB (0-255) to the raw byte WS-LEN-X.
      *> ------------------------------------------------------------------
       LEN-BYTE-SLOT.
           COMPUTE WS-NIBV = FUNCTION MOD(WS-LEN-NIB, 256)
           IF WS-NIBV < 128
               COMPUTE WS-BYTE-VAL = WS-NIBV + 1
               MOVE FUNCTION CHAR(WS-BYTE-VAL) TO WS-LEN-X
           ELSE
               COMPUTE WS-BYTE-VAL = WS-NIBV - 256 + 1
               MOVE FUNCTION CHAR(WS-BYTE-VAL) TO WS-LEN-X
           END-IF.

      *> ==================================================================
      *> LOAD-CHAIN: rebuild the in-memory chain from disk.
      *> No file or empty file? Genesis, as the Founders Intended.
      *> ==================================================================
       LOAD-CHAIN.
           MOVE "N" TO WS-EOF-FLAG
           OPEN INPUT CHAIN-FILE
           IF WS-CHAIN-FS NOT = "00"
               CLOSE CHAIN-FILE
               PERFORM CREATE-GENESIS
               EXIT PARAGRAPH
           END-IF
           MOVE ZERO TO WS-BLOCK-COUNT
           PERFORM UNTIL WS-EOF-FLAG = "Y"
               READ CHAIN-FILE
                   AT END MOVE "Y" TO WS-EOF-FLAG
                   NOT AT END
                       ADD 1 TO WS-BLOCK-COUNT
                       MOVE FD-BLOCK-BODY
                         TO WS-BLOCK-ENTRY(WS-BLOCK-COUNT)
               END-READ
           END-PERFORM
           CLOSE CHAIN-FILE
           IF WS-BLOCK-COUNT = ZERO
               PERFORM CREATE-GENESIS
           END-IF.

      *> ==================================================================
      *> CREATE-GENESIS: proof=100, previous_hash=1, like the original.
      *> ==================================================================
       CREATE-GENESIS.
           MOVE ZERO TO WS-BLOCK-COUNT WS-PENDING-COUNT
           INITIALIZE WS-BLOCK-ENTRY(1)
           MOVE 1    TO BLK-INDEX(1)
           ACCEPT BLK-TIMESTAMP(1)(1:8) FROM DATE YYYYMMDD
           ACCEPT BLK-TIMESTAMP(1)(10:6) FROM TIME
           MOVE 100  TO BLK-PROOF(1)
           MOVE "1"  TO BLK-PREV-HASH(1)
           MOVE ZERO TO BLK-TX-COUNT(1)
           MOVE 1 TO WS-BLOCK-COUNT
           MOVE 1 TO WS-BI
           PERFORM HASH-BLOCK
           MOVE "GENESIS BLOCK FORGED" TO WS-DISPLAY-MSG
           PERFORM FLASH-MSG.

      *> ==================================================================
      *> SAVE-CHAIN: one line per block, line sequential, mainframe style.
      *> ==================================================================
       SAVE-CHAIN.
           OPEN OUTPUT CHAIN-FILE
           PERFORM VARYING WS-I FROM 1 BY 1
                   UNTIL WS-I > WS-BLOCK-COUNT
               MOVE WS-BLOCK-ENTRY(WS-I) TO FD-BLOCK-BODY
               MOVE "~" TO FD-BLOCK-SENTINEL
               WRITE FD-BLOCK-REC
           END-PERFORM
           CLOSE CHAIN-FILE.

      *> ==================================================================
      *> HASH-BLOCK: SHA-256 over block WS-BI's serialised form.
      *> Result lands in BLK-HASH(WS-BI) and WS-DIGEST-HEX.
      *>
      *> The block's own prev-hash is hashed too, so tampering with any
      *> field anywhere invalidates every block after it.
      *> ==================================================================
       HASH-BLOCK.
           MOVE SPACES TO WS-MSG
           MOVE 1 TO WS-PTR
           STRING "H"                    DELIMITED BY SIZE
                  BLK-INDEX(WS-BI)       DELIMITED BY SIZE
                  BLK-TIMESTAMP(WS-BI)   DELIMITED BY SIZE
                  BLK-PROOF(WS-BI)       DELIMITED BY SIZE
                  BLK-PREV-HASH(WS-BI)   DELIMITED BY SIZE
                  BLK-TX-COUNT(WS-BI)    DELIMITED BY SIZE
                  INTO WS-MSG
                  WITH POINTER WS-PTR
           END-STRING
           PERFORM VARYING SH-J FROM 1 BY 1
                   UNTIL SH-J > BLK-TX-COUNT(WS-BI)
               STRING "T"                       DELIMITED BY SIZE
                      BLK-TX-SENDER(WS-BI, SH-J) DELIMITED BY SPACE
                      BLK-TX-RECIPIENT(WS-BI, SH-J) DELIMITED BY SIZE
                      BLK-TX-AMOUNT(WS-BI, SH-J) DELIMITED BY SIZE
                      INTO WS-MSG
                      WITH POINTER WS-PTR
               END-STRING
           END-PERFORM
           COMPUTE WS-MSG-LEN = WS-PTR - 1
           PERFORM SHA-256
           MOVE WS-DIGEST-HEX TO BLK-HASH(WS-BI).

      *> ==================================================================
      *> DO-MINE: proof-of-work, mining reward, new block, pending reset.
      *> ==================================================================
       DO-MINE.
           IF WS-BLOCK-COUNT >= 50
               DISPLAY "  ERROR: CHAIN ARRAY FULL, NO MINING FOR YOU"
               EXIT PARAGRAPH
           END-IF
           IF WS-PENDING-COUNT >= 8
               DISPLAY "  ERROR: PENDING POOL FULL, MINE FIRST"
               EXIT PARAGRAPH
           END-IF

      *>     mining reward: one COIN from the network to this node
           ADD 1 TO WS-PENDING-COUNT
           MOVE "0"        TO PEN-SENDER(WS-PENDING-COUNT)
           MOVE WS-NODE-ID TO PEN-RECIPIENT(WS-PENDING-COUNT)
           MOVE WS-COIN    TO PEN-AMOUNT(WS-PENDING-COUNT)

      *>     proof-of-work: find P such that hash(last_proof, P)
      *>     starts with "0000", like proof/proof-of-work in the original
           MOVE ZERO TO WS-PROOF
           MOVE "N" TO WS-FOUND-FLAG
           PERFORM UNTIL WS-FOUND-FLAG = "Y"
               ADD 1 TO WS-PROOF
               MOVE SPACES TO WS-MSG
               MOVE 1 TO WS-PTR
               MOVE BLK-PROOF(WS-BLOCK-COUNT) TO WS-NUM9
               STRING WS-NUM9 DELIMITED BY SIZE
                      WS-PROOF DELIMITED BY SIZE
                      INTO WS-MSG
                      WITH POINTER WS-PTR
               END-STRING
               COMPUTE WS-MSG-LEN = WS-PTR - 1
               PERFORM SHA-256
               IF WS-DIGEST-HEX(1:4) = "0000"
                   MOVE "Y" TO WS-FOUND-FLAG
               END-IF
           END-PERFORM

      *>     new block: carry pending transactions over, then clear them
           ADD 1 TO WS-BLOCK-COUNT
           INITIALIZE WS-BLOCK-ENTRY(WS-BLOCK-COUNT)
           MOVE WS-BLOCK-COUNT TO BLK-INDEX(WS-BLOCK-COUNT)
           ACCEPT BLK-TIMESTAMP(WS-BLOCK-COUNT)(1:8) FROM DATE YYYYMMDD
           ACCEPT BLK-TIMESTAMP(WS-BLOCK-COUNT)(10:6) FROM TIME
           MOVE WS-PROOF TO BLK-PROOF(WS-BLOCK-COUNT)
           MOVE BLK-HASH(WS-BLOCK-COUNT - 1)
             TO BLK-PREV-HASH(WS-BLOCK-COUNT)
           MOVE WS-PENDING-COUNT TO BLK-TX-COUNT(WS-BLOCK-COUNT)
           PERFORM VARYING WS-J FROM 1 BY 1
                   UNTIL WS-J > WS-PENDING-COUNT
               MOVE PEN-SENDER(WS-J)
                 TO BLK-TX-SENDER(WS-BLOCK-COUNT, WS-J)
               MOVE PEN-RECIPIENT(WS-J)
                 TO BLK-TX-RECIPIENT(WS-BLOCK-COUNT, WS-J)
               MOVE PEN-AMOUNT(WS-J)
                 TO BLK-TX-AMOUNT(WS-BLOCK-COUNT, WS-J)
           END-PERFORM
           MOVE ZERO TO WS-PENDING-COUNT
           MOVE WS-BLOCK-COUNT TO WS-BI
           PERFORM HASH-BLOCK
           DISPLAY "  NEW BLOCK FORGED"
           DISPLAY "    INDEX      : " BLK-INDEX(WS-BLOCK-COUNT)
           DISPLAY "    PROOF      : " BLK-PROOF(WS-BLOCK-COUNT)
           DISPLAY "    PREV HASH  : " BLK-PREV-HASH(WS-BLOCK-COUNT)
           DISPLAY "    HASH       : " BLK-HASH(WS-BLOCK-COUNT)
           DISPLAY "    TXS        : " BLK-TX-COUNT(WS-BLOCK-COUNT)
           DISPLAY "    REWARD     : " WS-COIN " COIN -> "
                   FUNCTION TRIM(WS-NODE-ID).

      *> ==================================================================
      *> NEW-TX-PROMPT: read sender, recipient, amount from the operator.
      *> ==================================================================
       NEW-TX-PROMPT.
           IF WS-PENDING-COUNT >= 8
               DISPLAY "  ERROR: PENDING POOL FULL, MINE FIRST"
               EXIT PARAGRAPH
           END-IF
           DISPLAY "  SENDER    : "
           ACCEPT WS-SENDER
           DISPLAY "  RECIPIENT : "
           ACCEPT WS-RECIPIENT
           DISPLAY "  AMOUNT    : "
           ACCEPT WS-AMOUNT-X
           INSPECT WS-AMOUNT-X REPLACING ALL " " BY "0"
           MOVE WS-AMOUNT-X TO WS-AMOUNT
           IF WS-SENDER = SPACES OR WS-RECIPIENT = SPACES
               DISPLAY "  ERROR: A PARAMETER IS MISSING ON THE REQUEST."
               EXIT PARAGRAPH
           END-IF
           ADD 1 TO WS-PENDING-COUNT
           MOVE WS-SENDER    TO PEN-SENDER(WS-PENDING-COUNT)
           MOVE WS-RECIPIENT TO PEN-RECIPIENT(WS-PENDING-COUNT)
           MOVE WS-AMOUNT    TO PEN-AMOUNT(WS-PENDING-COUNT)
           COMPUTE WS-NEXT-BLK = WS-BLOCK-COUNT + 1
           STRING "TRANSACTION WILL BE ADDED TO BLOCK "
                  DELIMITED BY SIZE
                  WS-NEXT-BLK DELIMITED BY SIZE
                  INTO WS-DISPLAY-MSG
           END-STRING
           DISPLAY "  " FUNCTION TRIM(WS-DISPLAY-MSG).

      *> ==================================================================
      *> DO-VALIDATE: re-hash the chain; each block's stored prev-hash
      *> must equal the real hash of its predecessor, and each block's
      *> proof must satisfy the work requirement (like valid_chain in
      *> the original, which checks valid_proof for every block).
      *> ==================================================================
       DO-VALIDATE.
           MOVE "Y" TO WS-VALID-FLAG
           MOVE ZERO TO WS-BAD-BLK
           PERFORM VARYING WS-I FROM 1 BY 1
                   UNTIL WS-I > WS-BLOCK-COUNT
                      OR WS-VALID-FLAG = "N"
               MOVE WS-I TO WS-BI
               MOVE BLK-HASH(WS-I) TO WS-STOR-HASH
               PERFORM HASH-BLOCK
      *>         the block's stored hash must match a re-hash of itself
               IF BLK-HASH(WS-I) NOT = WS-STOR-HASH
                   MOVE "N" TO WS-VALID-FLAG
                   MOVE WS-I TO WS-BAD-BLK
               END-IF
               IF WS-I > 1
                   IF BLK-HASH(WS-I - 1) NOT = BLK-PREV-HASH(WS-I)
                       MOVE "N" TO WS-VALID-FLAG
                   END-IF
      *>             proof check: hash(proof[i-1], proof[i]) = 0000...
                   MOVE SPACES TO WS-MSG
                   MOVE 1 TO WS-PTR
                   MOVE BLK-PROOF(WS-I - 1) TO WS-NUM9
                   STRING WS-NUM9 DELIMITED BY SIZE
                          BLK-PROOF(WS-I) DELIMITED BY SIZE
                          INTO WS-MSG
                          WITH POINTER WS-PTR
                   END-STRING
                   COMPUTE WS-MSG-LEN = WS-PTR - 1
                   PERFORM SHA-256
                   IF WS-DIGEST-HEX(1:4) NOT = "0000"
                       MOVE "N" TO WS-VALID-FLAG
                   END-IF
               END-IF
           END-PERFORM
           IF WS-VALID-FLAG = "Y"
               DISPLAY "  CHAIN IS VALID (" WS-BLOCK-COUNT " BLOCKS)"
           ELSE
               DISPLAY "  CHAIN IS INVALID AT BLOCK " WS-BAD-BLK
           END-IF.

      *> ==================================================================
      *> DO-BALANCE: sum the ledger for one account, pending included.
      *> ==================================================================
       DO-BALANCE.
           DISPLAY "  ACCOUNT   : "
           ACCEPT WS-NAME
           PERFORM BALANCE-LOGIC
           DISPLAY "  BALANCE OF " FUNCTION TRIM(WS-NAME)
                   " : " WS-BALANCE " COINS".

      *> BALANCE-LOGIC: the ledger sum proper; shared by the TUI and the
      *> HTTP endpoint. WS-NAME in, WS-BALANCE out.
       BALANCE-LOGIC.
           MOVE ZERO TO WS-BALANCE
           PERFORM VARYING WS-I FROM 1 BY 1
                   UNTIL WS-I > WS-BLOCK-COUNT
               PERFORM VARYING WS-J FROM 1 BY 1
                       UNTIL WS-J > BLK-TX-COUNT(WS-I)
                   IF BLK-TX-RECIPIENT(WS-I, WS-J) = WS-NAME
                       ADD BLK-TX-AMOUNT(WS-I, WS-J) TO WS-BALANCE
                   END-IF
                   IF BLK-TX-SENDER(WS-I, WS-J) = WS-NAME
                       SUBTRACT BLK-TX-AMOUNT(WS-I, WS-J)
                           FROM WS-BALANCE
                   END-IF
               END-PERFORM
           END-PERFORM
           PERFORM VARYING WS-J FROM 1 BY 1
                   UNTIL WS-J > WS-PENDING-COUNT
               IF PEN-RECIPIENT(WS-J) = WS-NAME
                   ADD PEN-AMOUNT(WS-J) TO WS-BALANCE
               END-IF
               IF PEN-SENDER(WS-J) = WS-NAME
                   SUBTRACT PEN-AMOUNT(WS-J) FROM WS-BALANCE
               END-IF
           END-PERFORM.

      *> ==================================================================
      *> DO-RESOLVE: consensus. Read a neighbour's chain file and keep
      *> whichever chain is longer. That is the whole consensus protocol
      *> of the original, and we are not ones to gold-plate it.
      *> ==================================================================
       DO-RESOLVE.
           DISPLAY "  NEIGHBOUR CHAIN FILE"
           DISPLAY "    (ENTER = " FUNCTION TRIM(WS-NODE-PATH) ") : "
           ACCEPT WS-ARG
           IF WS-ARG NOT = SPACES
               MOVE FUNCTION TRIM(WS-ARG) TO WS-NODE-PATH
           END-IF
           MOVE "N" TO WS-EOF-FLAG
           MOVE ZERO TO WS-OTHER-COUNT
           OPEN INPUT NODE-FILE
           IF WS-NODE-FS NOT = "00"
               CLOSE NODE-FILE
               DISPLAY "  ERROR: CANNOT READ NEIGHBOUR CHAIN"
               EXIT PARAGRAPH
           END-IF
           PERFORM UNTIL WS-EOF-FLAG = "Y"
               READ NODE-FILE
                   AT END MOVE "Y" TO WS-EOF-FLAG
                   NOT AT END
                       ADD 1 TO WS-OTHER-COUNT
                       MOVE FD-NODE-BODY
                         TO WS-OTHER-BLOCK(WS-OTHER-COUNT)
               END-READ
           END-PERFORM
           CLOSE NODE-FILE
           IF WS-OTHER-COUNT > WS-BLOCK-COUNT
               PERFORM VARYING WS-I FROM 1 BY 1
                       UNTIL WS-I > WS-OTHER-COUNT
                   MOVE WS-OTHER-BLOCK(WS-I)(1:874)
                     TO WS-BLOCK-ENTRY(WS-I)
               END-PERFORM
               MOVE WS-OTHER-COUNT TO WS-BLOCK-COUNT
               MOVE ZERO TO WS-PENDING-COUNT
               PERFORM SAVE-CHAIN
               DISPLAY "  CHAIN WAS REPLACED (" WS-BLOCK-COUNT
                       " BLOCKS FROM NEIGHBOUR)"
           ELSE
               DISPLAY "  ALL CONFLICTS WERE RESOLVED."
               DISPLAY "  CHAIN WAS NOT REPLACED (OURS IS LONGER)."
           END-IF.

      *> ==================================================================
      *> PRINT-CHAIN
      *> ==================================================================
       PRINT-CHAIN.
           DISPLAY "  =================================================="
           DISPLAY "  CHAIN LENGTH: " WS-BLOCK-COUNT
           PERFORM VARYING WS-I FROM 1 BY 1
                   UNTIL WS-I > WS-BLOCK-COUNT
               DISPLAY "  --------------------------------------------------"
               DISPLAY "  BLOCK " BLK-INDEX(WS-I)
                       "  TIME " BLK-TIMESTAMP(WS-I)
               DISPLAY "  PROOF " BLK-PROOF(WS-I)
               DISPLAY "  PREV  " BLK-PREV-HASH(WS-I)
               DISPLAY "  HASH  " BLK-HASH(WS-I)
               PERFORM VARYING WS-J FROM 1 BY 1
                       UNTIL WS-J > BLK-TX-COUNT(WS-I)
                   DISPLAY "    TX "
                           FUNCTION TRIM(BLK-TX-SENDER(WS-I, WS-J))
                           " -> "
                           FUNCTION TRIM(BLK-TX-RECIPIENT(WS-I, WS-J))
                           " : " BLK-TX-AMOUNT(WS-I, WS-J)
               END-PERFORM
           END-PERFORM
           DISPLAY "  ==================================================".

      *> ==================================================================
      *> PRINT-BANNER: the splash screen. Every serious mainframe
      *> application since 1959 has one. Ours is no exception.
      *> ==================================================================
       PRINT-BANNER.
           DISPLAY " "
           DISPLAY "  ____ ___  ____   ___  _     ___   ____ _  ______ _   _    _    ___ _   _ "
           DISPLAY " / ___/ _ \| __ ) / _ \| |   / _ \ / ___| |/ / ___| | | |  / \  |_ _| \ | |"
           DISPLAY "| |  | | | |  _ \| | | | |  | | | | |   | ' / |   | |_| | / _ \  | ||  \| |"
           DISPLAY "| |__| |_| | |_) | |_| | |__| |_| | |___| . \ |___|  _  |/ ___ \ | || |\  |"
           DISPLAY " \____\___/|____/ \___/|_____\___/ \____|_|\_\____|_| |_/_/   \_\___|_| \_|"
           DISPLAY "                                                                           "
           DISPLAY " "
           DISPLAY "     * * * COBOLOCKCHAIN DISTRIBUTED LEDGER FACILITY * * *"
           DISPLAY "       TRANSACTION PROCESSING SINCE 1959 - NO REFUNDS"
           DISPLAY " ".

       PRINT-MENU.
           DISPLAY "  =================================================="
           DISPLAY "  COBOL CHAIN -- NODE " FUNCTION TRIM(WS-NODE-ID)
           DISPLAY "  " WS-BLOCK-COUNT " BLOCK(S), "
                   WS-PENDING-COUNT " PENDING TX"
           DISPLAY "  =================================================="
           DISPLAY "   1) CHAIN     PRINT THE BLOCKCHAIN"
           DISPLAY "   2) NEW TX    ADD A TRANSACTION"
           DISPLAY "   3) MINE      PROOF OF WORK + NEW BLOCK"
           DISPLAY "   4) VALIDATE  CHECK CHAIN INTEGRITY"
           DISPLAY "   5) BALANCE   ACCOUNT BALANCE"
           DISPLAY "   6) RESOLVE   CONSENSUS WITH A NEIGHBOUR NODE"
           DISPLAY "   Q) QUIT      SAVE AND EXIT"
           DISPLAY "  CHOICE       : ".

       FLASH-MSG.
           DISPLAY "  * " FUNCTION TRIM(WS-DISPLAY-MSG).

      *> ==================================================================
      *> PARSE-ARGS: find "serve" and an optional port in the command line.
      *> The full command line comes back as one blank-padded string:
      *> "chain.dat serve 8090". Tokenize mainframe-style: scan, split on
      *> spaces. Token 1 = data file, token 2 = mode, token 3 = port.
      *> ==================================================================
       PARSE-ARGS.
           MOVE "N" TO WS-SERVE-MODE
           MOVE ZERO TO WS-PTR
           MOVE 1 TO WS-ARG-COUNT
           PERFORM UNTIL WS-PTR >= 256
      *>         skip blanks
               PERFORM UNTIL WS-PTR >= 256
                              OR WS-CMDLINE(WS-PTR + 1 : 1) NOT = " "
                   ADD 1 TO WS-PTR
               END-PERFORM
               IF WS-PTR >= 256
                   EXIT PERFORM
               END-IF
      *>         read one token
               MOVE SPACES TO WS-TOKEN
               MOVE ZERO TO WS-TOKLEN
               PERFORM UNTIL WS-PTR >= 256
                              OR WS-CMDLINE(WS-PTR + 1 : 1) = " "
                   ADD 1 TO WS-TOKLEN
                   ADD 1 TO WS-PTR
                   MOVE WS-CMDLINE(WS-PTR : 1)
                     TO WS-TOKEN(WS-TOKLEN : 1)
               END-PERFORM
               EVALUATE WS-ARG-COUNT
                   WHEN 2
                       IF FUNCTION UPPER-CASE(FUNCTION TRIM(WS-TOKEN))
                          = "SERVE"
                           MOVE "Y" TO WS-SERVE-MODE
                       END-IF
                   WHEN 3
                       IF WS-SERVE-MODE = "Y"
                           MOVE WS-TOKEN(1:5) TO WS-HTTP-PORT
                           INSPECT WS-HTTP-PORT REPLACING ALL " " BY "0"
                       END-IF
               END-EVALUATE
               ADD 1 TO WS-ARG-COUNT
           END-PERFORM.

      *> ==================================================================
      *> HTTP-SERVE: a tiny HTTP/1.0 JSON endpoint, hand-rolled on libc
      *> sockets, in COBOL, because of course.
      *>
      *>   GET  /chain             -> the whole chain, JSON
      *>   GET  /mine              -> mine a block, return its header
      *>   POST /transactions/new  -> body: sender=&recipient=&amount=
      *>   GET  /validate          -> chain integrity verdict
      *>   GET  /balance/<name>    -> account balance
      *> ==================================================================
       HTTP-SERVE.
      *>     port to network byte order via libc htons()
           CALL "htons" USING BY VALUE WS-HTTP-PORT
                    RETURNING HTTP-PORT-NET END-CALL
           MOVE HTTP-PORT-NET-X TO HTTP-SA-PORT
           CALL "socket" USING BY VALUE 2 BY VALUE 1 BY VALUE 0
                    RETURNING HTTP-SRV-FD END-CALL
           IF HTTP-SRV-FD < 0
               DISPLAY "  ERROR: CANNOT CREATE SOCKET"
               EXIT PARAGRAPH
           END-IF
           CALL "setsockopt" USING BY VALUE HTTP-SRV-FD
                    BY VALUE 65535 BY VALUE 4
                    BY REFERENCE HTTP-OPTVAL BY VALUE 4
                    RETURNING HTTP-RC END-CALL
           CALL "bind" USING BY VALUE HTTP-SRV-FD
                    BY REFERENCE HTTP-SOCKADDR BY VALUE 16
                    RETURNING HTTP-RC END-CALL
      *>     sockaddr_in layout differs: BSDs (macOS) put sa_len in byte 1
      *>     and family in byte 2; Linux reads bytes 1-2 as a little-endian
      *>     family word. X"0002" is BSD-correct; on Linux it decodes as
      *>     family 512, so swap the family bytes and bind again.
           IF HTTP-RC NOT = 0
               MOVE X"0200" TO HTTP-SA-FAMILY
               CALL "socket" USING BY VALUE 2 BY VALUE 1 BY VALUE 0
                        RETURNING HTTP-SRV-FD END-CALL
               CALL "setsockopt" USING BY VALUE HTTP-SRV-FD
                        BY VALUE 65535 BY VALUE 4
                        BY REFERENCE HTTP-OPTVAL BY VALUE 4
                        RETURNING HTTP-RC END-CALL
               CALL "bind" USING BY VALUE HTTP-SRV-FD
                        BY REFERENCE HTTP-SOCKADDR BY VALUE 16
                        RETURNING HTTP-RC END-CALL
           END-IF
           IF HTTP-RC NOT = 0
               DISPLAY "  ERROR: CANNOT BIND PORT " WS-HTTP-PORT
               EXIT PARAGRAPH
           END-IF
           CALL "listen" USING BY VALUE HTTP-SRV-FD BY VALUE 16
                    RETURNING HTTP-RC END-CALL
           DISPLAY "  * HTTP ENDPOINT LISTENING ON PORT " WS-HTTP-PORT
           PERFORM UNTIL 1 = 2
               CALL "accept" USING BY VALUE HTTP-SRV-FD
                        BY VALUE 0 BY VALUE 0
                        RETURNING HTTP-CONN-FD END-CALL
               IF HTTP-CONN-FD >= 0
                   MOVE SPACES TO HTTP-BUF
                   CALL "read" USING BY VALUE HTTP-CONN-FD
                            BY REFERENCE HTTP-BUF BY VALUE 8191
                            RETURNING HTTP-NREAD END-CALL
                   IF HTTP-NREAD > 0
                       PERFORM HTTP-DISPATCH
                   END-IF
                   CALL "close" USING BY VALUE HTTP-CONN-FD
                            RETURNING HTTP-RC END-CALL
               END-IF
           END-PERFORM.

      *> ------------------------------------------------------------------
      *> HTTP-DISPATCH: parse "METHOD /path HTTP..." and route it.
      *> ------------------------------------------------------------------
       HTTP-DISPATCH.
           MOVE SPACES TO HTTP-METHOD HTTP-PATH HTTP-BODY
      *>     method: characters up to the first space
           MOVE ZERO TO WS-TOKLEN
           MOVE 1 TO WS-PTR
           PERFORM UNTIL WS-PTR > 10
                          OR HTTP-BUF(WS-PTR : 1) = " "
               ADD 1 TO WS-TOKLEN
               MOVE HTTP-BUF(WS-PTR : 1) TO HTTP-METHOD(WS-TOKLEN : 1)
               ADD 1 TO WS-PTR
           END-PERFORM
      *>     path: characters up to the next space
           ADD 1 TO WS-PTR
           MOVE ZERO TO WS-TOKLEN
           PERFORM UNTIL WS-PTR > 8191
                          OR WS-TOKLEN >= 32
                          OR HTTP-BUF(WS-PTR : 1) = " "
               ADD 1 TO WS-TOKLEN
               MOVE HTTP-BUF(WS-PTR : 1) TO HTTP-PATH(WS-TOKLEN : 1)
               ADD 1 TO WS-PTR
           END-PERFORM
           EVALUATE TRUE
               WHEN HTTP-METHOD(1:3) = "GET" AND HTTP-PATH(1:6) = "/chain"
                   PERFORM HTTP-CHAIN
               WHEN HTTP-METHOD(1:3) = "GET" AND HTTP-PATH(1:5) = "/mine"
                   PERFORM HTTP-MINE
               WHEN HTTP-METHOD(1:4) = "POST"
                    AND HTTP-PATH(1:17) = "/transactions/new"
                   PERFORM HTTP-TXNEW
               WHEN HTTP-METHOD(1:3) = "GET"
                    AND HTTP-PATH(1:9) = "/validate"
                   PERFORM HTTP-VALIDATE
               WHEN HTTP-METHOD(1:3) = "GET"
                    AND HTTP-PATH(1:9) = "/balance/"
                   PERFORM HTTP-BALANCE
               WHEN OTHER
                   MOVE '{"error": "not found"}' TO HTTP-BODY
                   MOVE "HTTP/1.0 404 NOT FOUND" TO HTTP-STATUS-LINE
                   PERFORM HTTP-SEND
           END-EVALUATE.

      *> ==================================================================
      *> HTTP-CHAIN: serialise the whole chain, JSON.
      *> ==================================================================
       HTTP-CHAIN.
           MOVE SPACES TO HTTP-BODY
           MOVE 1 TO HTTP-RPTR
           STRING '{"length": ' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE WS-BLOCK-COUNT TO HTTP-BLEN-D
           STRING FUNCTION TRIM(HTTP-BLEN-X) DELIMITED BY SIZE
                  ', "blocks": [' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           PERFORM VARYING WS-I FROM 1 BY 1
                   UNTIL WS-I > WS-BLOCK-COUNT
               STRING '{"index": ' DELIMITED BY SIZE
                      INTO HTTP-BODY
                      WITH POINTER HTTP-RPTR
               END-STRING
               MOVE BLK-INDEX(WS-I) TO HTTP-NUM-D
               STRING FUNCTION TRIM(HTTP-NUM-X) DELIMITED BY SIZE
                      ', "timestamp": "' DELIMITED BY SIZE
                      INTO HTTP-BODY
                      WITH POINTER HTTP-RPTR
               END-STRING
               STRING FUNCTION TRIM(BLK-TIMESTAMP(WS-I)) DELIMITED BY SIZE
                      '", "proof": ' DELIMITED BY SIZE
                      INTO HTTP-BODY
                      WITH POINTER HTTP-RPTR
               END-STRING
               MOVE BLK-PROOF(WS-I) TO HTTP-NUM-D
               STRING FUNCTION TRIM(HTTP-NUM-X) DELIMITED BY SIZE
                      ', "previous_hash": "' DELIMITED BY SIZE
                      INTO HTTP-BODY
                      WITH POINTER HTTP-RPTR
               END-STRING
               STRING FUNCTION TRIM(BLK-PREV-HASH(WS-I)) DELIMITED BY SIZE
                      '", "hash": "' DELIMITED BY SIZE
                      INTO HTTP-BODY
                      WITH POINTER HTTP-RPTR
               END-STRING
               STRING FUNCTION TRIM(BLK-HASH(WS-I)) DELIMITED BY SIZE
                      '", "transactions": [' DELIMITED BY SIZE
                      INTO HTTP-BODY
                      WITH POINTER HTTP-RPTR
               END-STRING
               PERFORM VARYING WS-J FROM 1 BY 1
                       UNTIL WS-J > BLK-TX-COUNT(WS-I)
                   STRING '{"sender": "' DELIMITED BY SIZE
                          INTO HTTP-BODY
                          WITH POINTER HTTP-RPTR
                   END-STRING
                   STRING FUNCTION TRIM(BLK-TX-SENDER(WS-I, WS-J))
                          DELIMITED BY SIZE
                          '", "recipient": "' DELIMITED BY SIZE
                          INTO HTTP-BODY
                          WITH POINTER HTTP-RPTR
                   END-STRING
                   STRING FUNCTION TRIM(BLK-TX-RECIPIENT(WS-I, WS-J))
                          DELIMITED BY SIZE
                          '", "amount": ' DELIMITED BY SIZE
                          INTO HTTP-BODY
                          WITH POINTER HTTP-RPTR
                   END-STRING
                   MOVE BLK-TX-AMOUNT(WS-I, WS-J) TO HTTP-NUM-D
                   STRING FUNCTION TRIM(HTTP-NUM-X) DELIMITED BY SIZE
                          '}' DELIMITED BY SIZE
                          INTO HTTP-BODY
                          WITH POINTER HTTP-RPTR
                   END-STRING
                   IF WS-J < BLK-TX-COUNT(WS-I)
                       STRING ', ' DELIMITED BY SIZE
                              INTO HTTP-BODY
                              WITH POINTER HTTP-RPTR
                       END-STRING
                   END-IF
               END-PERFORM
               STRING ']' DELIMITED BY SIZE
                      INTO HTTP-BODY
                      WITH POINTER HTTP-RPTR
               END-STRING
               STRING '}' DELIMITED BY SIZE
                      INTO HTTP-BODY
                      WITH POINTER HTTP-RPTR
               END-STRING
               IF WS-I < WS-BLOCK-COUNT
                   STRING ', ' DELIMITED BY SIZE
                          INTO HTTP-BODY
                          WITH POINTER HTTP-RPTR
                   END-STRING
               END-IF
           END-PERFORM
           STRING ']}' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE "HTTP/1.0 200 OK" TO HTTP-STATUS-LINE
           PERFORM HTTP-SEND.

      *> ==================================================================
      *> HTTP-MINE: run proof-of-work, forge the block, return it.
      *> ==================================================================
       HTTP-MINE.
           PERFORM DO-MINE
           MOVE SPACES TO HTTP-BODY
           MOVE 1 TO HTTP-RPTR
           STRING '{"message": "New block forged", "index": '
                  DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE BLK-INDEX(WS-BLOCK-COUNT) TO HTTP-NUM-D
           STRING FUNCTION TRIM(HTTP-NUM-X) DELIMITED BY SIZE
                  ', "proof": ' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE BLK-PROOF(WS-BLOCK-COUNT) TO HTTP-NUM-D
           STRING FUNCTION TRIM(HTTP-NUM-X) DELIMITED BY SIZE
                  ', "previous_hash": "' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           STRING FUNCTION TRIM(BLK-PREV-HASH(WS-BLOCK-COUNT))
                  DELIMITED BY SIZE
                  '"}' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE "HTTP/1.0 200 OK" TO HTTP-STATUS-LINE
           PERFORM HTTP-SEND.

      *> ==================================================================
      *> HTTP-TXNEW: parse the POST body sender=&recipient=&amount=
      *> ==================================================================
       HTTP-TXNEW.
           PERFORM HTTP-FIND-BODY
           PERFORM PARSE-FORM-FIELDS
           IF WS-FORM-SENDER = SPACES
              OR WS-FORM-RECIPIENT = SPACES
              OR WS-FORM-AMOUNT = ZERO
               MOVE '{"error": "A parameter is missing on the request."}'
                    TO HTTP-BODY
               MOVE "HTTP/1.0 400 BAD REQUEST" TO HTTP-STATUS-LINE
               PERFORM HTTP-SEND
               EXIT PARAGRAPH
           END-IF
           IF WS-PENDING-COUNT >= 8
               MOVE '{"error": "Pending pool full, mine first."}'
                    TO HTTP-BODY
               MOVE "HTTP/1.0 400 BAD REQUEST" TO HTTP-STATUS-LINE
               PERFORM HTTP-SEND
               EXIT PARAGRAPH
           END-IF
           ADD 1 TO WS-PENDING-COUNT
           MOVE WS-FORM-SENDER    TO PEN-SENDER(WS-PENDING-COUNT)
           MOVE WS-FORM-RECIPIENT TO PEN-RECIPIENT(WS-PENDING-COUNT)
           MOVE WS-FORM-AMOUNT    TO PEN-AMOUNT(WS-PENDING-COUNT)
           COMPUTE WS-NEXT-BLK = WS-BLOCK-COUNT + 1
           MOVE SPACES TO HTTP-BODY
           MOVE 1 TO HTTP-RPTR
           STRING '{"message": "Transaction will be added to block '
                  DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE WS-NEXT-BLK TO HTTP-NUM-D
           STRING FUNCTION TRIM(HTTP-NUM-X) DELIMITED BY SIZE
                  '"}' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE "HTTP/1.0 200 OK" TO HTTP-STATUS-LINE
           PERFORM HTTP-SEND.

      *> ------------------------------------------------------------------
      *> HTTP-FIND-BODY: locate the blank line after the headers.
      *> ------------------------------------------------------------------
       HTTP-FIND-BODY.
           MOVE 1 TO WS-PTR
           MOVE "N" TO WS-FOUND-FLAG
           PERFORM UNTIL WS-PTR > 8188
                          OR WS-FOUND-FLAG = "Y"
               IF HTTP-BUF(WS-PTR : 4) = X"0D0A0D0A"
                   ADD 4 TO WS-PTR
                   MOVE "Y" TO WS-FOUND-FLAG
               ELSE
                   IF HTTP-BUF(WS-PTR : 2) = X"0A0A"
                       ADD 2 TO WS-PTR
                       MOVE "Y" TO WS-FOUND-FLAG
                   ELSE
                       ADD 1 TO WS-PTR
                   END-IF
               END-IF
           END-PERFORM
           IF WS-FOUND-FLAG NOT = "Y"
               MOVE 1 TO WS-PTR
           END-IF.

      *> ------------------------------------------------------------------
      *> PARSE-FORM-FIELDS: sender=...&recipient=...&amount=...
      *> ------------------------------------------------------------------
       PARSE-FORM-FIELDS.
           MOVE SPACES TO WS-FORM-SENDER WS-FORM-RECIPIENT
           MOVE ZERO TO WS-FORM-AMOUNT
      *>     start where the body begins (after the blank line)
           MOVE WS-PTR TO WS-FIELD-START
           PERFORM EXTRACT-FIELD-VALUE
           IF WS-FOUND-FLAG = "Y"
               MOVE WS-TOKEN(1:40) TO WS-FORM-SENDER
           END-IF
      *>     recipient
           PERFORM EXTRACT-FIELD-VALUE
           IF WS-FOUND-FLAG = "Y"
               MOVE WS-TOKEN(1:40) TO WS-FORM-RECIPIENT
           END-IF
      *>     amount
           PERFORM EXTRACT-FIELD-VALUE
           IF WS-FOUND-FLAG = "Y"
               MOVE WS-TOKEN(1:9) TO WS-HTTP-AMOUNT-X
               INSPECT WS-HTTP-AMOUNT-X REPLACING ALL " " BY "0"
               MOVE WS-HTTP-AMOUNT-X TO WS-FORM-AMOUNT
           END-IF.

      *> Extract the value of the next form field into WS-TOKEN, up to
      *> '&' or end of the body. WS-FIELD-START points at the field name.
       EXTRACT-FIELD-VALUE.
           MOVE "N" TO WS-FOUND-FLAG
           MOVE SPACES TO WS-TOKEN
           MOVE ZERO TO WS-TOKLEN
           MOVE WS-FIELD-START TO WS-PTR
      *>     skip to '='
           PERFORM UNTIL WS-PTR > 8180
                          OR HTTP-BUF(WS-PTR : 1) = "="
                          OR HTTP-BUF(WS-PTR : 1) = "&"
                          OR HTTP-BUF(WS-PTR : 1) = " "
                          OR HTTP-BUF(WS-PTR : 1) = X"0D"
                          OR HTTP-BUF(WS-PTR : 1) = X"0A"
               ADD 1 TO WS-PTR
           END-PERFORM
           IF HTTP-BUF(WS-PTR : 1) NOT = "="
               MOVE WS-PTR TO WS-FIELD-START
               EXIT PARAGRAPH
           END-IF
           ADD 1 TO WS-PTR
           PERFORM UNTIL WS-PTR > 8180
                          OR HTTP-BUF(WS-PTR : 1) = "&"
                          OR HTTP-BUF(WS-PTR : 1) = " "
                          OR HTTP-BUF(WS-PTR : 1) = X"0D"
                          OR HTTP-BUF(WS-PTR : 1) = X"0A"
               ADD 1 TO WS-TOKLEN
               MOVE HTTP-BUF(WS-PTR : 1) TO WS-TOKEN(WS-TOKLEN : 1)
               ADD 1 TO WS-PTR
           END-PERFORM
           IF WS-TOKLEN > 0
               MOVE "Y" TO WS-FOUND-FLAG
           END-IF
           IF HTTP-BUF(WS-PTR : 1) = "&"
               ADD 1 TO WS-PTR
           END-IF
           MOVE WS-PTR TO WS-FIELD-START.

      *> ==================================================================
      *> HTTP-VALIDATE
      *> ==================================================================
       HTTP-VALIDATE.
           PERFORM DO-VALIDATE
           IF WS-VALID-FLAG = "Y"
               MOVE '{"valid": true}' TO HTTP-BODY
           ELSE
               MOVE '{"valid": false}' TO HTTP-BODY
           END-IF
           MOVE "HTTP/1.0 200 OK" TO HTTP-STATUS-LINE
           PERFORM HTTP-SEND.

      *> ==================================================================
      *> HTTP-BALANCE: /balance/<name>
      *> ==================================================================
       HTTP-BALANCE.
           MOVE HTTP-PATH(10:23) TO WS-NAME
           INSPECT WS-NAME REPLACING ALL "/" BY " "
           PERFORM BALANCE-LOGIC
           MOVE SPACES TO HTTP-BODY
           MOVE 1 TO HTTP-RPTR
           STRING '{"account": "' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           STRING FUNCTION TRIM(WS-NAME) DELIMITED BY SIZE
                  '", "balance": ' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE WS-BALANCE TO HTTP-NUM-D
           STRING FUNCTION TRIM(HTTP-NUM-X) DELIMITED BY SIZE
                  '}' DELIMITED BY SIZE
                  INTO HTTP-BODY
                  WITH POINTER HTTP-RPTR
           END-STRING
           MOVE "HTTP/1.0 200 OK" TO HTTP-STATUS-LINE
           PERFORM HTTP-SEND.

      *> ------------------------------------------------------------------
      *> HTTP-SEND: headers + body out the socket.
      *> ------------------------------------------------------------------
       HTTP-SEND.
           COMPUTE HTTP-BLEN = FUNCTION LENGTH(FUNCTION TRIM(HTTP-BODY))
           MOVE HTTP-BLEN TO HTTP-BLEN-D
           MOVE 1 TO HTTP-RPTR
           STRING HTTP-STATUS-LINE DELIMITED BY SIZE
                  X"0D0A" DELIMITED BY SIZE
                  "Content-Type: application/json" DELIMITED BY SIZE
                  X"0D0A" DELIMITED BY SIZE
                  "Connection: close" DELIMITED BY SIZE
                  X"0D0A" DELIMITED BY SIZE
                  "Content-Length: " DELIMITED BY SIZE
                  HTTP-BLEN-D DELIMITED BY SIZE
                  X"0D0A0D0A" DELIMITED BY SIZE
                  HTTP-BODY DELIMITED BY SIZE
                  INTO HTTP-RESP
                  WITH POINTER HTTP-RPTR
           END-STRING
           COMPUTE HTTP-RC = HTTP-RPTR - 1
           CALL "write" USING BY VALUE HTTP-CONN-FD
                    BY REFERENCE HTTP-RESP BY VALUE HTTP-RC
                    RETURNING HTTP-NSENT END-CALL.

       SHA-256.
           PERFORM BD-PREP
           MOVE 1779033703 TO WS-HV(1)
           MOVE 3144134277 TO WS-HV(2)
           MOVE 1013904242 TO WS-HV(3)
           MOVE 2773480762 TO WS-HV(4)
           MOVE 1359893119 TO WS-HV(5)
           MOVE 2600822924 TO WS-HV(6)
           MOVE 528734635  TO WS-HV(7)
           MOVE 1541459225 TO WS-HV(8)
           PERFORM VARYING SH-OFF FROM 1 BY 64 UNTIL SH-OFF > BD-N
               PERFORM SHA-COMPRESS
           END-PERFORM
           PERFORM SHA-HEX.

      *> ------------------------------------------------------------------
      *> BD-PREP: pad the message per FIPS 180-4:
      *>   msg ++ 0x80 ++ zeros ++ 64-bit big-endian bit length
      *> The length goes in as real binary bytes (MSB first), hex text
      *> would be deliciously wrong.
       BD-PREP.
           IF WS-MSG-LEN < 1
               MOVE 1 TO WS-MSG-LEN
           END-IF
      *>     zero only the padding region; the message stays put
           COMPUTE BD-N = WS-MSG-LEN + 1
                   + FUNCTION MOD(55 - WS-MSG-LEN, 64) + 8
           COMPUTE BD-NP = WS-MSG-LEN + 1
           MOVE ALL X"00" TO WS-MSG(BD-NP : BD-N - WS-MSG-LEN)
           MOVE X"80" TO WS-MSG(BD-NP:1)
           COMPUTE WS-NUM = WS-MSG-LEN * 8
      *>     64-bit big-endian bit length; high word is always zero here
           COMPUTE WS-U = WS-NUM
           COMPUTE WS-LEN-B1 = WS-U / 16777216
           COMPUTE WS-LEN-B2 = FUNCTION MOD(WS-U / 65536, 256)
           COMPUTE WS-LEN-B3 = FUNCTION MOD(WS-U / 256, 256)
           COMPUTE WS-LEN-B4 = FUNCTION MOD(WS-U, 256)
           MOVE WS-LEN-B1 TO WS-LEN-NIB
           PERFORM LEN-BYTE-SLOT
           MOVE WS-LEN-X TO WS-MSG(BD-N - 3 : 1)
           MOVE WS-LEN-B2 TO WS-LEN-NIB
           PERFORM LEN-BYTE-SLOT
           MOVE WS-LEN-X TO WS-MSG(BD-N - 2 : 1)
           MOVE WS-LEN-B3 TO WS-LEN-NIB
           PERFORM LEN-BYTE-SLOT
           MOVE WS-LEN-X TO WS-MSG(BD-N - 1 : 1)
           MOVE WS-LEN-B4 TO WS-LEN-NIB
           PERFORM LEN-BYTE-SLOT
           MOVE WS-LEN-X TO WS-MSG(BD-N : 1).

      *> ------------------------------------------------------------------
      *> SHA-COMPRESS: one 64-byte block, 64 rounds.
      *> ------------------------------------------------------------------
       SHA-COMPRESS.
      *>     W(1..16) straight from the block, big-endian
           PERFORM VARYING SH-I FROM 1 BY 1 UNTIL SH-I > 16
               MOVE ZERO TO WS-W(SH-I)
               PERFORM VARYING SH-J FROM 1 BY 1 UNTIL SH-J > 4
                   MOVE WS-MSG(SH-OFF + (SH-I - 1) * 4 + SH-J - 1 : 1)
                     TO WS-CH
                   COMPUTE WS-BYTE-VAL = FUNCTION ORD(WS-CH) - 1
                   COMPUTE WS-W(SH-I) = WS-W(SH-I) * 256 + WS-BYTE-VAL
               END-PERFORM
           END-PERFORM
      *>     W(17..64)
           PERFORM VARYING SH-I FROM 17 BY 1 UNTIL SH-I > 64
               MOVE WS-W(SH-I - 15) TO WS-TA
               PERFORM ROTR7
               MOVE WS-RT TO WS-TB
               MOVE WS-W(SH-I - 15) TO WS-TA
               PERFORM ROTR18
               MOVE WS-RT TO WS-TX
               COMPUTE WS-TB = WS-TB B-XOR WS-TX
               MOVE WS-W(SH-I - 15) TO WS-TA
               PERFORM SHR3
               COMPUTE WS-T1 = WS-TB B-XOR WS-RT
               MOVE WS-T1 TO WS-S0
               MOVE WS-W(SH-I - 2) TO WS-TA
               PERFORM ROTR17
               MOVE WS-RT TO WS-TB
               MOVE WS-W(SH-I - 2) TO WS-TA
               PERFORM ROTR19
               MOVE WS-RT TO WS-TX
               COMPUTE WS-TB = WS-TB B-XOR WS-TX
               MOVE WS-W(SH-I - 2) TO WS-TA
               PERFORM SHR10
               COMPUTE WS-T1 = WS-TB B-XOR WS-RT
               MOVE WS-T1 TO WS-S1
               MOVE WS-W(SH-I - 16) TO WS-A32
               MOVE WS-S0 TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-T1
               MOVE WS-T1 TO WS-A32
               MOVE WS-W(SH-I - 7) TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-T1
               MOVE WS-T1 TO WS-A32
               MOVE WS-S1 TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-W(SH-I)
           END-PERFORM
      *>     init round registers
           MOVE WS-HV(1) TO WS-RA
           MOVE WS-HV(2) TO WS-RB
           MOVE WS-HV(3) TO WS-RC
           MOVE WS-HV(4) TO WS-RD
           MOVE WS-HV(5) TO WS-RE
           MOVE WS-HV(6) TO WS-RF
           MOVE WS-HV(7) TO WS-RG
           MOVE WS-HV(8) TO WS-RH
      *>     64 rounds
           PERFORM VARYING SH-J FROM 1 BY 1 UNTIL SH-J > 64
               MOVE WS-RE TO WS-TA
               PERFORM ROTR6
               MOVE WS-RT TO WS-TB
               MOVE WS-RE TO WS-TA
               PERFORM ROTR11
               MOVE WS-RT TO WS-TX
               COMPUTE WS-TB = WS-TB B-XOR WS-TX
               MOVE WS-RE TO WS-TA
               PERFORM ROTR25
               COMPUTE WS-S1 = WS-TB B-XOR WS-RT
               COMPUTE WS-TC = WS-RE B-AND WS-RF
               COMPUTE WS-TD = WS-RE B-XOR WS-ONES
               COMPUTE WS-TD = WS-TD B-AND WS-RG
               COMPUTE WS-CHV = WS-TC B-OR WS-TD
               MOVE WS-RH TO WS-A32
               MOVE WS-S1 TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-T1
               MOVE WS-T1 TO WS-A32
               MOVE WS-CHV TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-T1
               MOVE WS-T1 TO WS-A32
               MOVE WS-KVAL(SH-J) TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-T1
               MOVE WS-T1 TO WS-A32
               MOVE WS-W(SH-J) TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-T1
               MOVE WS-RA TO WS-TA
               PERFORM ROTR2
               MOVE WS-RT TO WS-TB
               MOVE WS-RA TO WS-TA
               PERFORM ROTR13
               MOVE WS-RT TO WS-TX
               COMPUTE WS-TB = WS-TB B-XOR WS-TX
               MOVE WS-RA TO WS-TA
               PERFORM ROTR22
               COMPUTE WS-S0 = WS-TB B-XOR WS-RT
               COMPUTE WS-TC = WS-RA B-AND WS-RB
               COMPUTE WS-TD = WS-RA B-AND WS-RC
               COMPUTE WS-TE = WS-RB B-AND WS-RC
               COMPUTE WS-TF = WS-TC B-OR WS-TD
               COMPUTE WS-MAJ = WS-TF B-OR WS-TE
               MOVE WS-S0 TO WS-A32
               MOVE WS-MAJ TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-T2
      *>         the shuffle: h=g g=f f=e e=d+t1 d=c c=b b=a a=t1+t2
               MOVE WS-RG TO WS-RH
               MOVE WS-RF TO WS-RG
               MOVE WS-RE TO WS-RF
               MOVE WS-RD TO WS-A32
               MOVE WS-T1 TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-RE
               MOVE WS-RC TO WS-RD
               MOVE WS-RB TO WS-RC
               MOVE WS-RA TO WS-RB
               MOVE WS-T1 TO WS-A32
               MOVE WS-T2 TO WS-B32
               PERFORM ADD32
               MOVE WS-SUM TO WS-RA
           END-PERFORM
      *>     fold back into state
           MOVE WS-HV(1) TO WS-A32
           MOVE WS-RA TO WS-B32
           PERFORM ADD32
           MOVE WS-SUM TO WS-HV(1)
           MOVE WS-HV(2) TO WS-A32
           MOVE WS-RB TO WS-B32
           PERFORM ADD32
           MOVE WS-SUM TO WS-HV(2)
           MOVE WS-HV(3) TO WS-A32
           MOVE WS-RC TO WS-B32
           PERFORM ADD32
           MOVE WS-SUM TO WS-HV(3)
           MOVE WS-HV(4) TO WS-A32
           MOVE WS-RD TO WS-B32
           PERFORM ADD32
           MOVE WS-SUM TO WS-HV(4)
           MOVE WS-HV(5) TO WS-A32
           MOVE WS-RE TO WS-B32
           PERFORM ADD32
           MOVE WS-SUM TO WS-HV(5)
           MOVE WS-HV(6) TO WS-A32
           MOVE WS-RF TO WS-B32
           PERFORM ADD32
           MOVE WS-SUM TO WS-HV(6)
           MOVE WS-HV(7) TO WS-A32
           MOVE WS-RG TO WS-B32
           PERFORM ADD32
           MOVE WS-SUM TO WS-HV(7)
           MOVE WS-HV(8) TO WS-A32
           MOVE WS-RH TO WS-B32
           PERFORM ADD32
           MOVE WS-SUM TO WS-HV(8).

      *> ------------------------------------------------------------------
      *> SHA-HEX: state words to 64 hex characters
      *> ------------------------------------------------------------------
       SHA-HEX.
           MOVE 1 TO SH-HPTR
           PERFORM VARYING SH-I FROM 1 BY 1 UNTIL SH-I > 8
               MOVE WS-HV(SH-I) TO WS-NUM
               PERFORM VARYING SH-NK FROM 1 BY 1 UNTIL SH-NK > 8
                   COMPUTE SH-EXP = 8 - SH-NK
                   COMPUTE SH-DIV = 1
                   PERFORM SH-EXP TIMES
                       COMPUTE SH-DIV = SH-DIV * 16
                   END-PERFORM
                   COMPUTE WS-Q = WS-NUM / SH-DIV
                   COMPUTE WS-NIBV = FUNCTION MOD(WS-Q, 16)
                   MOVE WS-HEX(WS-NIBV + 1 : 1)
                     TO WS-DIGEST-HEX(SH-HPTR:1)
                   ADD 1 TO SH-HPTR
               END-PERFORM
           END-PERFORM.

      *> ------------------------------------------------------------------
      *> HEX8-TAIL: WS-NUM to 8 hex chars in WS-HEX8 (big-endian)
      *> ------------------------------------------------------------------
       HEX8-TAIL.
           MOVE SPACES TO WS-HEX8
           PERFORM VARYING SH-NK FROM 8 BY -1 UNTIL SH-NK < 1
               COMPUTE SH-EXP = 8 - SH-NK
               COMPUTE SH-DIV = 1
               PERFORM SH-EXP TIMES
                   COMPUTE SH-DIV = SH-DIV * 16
               END-PERFORM
               COMPUTE WS-Q = WS-NUM / SH-DIV
               COMPUTE WS-NIBV = FUNCTION MOD(WS-Q, 16)
               MOVE WS-HEX(WS-NIBV + 1 : 1) TO WS-HEX8(SH-NK:1)
           END-PERFORM.

      *> ------------------------------------------------------------------
      *> ADD32: WS-A32 + WS-B32 mod 2**32 -> WS-SUM
      *> ------------------------------------------------------------------
       ADD32.
           COMPUTE WS-SUM = WS-A32 + WS-B32
           IF WS-SUM >= 4294967296
               COMPUTE WS-SUM = WS-SUM - 4294967296
           END-IF.

      *> ------------------------------------------------------------------
      *> ROTR-DO: rotate WS-TA right by WS-ROT-N bits -> WS-RT
      *>
      *> Implemented as (x >> n) OR (x << (32-n)) into a 32-bit target;
      *> the OR lands in a 9(9) COMP-5 so the mod-2**32 wrap is free.
      *> ------------------------------------------------------------------
       ROTR-DO.
           COMPUTE WS-RTT = WS-TA B-SHIFT-R WS-ROT-N
           COMPUTE WS-RTS = WS-TA B-SHIFT-L (32 - WS-ROT-N)
           COMPUTE WS-RT = WS-RTS B-OR WS-RTT.

      *> shift right (no wraparound)
       SHR-DO.
           COMPUTE WS-RT = WS-TA B-SHIFT-R WS-ROT-N.

      *> named wrappers; WS-TA holds the input, WS-RT the result
       ROTR2.
           MOVE 2 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR6.
           MOVE 6 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR7.
           MOVE 7 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR11.
           MOVE 11 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR13.
           MOVE 13 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR18.
           MOVE 18 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR22.
           MOVE 22 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR25.
           MOVE 25 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR17.
           MOVE 17 TO WS-ROT-N
           PERFORM ROTR-DO.

       ROTR19.
           MOVE 19 TO WS-ROT-N
           PERFORM ROTR-DO.

       SHR10.
           MOVE 10 TO WS-ROT-N
           PERFORM SHR-DO.

       SHR3.
           MOVE 3 TO WS-ROT-N
           PERFORM SHR-DO.

       SHR25.
           MOVE 25 TO WS-ROT-N
           PERFORM SHR-DO.
