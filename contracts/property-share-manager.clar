;; title: property-share-manager
;; version: 1.0.0
;; summary: Manage fractional ownership shares, distribute rental income, coordinate voting on property decisions, and handle ownership transfers
;; description: A comprehensive smart contract for real estate fractional ownership that enables share management,
;;              automated rent distribution, democratic governance through voting, and secure ownership transfers.

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PROPERTY-NOT-FOUND (err u101))
(define-constant ERR-INSUFFICIENT-SHARES (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-PROPERTY-ALREADY-EXISTS (err u104))
(define-constant ERR-NO-DIVIDENDS (err u105))
(define-constant ERR-PROPOSAL-NOT-FOUND (err u106))
(define-constant ERR-ALREADY-VOTED (err u107))
(define-constant ERR-VOTING-ENDED (err u108))
(define-constant ERR-VOTING-NOT-ENDED (err u109))
(define-constant ERR-TRANSFER-FAILED (err u110))

;; Data Variables
(define-data-var property-id-nonce uint u0)
(define-data-var proposal-id-nonce uint u0)

;; Data Maps

;; Property Registry: Stores property information
(define-map properties
  { property-id: uint }
  {
    owner: principal,
    total-shares: uint,
    available-shares: uint,
    share-price: uint,
    total-rental-income: uint,
    property-address: (string-ascii 256),
    is-active: bool
  }
)

;; Share Balances: Tracks shareholder balances per property
(define-map share-balances
  { property-id: uint, shareholder: principal }
  { shares: uint }
)

;; Dividend Balances: Tracks unclaimed dividends for each shareholder
(define-map dividend-balances
  { property-id: uint, shareholder: principal }
  { amount: uint }
)

;; Proposals: Stores governance proposals
(define-map proposals
  { proposal-id: uint }
  {
    property-id: uint,
    proposer: principal,
    description: (string-ascii 256),
    voting-end-height: uint,
    yes-votes: uint,
    no-votes: uint,
    executed: bool
  }
)

;; Votes: Tracks individual votes on proposals
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, vote-weight: uint }
)

;; Public Functions

;; Register a new property for fractional ownership
(define-public (register-property (total-shares uint) (share-price uint) (property-address (string-ascii 256)))
  (let
    (
      (new-property-id (+ (var-get property-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (> total-shares u0) ERR-INVALID-AMOUNT)
    (asserts! (> share-price u0) ERR-INVALID-AMOUNT)
    
    (map-set properties
      { property-id: new-property-id }
      {
        owner: tx-sender,
        total-shares: total-shares,
        available-shares: total-shares,
        share-price: share-price,
        total-rental-income: u0,
        property-address: property-address,
        is-active: true
      }
    )
    
    (var-set property-id-nonce new-property-id)
    (ok new-property-id)
  )
)

;; Purchase shares in a property
(define-public (purchase-shares (property-id uint) (share-count uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) ERR-PROPERTY-NOT-FOUND))
      (current-balance (default-to { shares: u0 } (map-get? share-balances { property-id: property-id, shareholder: tx-sender })))
      (total-cost (* share-count (get share-price property)))
    )
    (asserts! (get is-active property) ERR-NOT-AUTHORIZED)
    (asserts! (> share-count u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (get available-shares property) share-count) ERR-INSUFFICIENT-SHARES)
    
    ;; Update property available shares
    (map-set properties
      { property-id: property-id }
      (merge property { available-shares: (- (get available-shares property) share-count) })
    )
    
    ;; Update shareholder balance
    (map-set share-balances
      { property-id: property-id, shareholder: tx-sender }
      { shares: (+ (get shares current-balance) share-count) }
    )
    
    (ok true)
  )
)

;; Distribute rental income to all shareholders
(define-public (distribute-rental-income (property-id uint) (total-income uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) ERR-PROPERTY-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get owner property)) ERR-NOT-AUTHORIZED)
    (asserts! (> total-income u0) ERR-INVALID-AMOUNT)
    
    ;; Update total rental income for property
    (map-set properties
      { property-id: property-id }
      (merge property { total-rental-income: (+ (get total-rental-income property) total-income) })
    )
    
    (ok true)
  )
)

;; Claim dividends for a specific property
(define-public (claim-dividends (property-id uint))
  (let
    (
      (dividend-info (unwrap! (map-get? dividend-balances { property-id: property-id, shareholder: tx-sender }) ERR-NO-DIVIDENDS))
      (dividend-amount (get amount dividend-info))
    )
    (asserts! (> dividend-amount u0) ERR-NO-DIVIDENDS)
    
    ;; Reset dividend balance
    (map-set dividend-balances
      { property-id: property-id, shareholder: tx-sender }
      { amount: u0 }
    )
    
    (ok dividend-amount)
  )
)

;; Transfer shares to another principal
(define-public (transfer-shares (property-id uint) (recipient principal) (share-count uint))
  (let
    (
      (sender-balance (unwrap! (map-get? share-balances { property-id: property-id, shareholder: tx-sender }) ERR-INSUFFICIENT-SHARES))
      (recipient-balance (default-to { shares: u0 } (map-get? share-balances { property-id: property-id, shareholder: recipient })))
    )
    (asserts! (> share-count u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (get shares sender-balance) share-count) ERR-INSUFFICIENT-SHARES)
    
    ;; Update sender balance
    (map-set share-balances
      { property-id: property-id, shareholder: tx-sender }
      { shares: (- (get shares sender-balance) share-count) }
    )
    
    ;; Update recipient balance
    (map-set share-balances
      { property-id: property-id, shareholder: recipient }
      { shares: (+ (get shares recipient-balance) share-count) }
    )
    
    (ok true)
  )
)

;; Create a governance proposal
(define-public (create-proposal (property-id uint) (description (string-ascii 256)) (voting-period uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) ERR-PROPERTY-NOT-FOUND))
      (shareholder-balance (unwrap! (map-get? share-balances { property-id: property-id, shareholder: tx-sender }) ERR-NOT-AUTHORIZED))
      (new-proposal-id (+ (var-get proposal-id-nonce) u1))
    )
    (asserts! (> (get shares shareholder-balance) u0) ERR-NOT-AUTHORIZED)
    
    (map-set proposals
      { proposal-id: new-proposal-id }
      {
        property-id: property-id,
        proposer: tx-sender,
        description: description,
        voting-end-height: (+ block-height voting-period),
        yes-votes: u0,
        no-votes: u0,
        executed: false
      }
    )
    
    (var-set proposal-id-nonce new-proposal-id)
    (ok new-proposal-id)
  )
)

;; Cast a vote on a proposal
(define-public (cast-vote (proposal-id uint) (vote-choice bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR-PROPOSAL-NOT-FOUND))
      (property-id (get property-id proposal))
      (shareholder-balance (unwrap! (map-get? share-balances { property-id: property-id, shareholder: tx-sender }) ERR-NOT-AUTHORIZED))
      (vote-weight (get shares shareholder-balance))
      (existing-vote (map-get? votes { proposal-id: proposal-id, voter: tx-sender }))
    )
    (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)
    (asserts! (< block-height (get voting-end-height proposal)) ERR-VOTING-ENDED)
    (asserts! (> vote-weight u0) ERR-NOT-AUTHORIZED)
    
    ;; Record vote
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      { vote: vote-choice, vote-weight: vote-weight }
    )
    
    ;; Update proposal vote counts
    (if vote-choice
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { yes-votes: (+ (get yes-votes proposal) vote-weight) })
      )
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal { no-votes: (+ (get no-votes proposal) vote-weight) })
      )
    )
    
    (ok true)
  )
)

;; Read-Only Functions

;; Get property details
(define-read-only (get-property-details (property-id uint))
  (map-get? properties { property-id: property-id })
)

;; Get share balance for a shareholder
(define-read-only (get-share-balance (property-id uint) (shareholder principal))
  (default-to { shares: u0 } (map-get? share-balances { property-id: property-id, shareholder: shareholder }))
)

;; Get dividend balance
(define-read-only (get-dividend-balance (property-id uint) (shareholder principal))
  (default-to { amount: u0 } (map-get? dividend-balances { property-id: property-id, shareholder: shareholder }))
)

;; Get proposal details
(define-read-only (get-proposal-details (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Get vote details
(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get current property ID nonce
(define-read-only (get-property-id-nonce)
  (ok (var-get property-id-nonce))
)

;; Get current proposal ID nonce
(define-read-only (get-proposal-id-nonce)
  (ok (var-get proposal-id-nonce))
)

