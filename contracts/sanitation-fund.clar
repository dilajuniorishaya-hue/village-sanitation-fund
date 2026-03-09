;; Village Sanitation Improvement Fund
;; A transparent crowdfunding system for community sanitation projects

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-funds (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-project-not-active (err u106))
(define-constant err-already-voted (err u107))
(define-constant err-not-contributor (err u108))
(define-constant err-project-completed (err u109))
(define-constant err-invalid-status (err u110))
(define-constant err-budget-exceeded (err u111))
(define-constant err-no-votes (err u112))

;; Data Variables
(define-data-var total-contributions uint u0)
(define-data-var total-projects uint u0)
(define-data-var total-disbursed uint u0)
(define-data-var minimum-contribution uint u1000000) ;; 1 STX minimum
(define-data-var vote-threshold uint u60) ;; 60% approval needed

;; Data Maps
(define-map contributors
  principal
  {
    total-contributed: uint,
    contribution-count: uint,
    last-contribution-block: uint
  }
)

(define-map projects
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    requested-budget: uint,
    total-votes-for: uint,
    total-votes-against: uint,
    vote-weight-for: uint,
    vote-weight-against: uint,
    status: (string-ascii 20),
    funds-released: uint,
    funds-spent: uint,
    created-at: uint,
    activated-at: uint,
    completed-at: uint
  }
)

(define-map project-votes
  { project-id: uint, voter: principal }
  { vote: bool, weight: uint, voted-at: uint }
)

(define-map disbursements
  { project-id: uint, disbursement-id: uint }
  {
    amount: uint,
    recipient: principal,
    description: (string-ascii 200),
    disbursed-at: uint,
    disbursed-by: principal
  }
)

(define-map project-disbursement-count
  uint
  uint
)

(define-map expenses
  { project-id: uint, expense-id: uint }
  {
    amount: uint,
    category: (string-ascii 50),
    description: (string-ascii 200),
    recorded-at: uint,
    recorded-by: principal
  }
)

(define-map project-expense-count
  uint
  uint
)

;; Private Functions
(define-private (get-contributor-weight (contributor principal))
  (default-to u0
    (get total-contributed (map-get? contributors contributor))
  )
)

(define-private (calculate-vote-percentage (votes-for uint) (votes-against uint))
  (if (is-eq (+ votes-for votes-against) u0)
    u0
    (/ (* votes-for u100) (+ votes-for votes-against))
  )
)

;; Read-Only Functions
(define-read-only (get-total-contributions)
  (var-get total-contributions)
)

(define-read-only (get-total-projects)
  (var-get total-projects)
)

(define-read-only (get-total-disbursed)
  (var-get total-disbursed)
)

(define-read-only (get-available-balance)
  (- (var-get total-contributions) (var-get total-disbursed))
)

(define-read-only (get-minimum-contribution)
  (var-get minimum-contribution)
)

(define-read-only (get-vote-threshold)
  (var-get vote-threshold)
)

(define-read-only (get-contributor-info (contributor principal))
  (map-get? contributors contributor)
)

(define-read-only (get-project (project-id uint))
  (map-get? projects project-id)
)

(define-read-only (get-project-vote (project-id uint) (voter principal))
  (map-get? project-votes { project-id: project-id, voter: voter })
)

(define-read-only (get-disbursement (project-id uint) (disbursement-id uint))
  (map-get? disbursements { project-id: project-id, disbursement-id: disbursement-id })
)

(define-read-only (get-expense (project-id uint) (expense-id uint))
  (map-get? expenses { project-id: project-id, expense-id: expense-id })
)

(define-read-only (get-project-disbursement-count (project-id uint))
  (default-to u0 (map-get? project-disbursement-count project-id))
)

(define-read-only (get-project-expense-count (project-id uint))
  (default-to u0 (map-get? project-expense-count project-id))
)

(define-read-only (is-contributor (address principal))
  (is-some (map-get? contributors address))
)

(define-read-only (get-project-approval-rate (project-id uint))
  (match (map-get? projects project-id)
    project-data
      (ok (calculate-vote-percentage
        (get vote-weight-for project-data)
        (get vote-weight-against project-data)
      ))
    err-not-found
  )
)

(define-read-only (get-project-remaining-budget (project-id uint))
  (match (map-get? projects project-id)
    project-data
      (ok (- (get requested-budget project-data) (get funds-spent project-data)))
    err-not-found
  )
)

;; Public Functions
(define-public (contribute (amount uint))
  (let
    (
      (contributor tx-sender)
      (current-info (default-to
        { total-contributed: u0, contribution-count: u0, last-contribution-block: u0 }
        (map-get? contributors contributor)
      ))
    )
    (asserts! (>= amount (var-get minimum-contribution)) err-invalid-amount)
    (try! (stx-transfer? amount contributor (as-contract tx-sender)))
    (map-set contributors
      contributor
      {
        total-contributed: (+ (get total-contributed current-info) amount),
        contribution-count: (+ (get contribution-count current-info) u1),
        last-contribution-block: stacks-block-height
      }
    )
    (var-set total-contributions (+ (var-get total-contributions) amount))
    (ok amount)
  )
)

(define-public (propose-project (title (string-ascii 100)) (description (string-ascii 500)) (budget uint))
  (let
    (
      (project-id (+ (var-get total-projects) u1))
      (proposer tx-sender)
    )
    (asserts! (> budget u0) err-invalid-amount)
    (asserts! (is-contributor proposer) err-not-contributor)
    (map-set projects
      project-id
      {
        proposer: proposer,
        title: title,
        description: description,
        requested-budget: budget,
        total-votes-for: u0,
        total-votes-against: u0,
        vote-weight-for: u0,
        vote-weight-against: u0,
        status: "pending",
        funds-released: u0,
        funds-spent: u0,
        created-at: stacks-block-height,
        activated-at: u0,
        completed-at: u0
      }
    )
    (var-set total-projects project-id)
    (ok project-id)
  )
)

(define-public (vote-on-project (project-id uint) (vote-for bool))
  (let
    (
      (voter tx-sender)
      (voter-weight (get-contributor-weight voter))
      (project (unwrap! (map-get? projects project-id) err-not-found))
      (existing-vote (map-get? project-votes { project-id: project-id, voter: voter }))
    )
    (asserts! (is-none existing-vote) err-already-voted)
    (asserts! (is-contributor voter) err-not-contributor)
    (asserts! (is-eq (get status project) "pending") err-invalid-status)
    (asserts! (> voter-weight u0) err-invalid-amount)
    (map-set project-votes
      { project-id: project-id, voter: voter }
      { vote: vote-for, weight: voter-weight, voted-at: stacks-block-height }
    )
    (map-set projects
      project-id
      (merge project {
        total-votes-for: (if vote-for (+ (get total-votes-for project) u1) (get total-votes-for project)),
        total-votes-against: (if vote-for (get total-votes-against project) (+ (get total-votes-against project) u1)),
        vote-weight-for: (if vote-for (+ (get vote-weight-for project) voter-weight) (get vote-weight-for project)),
        vote-weight-against: (if vote-for (get vote-weight-against project) (+ (get vote-weight-against project) voter-weight))
      })
    )
    (ok true)
  )
)

(define-public (activate-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-not-found))
      (approval-rate (calculate-vote-percentage
        (get vote-weight-for project)
        (get vote-weight-against project)
      ))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status project) "pending") err-invalid-status)
    (asserts! (>= approval-rate (var-get vote-threshold)) err-no-votes)
    (map-set projects
      project-id
      (merge project {
        status: "active",
        activated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (release-funds (project-id uint) (amount uint) (recipient principal) (description (string-ascii 200)))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-not-found))
      (disbursement-id (+ (get-project-disbursement-count project-id) u1))
      (new-total-released (+ (get funds-released project) amount))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status project) "active") err-project-not-active)
    (asserts! (<= new-total-released (get requested-budget project)) err-budget-exceeded)
    (asserts! (<= amount (get-available-balance)) err-insufficient-funds)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (map-set disbursements
      { project-id: project-id, disbursement-id: disbursement-id }
      {
        amount: amount,
        recipient: recipient,
        description: description,
        disbursed-at: stacks-block-height,
        disbursed-by: tx-sender
      }
    )
    (map-set project-disbursement-count project-id disbursement-id)
    (map-set projects
      project-id
      (merge project { funds-released: new-total-released })
    )
    (var-set total-disbursed (+ (var-get total-disbursed) amount))
    (ok disbursement-id)
  )
)

(define-public (record-expense (project-id uint) (amount uint) (category (string-ascii 50)) (description (string-ascii 200)))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-not-found))
      (expense-id (+ (get-project-expense-count project-id) u1))
      (new-total-spent (+ (get funds-spent project) amount))
    )
    (asserts! (or (is-eq tx-sender contract-owner) (is-eq tx-sender (get proposer project))) err-unauthorized)
    (asserts! (is-eq (get status project) "active") err-project-not-active)
    (asserts! (<= new-total-spent (get funds-released project)) err-budget-exceeded)
    (map-set expenses
      { project-id: project-id, expense-id: expense-id }
      {
        amount: amount,
        category: category,
        description: description,
        recorded-at: stacks-block-height,
        recorded-by: tx-sender
      }
    )
    (map-set project-expense-count project-id expense-id)
    (map-set projects
      project-id
      (merge project { funds-spent: new-total-spent })
    )
    (ok expense-id)
  )
)

(define-public (complete-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status project) "active") err-project-not-active)
    (map-set projects
      project-id
      (merge project {
        status: "completed",
        completed-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (cancel-project (project-id uint))
  (let
    (
      (project (unwrap! (map-get? projects project-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (or (is-eq (get status project) "pending") (is-eq (get status project) "active")) err-invalid-status)
    (map-set projects
      project-id
      (merge project { status: "cancelled" })
    )
    (ok true)
  )
)

(define-public (update-minimum-contribution (new-minimum uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> new-minimum u0) err-invalid-amount)
    (var-set minimum-contribution new-minimum)
    (ok new-minimum)
  )
)

(define-public (update-vote-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (and (> new-threshold u0) (<= new-threshold u100)) err-invalid-amount)
    (var-set vote-threshold new-threshold)
    (ok new-threshold)
  )
)

;; title: sanitation-fund
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

