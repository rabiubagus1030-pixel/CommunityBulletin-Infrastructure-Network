;; Community Communication Rewards Contract
;; Token incentives for bulletin board maintenance, content moderation, and supporting local information sharing

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-already-exists (err u402))
(define-constant err-invalid-params (err u403))
(define-constant err-unauthorized (err u404))
(define-constant err-insufficient-balance (err u405))
(define-constant err-insufficient-stake (err u406))

;; Token constants
(define-constant token-name "Community Bulletin Token")
(define-constant token-symbol "CBT")
(define-constant token-decimals u8)
(define-constant total-supply u1000000000000000000) ;; 10 billion tokens with 8 decimals

;; Reward amounts
(define-constant maintenance-reward u100000000) ;; 1 CBT
(define-constant moderation-reward u50000000)   ;; 0.5 CBT
(define-constant content-reward u25000000)      ;; 0.25 CBT
(define-constant inspection-reward u75000000)   ;; 0.75 CBT

;; Staking requirements
(define-constant min-stake-governance u500000000) ;; 5 CBT minimum stake for governance
(define-constant min-stake-moderation u200000000) ;; 2 CBT minimum stake for moderation

;; Data Variables
(define-data-var token-supply uint total-supply)
(define-data-var reward-pool uint u0)
(define-data-var total-staked uint u0)
(define-data-var governance-threshold uint u1000000000) ;; 10 CBT threshold for proposals

;; Data Maps
(define-map token-balances principal uint)
(define-map token-allowances { owner: principal, spender: principal } uint)
(define-map staked-balances principal uint)
(define-map stake-timestamps principal uint)

(define-map reward-claims principal {
  maintenance-count: uint,
  moderation-count: uint,
  content-count: uint,
  inspection-count: uint,
  total-earned: uint,
  last-claim: uint
})

(define-map governance-proposals uint {
  proposer: principal,
  title: (string-ascii 100),
  description: (string-ascii 500),
  proposal-type: (string-ascii 50),
  votes-for: uint,
  votes-against: uint,
  total-votes: uint,
  created-at: uint,
  voting-ends: uint,
  executed: bool
})

(define-map proposal-votes { proposal-id: uint, voter: principal } { vote: bool, stake-weight: uint, timestamp: uint })
(define-map user-proposals principal (list 20 uint))
;; Active proposals list (removed as it's not used in the implementation)

;; Data variables for proposal management
(define-data-var proposal-id-nonce uint u0)
(define-data-var voting-period uint u1440) ;; Default 1440 blocks (approximately 1 week)

;; Public Functions

;; Initialize contract (called once by deployer)
(define-public (initialize)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (var-get token-supply) total-supply) err-already-exists)
    (let ((initial-reward-pool (/ total-supply u10)))
      (map-set token-balances contract-owner (- total-supply initial-reward-pool))
      (var-set reward-pool initial-reward-pool)
      (ok true))))

;; Transfer tokens
(define-public (transfer (amount uint) (recipient principal))
  (let ((sender-balance (get-balance tx-sender)))
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    
    (map-set token-balances tx-sender (- sender-balance amount))
    (map-set token-balances recipient (+ (get-balance recipient) amount))
    
    (ok true)))

;; Stake tokens for governance
(define-public (stake-tokens (amount uint))
  (let ((sender-balance (get-balance tx-sender))
        (current-stake (get-stake tx-sender)))
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (asserts! (>= amount min-stake-governance) err-invalid-params)
    
    (map-set token-balances tx-sender (- sender-balance amount))
    (map-set staked-balances tx-sender (+ current-stake amount))
    (map-set stake-timestamps tx-sender stacks-block-height)
    
    (var-set total-staked (+ (var-get total-staked) amount))
    
    (ok true)))

;; Unstake tokens
(define-public (unstake-tokens (amount uint))
  (let ((current-stake (get-stake tx-sender)))
    (asserts! (>= current-stake amount) err-insufficient-stake)
    
    ;; Ensure minimum staking period (7 days)
    (asserts! (> stacks-block-height (+ (default-to u0 (map-get? stake-timestamps tx-sender)) u1440)) err-invalid-params)
    
    (map-set staked-balances tx-sender (- current-stake amount))
    (map-set token-balances tx-sender (+ (get-balance tx-sender) amount))
    
    (var-set total-staked (- (var-get total-staked) amount))
    
    (ok true)))

;; Claim maintenance reward
(define-public (claim-maintenance-reward (board-id uint))
  (let ((current-claims (get-reward-claims tx-sender)))
    (asserts! (>= (var-get reward-pool) maintenance-reward) err-insufficient-balance)
    
    ;; Update reward claims
    (map-set reward-claims tx-sender {
      maintenance-count: (+ (get maintenance-count current-claims) u1),
      moderation-count: (get moderation-count current-claims),
      content-count: (get content-count current-claims),
      inspection-count: (get inspection-count current-claims),
      total-earned: (+ (get total-earned current-claims) maintenance-reward),
      last-claim: stacks-block-height
    })
    
    ;; Transfer reward
    (map-set token-balances tx-sender (+ (get-balance tx-sender) maintenance-reward))
    (var-set reward-pool (- (var-get reward-pool) maintenance-reward))
    
    (ok maintenance-reward)))

;; Claim moderation reward
(define-public (claim-moderation-reward (content-id uint))
  (let ((current-claims (get-reward-claims tx-sender)))
    (asserts! (>= (var-get reward-pool) moderation-reward) err-insufficient-balance)
    (asserts! (>= (get-stake tx-sender) min-stake-moderation) err-insufficient-stake)
    
    ;; Update reward claims
    (map-set reward-claims tx-sender {
      maintenance-count: (get maintenance-count current-claims),
      moderation-count: (+ (get moderation-count current-claims) u1),
      content-count: (get content-count current-claims),
      inspection-count: (get inspection-count current-claims),
      total-earned: (+ (get total-earned current-claims) moderation-reward),
      last-claim: stacks-block-height
    })
    
    ;; Transfer reward
    (map-set token-balances tx-sender (+ (get-balance tx-sender) moderation-reward))
    (var-set reward-pool (- (var-get reward-pool) moderation-reward))
    
    (ok moderation-reward)))

;; Claim content creation reward
(define-public (claim-content-reward (content-id uint))
  (let ((current-claims (get-reward-claims tx-sender)))
    (asserts! (>= (var-get reward-pool) content-reward) err-insufficient-balance)
    
    ;; Update reward claims
    (map-set reward-claims tx-sender {
      maintenance-count: (get maintenance-count current-claims),
      moderation-count: (get moderation-count current-claims),
      content-count: (+ (get content-count current-claims) u1),
      inspection-count: (get inspection-count current-claims),
      total-earned: (+ (get total-earned current-claims) content-reward),
      last-claim: stacks-block-height
    })
    
    ;; Transfer reward
    (map-set token-balances tx-sender (+ (get-balance tx-sender) content-reward))
    (var-set reward-pool (- (var-get reward-pool) content-reward))
    
    (ok content-reward)))

;; Claim inspection reward
(define-public (claim-inspection-reward (protection-id uint))
  (let ((current-claims (get-reward-claims tx-sender)))
    (asserts! (>= (var-get reward-pool) inspection-reward) err-insufficient-balance)
    
    ;; Update reward claims
    (map-set reward-claims tx-sender {
      maintenance-count: (get maintenance-count current-claims),
      moderation-count: (get moderation-count current-claims),
      content-count: (get content-count current-claims),
      inspection-count: (+ (get inspection-count current-claims) u1),
      total-earned: (+ (get total-earned current-claims) inspection-reward),
      last-claim: stacks-block-height
    })
    
    ;; Transfer reward
    (map-set token-balances tx-sender (+ (get-balance tx-sender) inspection-reward))
    (var-set reward-pool (- (var-get reward-pool) inspection-reward))
    
    (ok inspection-reward)))

;; Create governance proposal
(define-public (create-proposal
  (title (string-ascii 100))
  (description (string-ascii 500))
  (proposal-type (string-ascii 50)))
  (let ((proposal-id (+ (var-get proposal-id-nonce) u1))
        (user-stake (get-stake tx-sender))
        (voting-end (+ stacks-block-height (var-get voting-period))))
    
    (asserts! (>= user-stake (var-get governance-threshold)) err-insufficient-stake)
    (asserts! (> (len title) u0) err-invalid-params)
    (asserts! (> (len description) u0) err-invalid-params)
    
    (map-set governance-proposals proposal-id {
      proposer: tx-sender,
      title: title,
      description: description,
      proposal-type: proposal-type,
      votes-for: u0,
      votes-against: u0,
      total-votes: u0,
      created-at: stacks-block-height,
      voting-ends: voting-end,
      executed: false
    })
    
    ;; Update user proposals list
    (let ((user-proposal-list (default-to (list) (map-get? user-proposals tx-sender))))
      (map-set user-proposals tx-sender (unwrap! (as-max-len? (append user-proposal-list proposal-id) u20) err-invalid-params)))
    
    (var-set proposal-id-nonce proposal-id)
    
    (ok proposal-id)))

;; Vote on proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let ((proposal-data (unwrap! (map-get? governance-proposals proposal-id) err-not-found))
        (voter-stake (get-stake tx-sender)))
    
    (asserts! (> voter-stake u0) err-insufficient-stake)
    (asserts! (< stacks-block-height (get voting-ends proposal-data)) err-invalid-params)
    (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender })) err-already-exists)
    
    ;; Record vote
    (map-set proposal-votes { proposal-id: proposal-id, voter: tx-sender } {
      vote: vote-for,
      stake-weight: voter-stake,
      timestamp: stacks-block-height
    })
    
    ;; Update proposal vote counts
    (let ((new-votes-for (if vote-for (+ (get votes-for proposal-data) voter-stake) (get votes-for proposal-data)))
          (new-votes-against (if vote-for (get votes-against proposal-data) (+ (get votes-against proposal-data) voter-stake)))
          (new-total-votes (+ (get total-votes proposal-data) voter-stake)))
      
      (map-set governance-proposals proposal-id (merge proposal-data {
        votes-for: new-votes-for,
        votes-against: new-votes-against,
        total-votes: new-total-votes
      }))
      
      (ok true))))

;; Add tokens to reward pool
(define-public (add-to-reward-pool (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (let ((sender-balance (get-balance tx-sender)))
      (asserts! (>= sender-balance amount) err-insufficient-balance)
      (map-set token-balances tx-sender (- sender-balance amount))
      (var-set reward-pool (+ (var-get reward-pool) amount))
      (ok true))))

;; Read-only Functions

;; Get token balance
(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? token-balances account)))

;; Get staked balance
(define-read-only (get-stake (account principal))
  (default-to u0 (map-get? staked-balances account)))

;; Get reward claims
(define-read-only (get-reward-claims (account principal))
  (default-to {
    maintenance-count: u0,
    moderation-count: u0,
    content-count: u0,
    inspection-count: u0,
    total-earned: u0,
    last-claim: u0
  } (map-get? reward-claims account)))

;; Get proposal information
(define-read-only (get-proposal-info (proposal-id uint))
  (map-get? governance-proposals proposal-id))

;; Get user vote on proposal
(define-read-only (get-user-vote (proposal-id uint) (voter principal))
  (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))

;; Get user proposals
(define-read-only (get-user-proposals (user principal))
  (map-get? user-proposals user))

;; Get token info
(define-read-only (get-token-info)
  {
    name: token-name,
    symbol: token-symbol,
    decimals: token-decimals,
    total-supply: (var-get token-supply)
  })

;; Get reward pool balance
(define-read-only (get-reward-pool)
  (var-get reward-pool))

;; Get total staked amount
(define-read-only (get-total-staked)
  (var-get total-staked))

;; Get governance threshold
(define-read-only (get-governance-threshold)
  (var-get governance-threshold))

;; Check if user can vote
(define-read-only (can-vote (proposal-id uint) (voter principal))
  (and 
    (> (get-stake voter) u0)
    (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: voter }))
    (match (map-get? governance-proposals proposal-id)
      proposal-data (< stacks-block-height (get voting-ends proposal-data))
      false)))

;; Get voting power
(define-read-only (get-voting-power (user principal))
  (get-stake user))

;; Check proposal status
(define-read-only (get-proposal-status (proposal-id uint))
  (match (map-get? governance-proposals proposal-id)
    proposal-data 
      (if (>= stacks-block-height (get voting-ends proposal-data))
          (if (> (get votes-for proposal-data) (get votes-against proposal-data))
              "passed"
              "rejected")
          "active")
    "not-found"))

;; title: community-communication-rewards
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

