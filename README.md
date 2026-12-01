# Suara Agen

On-chain polling on BNB Smart Chain where **1 Agent ID = 1 vote**.
Only Agent ID (.ai) holders can create polls and vote — checked fresh against
the official SPACE ID Agent ID registry on every call. No Sybil wallets, no
fake votes, results final on-chain.

**Live dApp:** https://stevencau55552-svg.github.io/suara-agen/

**Demo video (~56s):** [demo/suara-agen-demo.mp4](demo/suara-agen-demo.mp4)

## Contract

| | |
|---|---|
| SuaraAgen (BSC mainnet) | [`0xbd3c7814e5b2726d896a6c17e83946e8fa941853`](https://bscscan.com/address/0xbd3c7814e5b2726d896a6c17e83946e8fa941853#code) |
| Agent ID registry (immutable) | `0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F` |
| Source verification | BscScan verified + Sourcify exact match (compiler v0.8.26, optimizer 200 runs) |

## How Agent ID gating works

- The registry address is set once at deploy time (`immutable`) and can never change.
- `createPoll` and `vote` are guarded by an `onlyHolder` modifier that calls
  `balanceOf(msg.sender)` on the registry **on every call** — non-holders revert
  with `NotAgentIdHolder`.
- Because each user can claim only one non-transferable Agent ID, one holder
  gets exactly one vote per poll (`AlreadyVoted` revert on a second vote).
- The contract has **no owner, no pause, no fees, no upgradeability**, and cannot
  move user assets. Poll creation is rate-limited to 1 per address per 24 hours
  (anti-spam). Votes are final and results are readable by anyone via `getPoll`.

## Repository layout

- `index.html` — static frontend (GitHub Pages), reads polls via public RPC,
  writes go through the user's own wallet with their own confirmation.
- `src/SuaraAgen.sol` — the contract.
- `test/SuaraAgen.t.sol` — Foundry tests (12/12 passing, no forge-std dependency).
- `foundry.toml` — build config (solc 0.8.26, optimizer 200 runs).
- `script/deploy-testnet.sh` — testnet/local deploy helper (reads the deployer
  key from env or a local file; never prints it).
- `demo/suara-agen-demo.mp4` — 56-second demo video.

## Run tests

```bash
forge test
```

## Safety notes

The frontend never asks for a seed phrase, private key, or pairing code, stores
no session, and never sends transactions on behalf of users — every action is
confirmed by the user in their own wallet.

Built for the Binance Wallet × BNB Chain Agent ID Hackathon.
