;; title: PrismAward
;; version: 1.0.0
;; summary: Community-driven visual arts recognition with ranked-choice voting
;; description:
;;   PrismAward governs community-driven visual-arts recognition, awarding creative
;;   projects through ranked-choice selection. Artists submit projects during an open
;;   submission phase; registered community members cast ranked ballots (up to 5
;;   preferences). Votes are tabulated round-by-round -- each round the project with
;;   the fewest active votes is eliminated and its supporters' votes cascade to their
;;   next valid preference -- until a single winner emerges.
;;
;; Lifecycle:
;;   1. Owner calls open-submissions  -> artists submit projects
;;   2. Owner calls open-voting       -> voters cast ranked ballots
;;   3. Owner calls close-voting      -> tabulation begins
;;   4. Anyone calls tally-vote(v)    -> records voter v's effective choice for the round
;;   5. Owner calls eliminate-project -> removes last-place project, advances round
;;   6. Repeat 4-5 until one project remains
;;   7. Owner calls declare-winner    -> award is finalised
;;   8. Owner calls start-new-season  -> resets for the next award cycle

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-PROJECTS u20)

;; Error codes
(define-constant ERR-NOT-OWNER           (err u100))
(define-constant ERR-SUBMISSIONS-CLOSED  (err u101))
(define-constant ERR-VOTING-CLOSED       (err u102))
(define-constant ERR-VOTING-STILL-OPEN   (err u103))
(define-constant ERR-ALREADY-SUBMITTED   (err u104))
(define-constant ERR-MAX-PROJECTS        (err u105))
(define-constant ERR-INVALID-PROJECT     (err u106))
(define-constant ERR-ALREADY-VOTED       (err u107))
(define-constant ERR-NOT-REGISTERED      (err u108))
(define-constant ERR-ALREADY-REGISTERED  (err u109))
(define-constant ERR-DUPLICATE-CHOICE    (err u110))
(define-constant ERR-PROJECT-ELIMINATED  (err u111))
(define-constant ERR-WINNER-DECLARED     (err u112))
(define-constant ERR-NOT-ENOUGH-PROJECTS (err u113))
(define-constant ERR-ALREADY-TALLIED     (err u114))
(define-constant ERR-INVALID-WINNER      (err u115))
(define-constant ERR-NO-BALLOT           (err u116))

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var submission-open        bool         false)
(define-data-var voting-open            bool         false)
(define-data-var project-count          uint         u0)
(define-data-var active-project-count   uint         u0)
(define-data-var registered-voter-count uint         u0)
(define-data-var current-round          uint         u1)
(define-data-var award-season           uint         u1)
(define-data-var round-tallied-votes    uint         u0)
(define-data-var winner-id              (optional uint) none)

;; ============================================================
;; Data Maps   (all primary maps are keyed by season to support
;;              multiple award cycles without storage collisions)
;; ============================================================

;; Visual-arts project registry
(define-map projects
  { season: uint, project-id: uint }
  {
    submitter:          principal,
    title:              (string-ascii 100),
    description:        (string-ascii 500),
    category:           (string-ascii 50),
    media-uri:          (string-ascii 256),
    eliminated:         bool,
    eliminated-in-round: (optional uint)
  }
)

;; Enforce one submission per principal per season
(define-map submitter-to-project
  { season: uint, submitter: principal }
  { project-id: uint }
)

;; Registered voters
(define-map registered-voters
  { season: uint, voter: principal }
  { has-voted: bool }
)

;; Ranked-choice ballots -- up to 5 ordered preferences
(define-map voter-ballots
  { season: uint, voter: principal }
  {
    choice-1: (optional uint),
    choice-2: (optional uint),
    choice-3: (optional uint),
    choice-4: (optional uint),
    choice-5: (optional uint)
  }
)

;; Accumulated vote totals per project per round
(define-map round-project-votes
  { season: uint, round: uint, project-id: uint }
  { vote-count: uint }
)

;; Records the effective choice tallied for a voter in a given round,
;; and prevents the same voter being counted twice in the same round.
(define-map voter-round-tally
  { season: uint, voter: principal, round: uint }
  { effective-project: (optional uint) }
)

;; ============================================================
;; Private Helpers
;; ============================================================

;; Returns true when the project exists and has not been eliminated.
(define-private (is-active-project (season uint) (pid uint))
  (match (map-get? projects { season: season, project-id: pid })
    p    (not (get eliminated p))
    false
  )
)

;; Returns true when the project exists in the given season.
(define-private (project-exists-in-season (season uint) (pid uint))
  (is-some (map-get? projects { season: season, project-id: pid }))
)

;; Walks a ballot in preference order and returns the first choice whose
;; project is still active, or none when all choices are exhausted.
(define-private (resolve-effective-choice
  (season uint)
  (ballot {
    choice-1: (optional uint),
    choice-2: (optional uint),
    choice-3: (optional uint),
    choice-4: (optional uint),
    choice-5: (optional uint)
  })
)
  (let (
    (c1 (get choice-1 ballot))
    (c2 (get choice-2 ballot))
    (c3 (get choice-3 ballot))
    (c4 (get choice-4 ballot))
    (c5 (get choice-5 ballot))
  )
    (if (and (is-some c1) (is-active-project season (unwrap-panic c1))) c1
    (if (and (is-some c2) (is-active-project season (unwrap-panic c2))) c2
    (if (and (is-some c3) (is-active-project season (unwrap-panic c3))) c3
    (if (and (is-some c4) (is-active-project season (unwrap-panic c4))) c4
    (if (and (is-some c5) (is-active-project season (unwrap-panic c5))) c5
    none)))))
  )
)

;; ============================================================
;; Owner / Admin Functions
;; ============================================================

;; Open the project-submission window.
(define-public (open-submissions)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (asserts! (is-none (var-get winner-id))    ERR-WINNER-DECLARED)
    (asserts! (not (var-get voting-open))      ERR-VOTING-STILL-OPEN)
    (var-set submission-open true)
    (ok true)
  )
)

;; Close submissions and open the voting window.
;; Requires at least 2 projects to have been submitted.
(define-public (open-voting)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER)        ERR-NOT-OWNER)
    (asserts! (is-none (var-get winner-id))           ERR-WINNER-DECLARED)
    (asserts! (>= (var-get project-count) u2)         ERR-NOT-ENOUGH-PROJECTS)
    (var-set submission-open false)
    (var-set voting-open true)
    (ok true)
  )
)

;; Close the voting window so tabulation can begin.
(define-public (close-voting)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (asserts! (var-get voting-open)            ERR-VOTING-CLOSED)
    (var-set voting-open false)
    (ok true)
  )
)

;; Add a community member to the voter registry for the current season.
(define-public (register-voter (voter principal))
  (let ((season (var-get award-season)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (asserts! (is-none (map-get? registered-voters { season: season, voter: voter })) ERR-ALREADY-REGISTERED)
    (map-set registered-voters { season: season, voter: voter } { has-voted: false })
    (var-set registered-voter-count (+ (var-get registered-voter-count) u1))
    (ok true)
  )
)

;; Eliminate the project with the fewest votes in the current round.
;; The owner identifies the correct project from on-chain round-vote data
;; (readable via get-round-project-votes). Advances the round counter on success.
(define-public (eliminate-project (project-id uint))
  (let (
    (season  (var-get award-season))
    (project (unwrap! (map-get? projects { season: season, project-id: project-id }) ERR-INVALID-PROJECT))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER)  ERR-NOT-OWNER)
    (asserts! (not (var-get voting-open))        ERR-VOTING-STILL-OPEN)
    (asserts! (is-none (var-get winner-id))      ERR-WINNER-DECLARED)
    (asserts! (not (get eliminated project))     ERR-PROJECT-ELIMINATED)
    (map-set projects { season: season, project-id: project-id }
      (merge project {
        eliminated:          true,
        eliminated-in-round: (some (var-get current-round))
      })
    )
    (var-set active-project-count (- (var-get active-project-count) u1))
    ;; Advance to the next round and reset the tally counter
    (var-set current-round        (+ (var-get current-round) u1))
    (var-set round-tallied-votes  u0)
    (ok true)
  )
)

;; Finalise the award by declaring the winning project.
;; May be called once a project has achieved a majority or is the last remaining.
(define-public (declare-winner (project-id uint))
  (let (
    (season  (var-get award-season))
    (project (unwrap! (map-get? projects { season: season, project-id: project-id }) ERR-INVALID-PROJECT))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (asserts! (is-none (var-get winner-id))    ERR-WINNER-DECLARED)
    (asserts! (not (var-get voting-open))      ERR-VOTING-STILL-OPEN)
    (asserts! (not (get eliminated project))   ERR-INVALID-WINNER)
    (var-set winner-id (some project-id))
    (ok true)
  )
)

;; Reset all season-level data variables and increment the season counter.
;; Historical data in maps is automatically isolated by the old season key.
(define-public (start-new-season)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-OWNER)
    (var-set award-season           (+ (var-get award-season) u1))
    (var-set project-count          u0)
    (var-set active-project-count   u0)
    (var-set registered-voter-count u0)
    (var-set current-round          u1)
    (var-set round-tallied-votes    u0)
    (var-set winner-id              none)
    (var-set submission-open        false)
    (var-set voting-open            false)
    (ok (var-get award-season))
  )
)

;; ============================================================
;; Public User Functions
;; ============================================================

;; Submit a visual-arts project for the current award season.
;; Each principal may submit at most one project per season.
(define-public (submit-project
  (title       (string-ascii 100))
  (description (string-ascii 500))
  (category    (string-ascii 50))
  (media-uri   (string-ascii 256))
)
  (let (
    (season (var-get award-season))
    (new-id (+ (var-get project-count) u1))
  )
    (asserts! (var-get submission-open) ERR-SUBMISSIONS-CLOSED)
    (asserts! (<= new-id MAX-PROJECTS)  ERR-MAX-PROJECTS)
    (asserts! (is-none (map-get? submitter-to-project { season: season, submitter: tx-sender })) ERR-ALREADY-SUBMITTED)
    (map-set projects { season: season, project-id: new-id }
      {
        submitter:           tx-sender,
        title:               title,
        description:         description,
        category:            category,
        media-uri:           media-uri,
        eliminated:          false,
        eliminated-in-round: none
      }
    )
    (map-set submitter-to-project { season: season, submitter: tx-sender } { project-id: new-id })
    (var-set project-count        new-id)
    (var-set active-project-count (+ (var-get active-project-count) u1))
    (ok new-id)
  )
)

;; Cast a ranked-choice ballot during the open voting window.
;; - choice-1 is mandatory; choices 2-5 are optional.
;; - All provided choices must refer to valid projects in this season.
;; - No project may appear more than once in the ballot.
;; - Preferences are applied in order: choice-1 is highest preference.
(define-public (cast-ballot
  (choice-1 (optional uint))
  (choice-2 (optional uint))
  (choice-3 (optional uint))
  (choice-4 (optional uint))
  (choice-5 (optional uint))
)
  (let (
    (season     (var-get award-season))
    (voter-info (unwrap! (map-get? registered-voters { season: season, voter: tx-sender }) ERR-NOT-REGISTERED))
  )
    (asserts! (var-get voting-open)          ERR-VOTING-CLOSED)
    (asserts! (not (get has-voted voter-info)) ERR-ALREADY-VOTED)
    ;; First preference is required
    (asserts! (is-some choice-1) ERR-INVALID-PROJECT)
    ;; Every provided choice must point to an existing project
    (asserts! (match choice-1 id (project-exists-in-season season id) true) ERR-INVALID-PROJECT)
    (asserts! (match choice-2 id (project-exists-in-season season id) true) ERR-INVALID-PROJECT)
    (asserts! (match choice-3 id (project-exists-in-season season id) true) ERR-INVALID-PROJECT)
    (asserts! (match choice-4 id (project-exists-in-season season id) true) ERR-INVALID-PROJECT)
    (asserts! (match choice-5 id (project-exists-in-season season id) true) ERR-INVALID-PROJECT)
    ;; Duplicate detection across all 10 pairwise combinations
    (asserts! (not (and (is-some choice-1) (is-some choice-2) (is-eq choice-1 choice-2))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-1) (is-some choice-3) (is-eq choice-1 choice-3))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-1) (is-some choice-4) (is-eq choice-1 choice-4))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-1) (is-some choice-5) (is-eq choice-1 choice-5))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-2) (is-some choice-3) (is-eq choice-2 choice-3))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-2) (is-some choice-4) (is-eq choice-2 choice-4))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-2) (is-some choice-5) (is-eq choice-2 choice-5))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-3) (is-some choice-4) (is-eq choice-3 choice-4))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-3) (is-some choice-5) (is-eq choice-3 choice-5))) ERR-DUPLICATE-CHOICE)
    (asserts! (not (and (is-some choice-4) (is-some choice-5) (is-eq choice-4 choice-5))) ERR-DUPLICATE-CHOICE)
    ;; Persist the ballot and mark voter as having participated
    (map-set voter-ballots { season: season, voter: tx-sender }
      { choice-1: choice-1, choice-2: choice-2, choice-3: choice-3, choice-4: choice-4, choice-5: choice-5 }
    )
    (map-set registered-voters { season: season, voter: tx-sender } { has-voted: true })
    (ok true)
  )
)

;; Record a single voter's effective (highest-preference, non-eliminated) choice
;; for the current round. Callable by anyone; each voter may be tallied only once
;; per round. After a project is eliminated and the round advances, all voters
;; must be tallied again -- their ballots are re-evaluated against the updated
;; active-project set, naturally redistributing votes.
(define-public (tally-vote (voter principal))
  (let (
    (season     (var-get award-season))
    (round      (var-get current-round))
    (voter-info (unwrap! (map-get? registered-voters { season: season, voter: voter }) ERR-NOT-REGISTERED))
    (ballot     (unwrap! (map-get? voter-ballots { season: season, voter: voter }) ERR-NO-BALLOT))
  )
    (asserts! (not (var-get voting-open))  ERR-VOTING-STILL-OPEN)
    (asserts! (is-none (var-get winner-id)) ERR-WINNER-DECLARED)
    (asserts! (get has-voted voter-info)   ERR-NO-BALLOT)
    ;; Prevent the same voter being tallied twice within the same round
    (asserts! (is-none (map-get? voter-round-tally { season: season, voter: voter, round: round })) ERR-ALREADY-TALLIED)
    (let (
      (eff (resolve-effective-choice season ballot))
    )
      (map-set voter-round-tally { season: season, voter: voter, round: round }
        { effective-project: eff }
      )
      (match eff pid
        ;; Active choice found -- increment this project's round tally
        (let (
          (cur (default-to { vote-count: u0 }
                 (map-get? round-project-votes { season: season, round: round, project-id: pid })))
        )
          (map-set round-project-votes { season: season, round: round, project-id: pid }
            { vote-count: (+ (get vote-count cur) u1) }
          )
          (var-set round-tallied-votes (+ (var-get round-tallied-votes) u1))
          (ok (some pid))
        )
        ;; Ballot exhausted -- all ranked choices have been eliminated
        (ok none)
      )
    )
  )
)

;; ============================================================
;; Read-Only Functions
;; ============================================================

;; Full details of a project in the current season.
(define-read-only (get-project (project-id uint))
  (map-get? projects { season: (var-get award-season), project-id: project-id })
)

;; Full details of a project in an arbitrary past season.
(define-read-only (get-project-in-season (season uint) (project-id uint))
  (map-get? projects { season: season, project-id: project-id })
)

;; Ballot submitted by a voter in the current season.
(define-read-only (get-voter-ballot (voter principal))
  (map-get? voter-ballots { season: (var-get award-season), voter: voter })
)

;; Registration/participation status of a voter in the current season.
(define-read-only (get-voter-info (voter principal))
  (map-get? registered-voters { season: (var-get award-season), voter: voter })
)

;; Accumulated vote count for a project in a specific round of the current season.
(define-read-only (get-round-project-votes (round uint) (project-id uint))
  (default-to { vote-count: u0 }
    (map-get? round-project-votes { season: (var-get award-season), round: round, project-id: project-id })
  )
)

;; The effective choice (if any) that was tallied for a voter in a given round.
(define-read-only (get-voter-round-tally (voter principal) (round uint))
  (map-get? voter-round-tally { season: (var-get award-season), voter: voter, round: round })
)

;; Project submitted by a given principal in the current season.
(define-read-only (get-submitter-project (submitter principal))
  (map-get? submitter-to-project { season: (var-get award-season), submitter: submitter })
)

;; Returns the full winning project record once an award has been declared.
(define-read-only (get-winner)
  (match (var-get winner-id)
    pid  (map-get? projects { season: (var-get award-season), project-id: pid })
    none
  )
)

;; True when voter is registered for the current season.
(define-read-only (is-voter-registered (voter principal))
  (is-some (map-get? registered-voters { season: (var-get award-season), voter: voter }))
)

;; True when a registered voter has submitted their ballot this season.
(define-read-only (has-voter-voted (voter principal))
  (match (map-get? registered-voters { season: (var-get award-season), voter: voter })
    info (get has-voted info)
    false
  )
)

;; Snapshot of all mutable contract-level state.
(define-read-only (get-contract-state)
  {
    season:                 (var-get award-season),
    submission-open:        (var-get submission-open),
    voting-open:            (var-get voting-open),
    project-count:          (var-get project-count),
    active-project-count:   (var-get active-project-count),
    registered-voter-count: (var-get registered-voter-count),
    current-round:          (var-get current-round),
    round-tallied-votes:    (var-get round-tallied-votes),
    winner-id:              (var-get winner-id)
  }
)
