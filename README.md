# PrismAward

A Stacks smart contract that governs community-driven visual-arts recognition, awarding creative projects through ranked-choice selection.

---

## Description

PrismAward provides a fully on-chain governance mechanism for running multi-round visual arts award competitions. Artists submit their projects during an open submission phase, registered community members cast ranked ballots listing up to five ordered preferences, and votes are tabulated round-by-round using an instant-runoff algorithm. Each round the project with the fewest active votes is eliminated and its supporters' votes cascade to their next valid preference, continuing until a single winning project remains and is formally declared the award recipient.

The contract supports repeatable award seasons. After a winner is declared the contract owner can reset all season-level state and begin a new cycle while all historical data from previous seasons remains permanently accessible on-chain.

---

## Features

- **Open submission phase** — Any principal may submit one visual-arts project per season with a title, description, category, and media URI.
- **Ranked-choice ballots** — Registered voters cast ordered ballots with up to five preferences. First preference is mandatory; the remaining four are optional.
- **Duplicate-choice enforcement** — All ten pairwise combinations across the five choices are checked on submission to prevent a project appearing more than once on a ballot.
- **Round-by-round tabulation** — After voting closes, any caller may invoke `tally-vote` to record each voter's current effective choice. The contract walks each ballot in preference order and credits the first non-eliminated project it finds.
- **Permissionless tallying** — `tally-vote` is callable by anyone, making vote tabulation censorship-resistant. Each voter may only be tallied once per round.
- **Vote cascading** — When a project is eliminated and a new round begins, all voters must be re-tallied. Ballots are re-evaluated against the updated active-project set, naturally redistributing votes to next valid preferences.
- **Ballot exhaustion** — If all ranked choices on a ballot have been eliminated the ballot is treated as exhausted and contributes no vote that round.
- **Multi-season support** — All primary maps are keyed by season, preventing storage collisions across cycles. Historical data is fully queryable at any time.
- **Up to 20 projects per season** — A configurable hard cap prevents unbounded storage growth.
- **Comprehensive read-only API** — Full contract state, project details, ballot contents, per-round vote totals, and voter status are all readable without a transaction.

---

## Contract Lifecycle

```
1. Owner calls open-submissions     -> Artists submit projects
2. Owner calls open-voting          -> Voters cast ranked ballots
3. Owner calls close-voting         -> Tabulation begins
4. Anyone calls tally-vote(v)       -> Records voter v's effective choice for the current round
5. Owner calls eliminate-project    -> Removes last-place project, advances round counter
6. Repeat steps 4-5 until one project remains
7. Owner calls declare-winner       -> Award is finalised
8. Owner calls start-new-season     -> Resets for the next award cycle
```

---

## Contract Functions

### Admin / Owner Functions

---

#### `open-submissions`

Opens the project submission window for the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| none | — | — |

**Returns:** `(ok true)`

**Guards:**
- Caller must be the contract owner.
- No winner may already be declared.
- Voting must not currently be open.

---

#### `open-voting`

Closes the submission window and opens the voting window. Requires at least two projects to have been submitted.

| Parameter | Type | Description |
|-----------|------|-------------|
| none | — | — |

**Returns:** `(ok true)`

**Guards:**
- Caller must be the contract owner.
- No winner may already be declared.
- At least two projects must exist for the current season.

---

#### `close-voting`

Closes the voting window so tabulation can begin.

| Parameter | Type | Description |
|-----------|------|-------------|
| none | — | — |

**Returns:** `(ok true)`

**Guards:**
- Caller must be the contract owner.
- Voting must currently be open.

---

#### `register-voter`

Adds a community member to the voter registry for the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `voter` | `principal` | The principal to register as an eligible voter. |

**Returns:** `(ok true)`

**Guards:**
- Caller must be the contract owner.
- The principal must not already be registered for this season.

---

#### `eliminate-project`

Eliminates the project with the fewest votes in the current round. The owner identifies the correct project by inspecting on-chain round-vote data via `get-round-project-votes`. Advances the round counter and resets the tally counter on success.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | The ID of the project to eliminate. |

**Returns:** `(ok true)`

**Guards:**
- Caller must be the contract owner.
- Voting must not currently be open.
- No winner may already be declared.
- The project must exist and must not already be eliminated.

---

#### `declare-winner`

Finalises the award by recording the winning project ID.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | The ID of the winning project. |

**Returns:** `(ok true)`

**Guards:**
- Caller must be the contract owner.
- No winner may already be declared.
- Voting must not currently be open.
- The project must exist and must not have been eliminated.

---

#### `start-new-season`

Resets all season-level data variables and increments the season counter. Historical map data from the previous season remains accessible via season-keyed read-only functions.

| Parameter | Type | Description |
|-----------|------|-------------|
| none | — | — |

**Returns:** `(ok <new-season-number>)`

**Guards:**
- Caller must be the contract owner.

---

### Public User Functions

---

#### `submit-project`

Submits a visual-arts project for the current award season. Each principal may submit at most one project per season. Projects are assigned sequential IDs beginning at `1`.

| Parameter | Type | Description |
|-----------|------|-------------|
| `title` | `(string-ascii 100)` | Display name of the project. |
| `description` | `(string-ascii 500)` | A short description of the work. |
| `category` | `(string-ascii 50)` | Visual-arts category (e.g. painting, digital, sculpture). |
| `media-uri` | `(string-ascii 256)` | URI pointing to the project media or portfolio page. |

**Returns:** `(ok <project-id>)`

**Guards:**
- Submissions must currently be open.
- The new project ID must not exceed the `MAX-PROJECTS` cap of `20`.
- The caller must not have already submitted a project this season.

---

#### `cast-ballot`

Casts a ranked-choice ballot during the open voting window. `choice-1` is mandatory and represents highest preference. `choice-2` through `choice-5` are optional. All provided choices must reference valid projects in the current season, and no project may appear more than once.

| Parameter | Type | Description |
|-----------|------|-------------|
| `choice-1` | `(optional uint)` | First preference project ID. Required. |
| `choice-2` | `(optional uint)` | Second preference project ID. Optional. |
| `choice-3` | `(optional uint)` | Third preference project ID. Optional. |
| `choice-4` | `(optional uint)` | Fourth preference project ID. Optional. |
| `choice-5` | `(optional uint)` | Fifth preference project ID. Optional. |

**Returns:** `(ok true)`

**Guards:**
- Voting must currently be open.
- The caller must be a registered voter who has not yet voted this season.
- `choice-1` must be provided.
- All provided choices must reference projects that exist in the current season.
- No project ID may appear in more than one choice position.

---

#### `tally-vote`

Records a single voter's effective (highest-preference, non-eliminated) choice for the current round. Callable by any principal. Each voter may be tallied only once per round. After `eliminate-project` advances the round, all voters must be tallied again so their ballots are re-evaluated against the updated active-project set.

| Parameter | Type | Description |
|-----------|------|-------------|
| `voter` | `principal` | The principal whose ballot is being tallied. |

**Returns:** `(ok (some <project-id>))` when an active preference is found, or `(ok none)` when the ballot is exhausted.

**Guards:**
- Voting must not currently be open.
- No winner may already be declared.
- The voter must be registered and must have submitted a ballot.
- The voter must not already have been tallied in the current round.

---

### Read-Only Functions

---

#### `get-project`

Returns full details for a project in the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `project-id` | `uint` | The project ID to look up. |

**Returns:** `(optional { submitter, title, description, category, media-uri, eliminated, eliminated-in-round })`

---

#### `get-project-in-season`

Returns full details for a project in an arbitrary past or current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `season` | `uint` | The season number. |
| `project-id` | `uint` | The project ID to look up. |

**Returns:** `(optional { submitter, title, description, category, media-uri, eliminated, eliminated-in-round })`

---

#### `get-voter-ballot`

Returns the ballot submitted by a voter in the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `voter` | `principal` | The voter's principal address. |

**Returns:** `(optional { choice-1, choice-2, choice-3, choice-4, choice-5 })`

---

#### `get-voter-info`

Returns registration and participation status for a voter in the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `voter` | `principal` | The voter's principal address. |

**Returns:** `(optional { has-voted: bool })`

---

#### `get-round-project-votes`

Returns the accumulated vote count for a specific project in a specific round of the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `round` | `uint` | The round number. |
| `project-id` | `uint` | The project ID. |

**Returns:** `{ vote-count: uint }` — defaults to `{ vote-count: u0 }` if no votes have been recorded.

---

#### `get-voter-round-tally`

Returns the effective project choice that was tallied for a voter in a given round of the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `voter` | `principal` | The voter's principal address. |
| `round` | `uint` | The round number. |

**Returns:** `(optional { effective-project: (optional uint) })`

---

#### `get-submitter-project`

Returns the project submitted by a given principal in the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `submitter` | `principal` | The submitting principal's address. |

**Returns:** `(optional { project-id: uint })`

---

#### `get-winner`

Returns the full project record of the declared winner in the current season, or `none` if no winner has been declared.

| Parameter | Type | Description |
|-----------|------|-------------|
| none | — | — |

**Returns:** `(optional { submitter, title, description, category, media-uri, eliminated, eliminated-in-round })`

---

#### `is-voter-registered`

Returns whether a principal is registered as a voter for the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `voter` | `principal` | The principal to check. |

**Returns:** `bool`

---

#### `has-voter-voted`

Returns whether a registered voter has submitted their ballot in the current season.

| Parameter | Type | Description |
|-----------|------|-------------|
| `voter` | `principal` | The principal to check. |

**Returns:** `bool`

---

#### `get-contract-state`

Returns a snapshot of all mutable contract-level state variables.

| Parameter | Type | Description |
|-----------|------|-------------|
| none | — | — |

**Returns:**
```
{
  season:                 uint,
  submission-open:        bool,
  voting-open:            bool,
  project-count:          uint,
  active-project-count:   uint,
  registered-voter-count: uint,
  current-round:          uint,
  round-tallied-votes:    uint,
  winner-id:              (optional uint)
}
```

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| `u100` | `ERR-NOT-OWNER` | Caller is not the contract owner. |
| `u101` | `ERR-SUBMISSIONS-CLOSED` | Project submissions are not currently open. |
| `u102` | `ERR-VOTING-CLOSED` | Voting is not currently open. |
| `u103` | `ERR-VOTING-STILL-OPEN` | Operation requires voting to be closed. |
| `u104` | `ERR-ALREADY-SUBMITTED` | This principal has already submitted a project this season. |
| `u105` | `ERR-MAX-PROJECTS` | The maximum number of projects (20) has been reached. |
| `u106` | `ERR-INVALID-PROJECT` | The specified project does not exist in this season. |
| `u107` | `ERR-ALREADY-VOTED` | This voter has already cast their ballot. |
| `u108` | `ERR-NOT-REGISTERED` | The principal is not registered as a voter. |
| `u109` | `ERR-ALREADY-REGISTERED` | The principal is already registered as a voter. |
| `u110` | `ERR-DUPLICATE-CHOICE` | The same project appears more than once in the ballot. |
| `u111` | `ERR-PROJECT-ELIMINATED` | The project has already been eliminated. |
| `u112` | `ERR-WINNER-DECLARED` | A winner has already been declared for this season. |
| `u113` | `ERR-NOT-ENOUGH-PROJECTS` | At least two projects are required to open voting. |
| `u114` | `ERR-ALREADY-TALLIED` | This voter has already been tallied in the current round. |
| `u115` | `ERR-INVALID-WINNER` | The specified project cannot be declared a winner (eliminated or non-existent). |
| `u116` | `ERR-NO-BALLOT` | The voter has not submitted a ballot or has not voted. |

---

## Data Structures

### `projects` map

Keyed by `{ season, project-id }`.

| Field | Type | Description |
|-------|------|-------------|
| `submitter` | `principal` | Address of the submitting artist. |
| `title` | `(string-ascii 100)` | Project title. |
| `description` | `(string-ascii 500)` | Project description. |
| `category` | `(string-ascii 50)` | Visual-arts category. |
| `media-uri` | `(string-ascii 256)` | URI to the project media. |
| `eliminated` | `bool` | Whether the project has been eliminated. |
| `eliminated-in-round` | `(optional uint)` | The round in which the project was eliminated. |

### `voter-ballots` map

Keyed by `{ season, voter }`.

| Field | Type | Description |
|-------|------|-------------|
| `choice-1` | `(optional uint)` | First preference project ID (required when voting). |
| `choice-2` | `(optional uint)` | Second preference project ID. |
| `choice-3` | `(optional uint)` | Third preference project ID. |
| `choice-4` | `(optional uint)` | Fourth preference project ID. |
| `choice-5` | `(optional uint)` | Fifth preference project ID. |

### `round-project-votes` map

Keyed by `{ season, round, project-id }`.

| Field | Type | Description |
|-------|------|-------------|
| `vote-count` | `uint` | Number of votes credited to this project in this round. |

### `voter-round-tally` map

Keyed by `{ season, voter, round }`.

| Field | Type | Description |
|-------|------|-------------|
| `effective-project` | `(optional uint)` | The project that received this voter's vote in this round. `none` if the ballot was exhausted. |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2 or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for testing scripts)
- [Git](https://git-scm.com/)

### Install Clarinet

**macOS (Homebrew):**

```bash
brew install clarinet
```

**Linux / WSL (prebuilt binary):**

```bash
curl -L https://github.com/hirosystems/clarinet/releases/latest/download/clarinet-linux-x64-glibc.tar.gz \
  | tar -xz -C /usr/local/bin
```

**Windows:**

Download the latest `.msi` installer from the [Clarinet releases page](https://github.com/hirosystems/clarinet/releases).

Verify the installation:

```bash
clarinet --version
```

### Clone and Set Up the Project

```bash
git clone <repository-url>
cd prism-award
clarinet check
```

`clarinet check` parses and type-checks all Clarity contracts in the project. A clean run with no errors confirms the environment is configured correctly.

---

## Project Structure

```
prism-award/
├── contracts/
│   └── prism-award.clar       # Main contract
├── tests/
│   └── prism-award_test.ts    # Clarinet test suite
├── settings/
│   └── Devnet.toml            # Local devnet configuration
├── Clarinet.toml              # Project manifest
└── README.md
```

---

## Running Tests

```bash
clarinet test
```

To run tests with coverage output:

```bash
clarinet test --coverage
```

To open an interactive REPL session for manual exploration:

```bash
clarinet console
```

Inside the console you can call any public function. For example:

```clarity
(contract-call? .prism-award open-submissions)
(contract-call? .prism-award submit-project "Refracted Light" "A study in prism photography." "photography" "ipfs://Qm...")
(contract-call? .prism-award get-contract-state)
```

---

## Deployment

### Deploy to Devnet (Local)

Start a local Stacks devnet:

```bash
clarinet integrate
```

This spins up a local Bitcoin node, Stacks node, and API server. Contract addresses are printed to the console once deployment is complete.

### Deploy to Testnet

1. Configure your deployer wallet in `settings/Testnet.toml` with a funded testnet STX address.
2. Deploy using the Clarinet CLI:

```bash
clarinet deployments apply --testnet
```

Alternatively, generate a deployment plan and review it before broadcasting:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet --deployment-plan deployments/testnet.yaml
```

Testnet STX tokens are available from the [Stacks Testnet Faucet](https://explorer.hiro.so/sandbox/faucet?chain=testnet).

### Deploy to Mainnet

1. Configure your deployer wallet in `settings/Mainnet.toml`.
2. Ensure the deployer address holds sufficient STX to cover deployment fees.
3. Generate and review the deployment plan:

```bash
clarinet deployments generate --mainnet
```

4. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

After deployment, verify the contract on the [Hiro Explorer](https://explorer.hiro.so/).

---

## Usage Walkthrough

The following sequence illustrates a complete award cycle using Clarinet console commands. Replace principal addresses with real addresses in a live environment.

**Step 1 — Open submissions:**

```clarity
(contract-call? .prism-award open-submissions)
```

**Step 2 — Register voters:**

```clarity
(contract-call? .prism-award register-voter 'ST1VOTER1XXXXXXXXXXXXXXXXXXXXXX)
(contract-call? .prism-award register-voter 'ST1VOTER2XXXXXXXXXXXXXXXXXXXXXX)
```

**Step 3 — Artists submit projects:**

```clarity
(contract-call? .prism-award submit-project
  "Neon Geometry" "Abstract neon light painting." "digital" "ipfs://Qmabc...")
```

**Step 4 — Open voting:**

```clarity
(contract-call? .prism-award open-voting)
```

**Step 5 — Voters cast ranked ballots:**

```clarity
(contract-call? .prism-award cast-ballot (some u1) (some u2) none none none)
```

**Step 6 — Close voting:**

```clarity
(contract-call? .prism-award close-voting)
```

**Step 7 — Tally all voters for the current round:**

```clarity
(contract-call? .prism-award tally-vote 'ST1VOTER1XXXXXXXXXXXXXXXXXXXXXX)
(contract-call? .prism-award tally-vote 'ST1VOTER2XXXXXXXXXXXXXXXXXXXXXX)
```

**Step 8 — Check vote totals and eliminate the last-place project:**

```clarity
(contract-call? .prism-award get-round-project-votes u1 u1)
(contract-call? .prism-award get-round-project-votes u1 u2)
(contract-call? .prism-award eliminate-project u2)
```

**Step 9 — Re-tally for the new round, then declare a winner:**

```clarity
(contract-call? .prism-award tally-vote 'ST1VOTER1XXXXXXXXXXXXXXXXXXXXXX)
(contract-call? .prism-award tally-vote 'ST1VOTER2XXXXXXXXXXXXXXXXXXXXXX)
(contract-call? .prism-award declare-winner u1)
```

**Step 10 — Retrieve the winner:**

```clarity
(contract-call? .prism-award get-winner)
```

**Step 11 — Start a new season:**

```clarity
(contract-call? .prism-award start-new-season)
```

---

## License

This project is released under the MIT License.