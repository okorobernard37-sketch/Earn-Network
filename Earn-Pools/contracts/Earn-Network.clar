;; RewardProtocol - A comprehensive reward and staking system
;; This contract implements a multi-tier reward system with staking, governance, and dynamic rewards

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INSUFFICIENT-BALANCE (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-POOL-NOT-FOUND (err u103))
(define-constant ERR-ALREADY-EXISTS (err u104))
(define-constant ERR-NOT-FOUND (err u105))
(define-constant ERR-STAKING-LOCKED (err u106))
(define-constant ERR-INVALID-PERIOD (err u107))
(define-constant ERR-REWARD-CALCULATION-FAILED (err u108))
(define-constant ERR-GOVERNANCE-ACTIVE (err u109))
(define-constant ERR-INVALID-PROPOSAL (err u110))
(define-constant ERR-INVALID-INPUT (err u111))

;; Protocol constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant REWARD-TOKEN-NAME "RewardToken")
(define-constant REWARD-TOKEN-SYMBOL "RWT")
(define-constant REWARD-TOKEN-DECIMALS u6)
(define-constant MIN-STAKE-AMOUNT u1000000) ;; 1 token with 6 decimals
(define-constant MAX-POOLS u10)
(define-constant BLOCKS-PER-DAY u144) ;; Assuming 10-minute blocks on Stacks
(define-constant GOVERNANCE-THRESHOLD u1000000000) ;; 1000 tokens for proposals

;; Trait definition for fungible tokens
(define-trait ft-trait
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-name () (response (string-ascii 32) uint))
    (get-symbol () (response (string-ascii 32) uint))
    (get-decimals () (response uint uint))
    (get-balance (principal) (response uint uint))
    (get-total-supply () (response uint uint))
  )
)

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var total-pools uint u0)
(define-data-var protocol-fee-rate uint u300) ;; 3% in basis points
(define-data-var governance-enabled bool true)
(define-data-var emergency-admin (optional principal) none)

;; Fungible Token Definition
(define-fungible-token reward-token)

;; Data Maps for Core Functionality
(define-map reward-pools
  uint
  {
    name: (string-ascii 50),
    reward-rate: uint, ;; Rewards per block per unit staked
    total-staked: uint,
    min-stake-period: uint, ;; In blocks
    max-stake-period: uint,
    active: bool,
    created-at: uint,
    creator: principal
  }
)

(define-map user-stakes
  {user: principal, pool-id: uint}
  {
    amount: uint,
    stake-start: uint,
    stake-period: uint,
    last-claim: uint,
    multiplier: uint ;; Bonus multiplier based on stake period
  }
)

(define-map user-rewards
  principal
  {
    total-earned: uint,
    total-claimed: uint,
    pending-rewards: uint,
    last-update: uint
  }
)

(define-map pool-statistics
  uint
  {
    total-rewards-distributed: uint,
    total-participants: uint,
    peak-staked: uint,
    creation-block: uint
  }
)

;; Governance Maps
(define-map governance-proposals
  uint
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposer: principal,
    votes-for: uint,
    votes-against: uint,
    end-block: uint,
    executed: bool,
    proposal-type: (string-ascii 50)
  }
)

(define-map user-votes
  {user: principal, proposal-id: uint}
  {
    vote: bool, ;; true for yes, false for no
    voting-power: uint,
    block-voted: uint
  }
)

(define-data-var next-proposal-id uint u1)

;; Input validation functions
(define-private (is-valid-string (input (string-ascii 50)))
  (> (len input) u0)
)

(define-private (is-valid-long-string (input (string-ascii 100)))
  (> (len input) u0)
)

(define-private (is-valid-description (input (string-ascii 500)))
  (> (len input) u0)
)

(define-private (is-valid-pool-id (pool-id uint))
  (and (> pool-id u0) (<= pool-id (var-get total-pools)))
)

(define-private (is-valid-amount (amount uint))
  (> amount u0)
)

(define-private (is-valid-principal (principal-input principal))
  (not (is-eq principal-input (as-contract tx-sender)))
)

;; Read-only functions for token information
(define-read-only (get-name)
  (ok REWARD-TOKEN-NAME)
)

(define-read-only (get-symbol)
  (ok REWARD-TOKEN-SYMBOL)
)

(define-read-only (get-decimals)
  (ok REWARD-TOKEN-DECIMALS)
)

(define-read-only (get-balance (account principal))
  (ok (ft-get-balance reward-token account))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply reward-token))
)

;; Utility functions
(define-private (is-contract-owner (user principal))
  (is-eq user CONTRACT-OWNER)
)

(define-private (is-emergency-admin (user principal))
  (match (var-get emergency-admin)
    admin (is-eq user admin)
    false
  )
)

(define-private (can-admin (user principal))
  (or (is-contract-owner user) (is-emergency-admin user))
)

(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Helper function for emergency withdrawals
(define-private (execute-emergency-transfer (token <ft-trait>) (amount uint) (recipient principal))
  (as-contract (contract-call? token transfer amount (as-contract tx-sender) recipient none))
)

;; Pool management functions
(define-public (create-reward-pool 
  (name (string-ascii 50))
  (reward-rate uint)
  (min-stake-period uint)
  (max-stake-period uint))
  (let
    (
      (current-pools (var-get total-pools))
      (new-pool-id (+ current-pools u1))
      (current-height stacks-block-height)
    )
    (asserts! (not (is-contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (< current-pools MAX-POOLS) ERR-INVALID-AMOUNT)
    (asserts! (> reward-rate u0) ERR-INVALID-AMOUNT)
    (asserts! (< min-stake-period max-stake-period) ERR-INVALID-PERIOD)
    (asserts! (>= min-stake-period BLOCKS-PER-DAY) ERR-INVALID-PERIOD)
    (asserts! (is-valid-string name) ERR-INVALID-INPUT)
    
    ;; Create the pool using validated name directly
    (map-set reward-pools new-pool-id
      {
        name: name,
        reward-rate: reward-rate,
        total-staked: u0,
        min-stake-period: min-stake-period,
        max-stake-period: max-stake-period,
        active: true,
        created-at: current-height,
        creator: tx-sender
      }
    )
    
    ;; Initialize pool statistics
    (map-set pool-statistics new-pool-id
      {
        total-rewards-distributed: u0,
        total-participants: u0,
        peak-staked: u0,
        creation-block: current-height
      }
    )
    
    (var-set total-pools new-pool-id)
    (ok new-pool-id)
  )
)

(define-read-only (get-pool-info (pool-id uint))
  (map-get? reward-pools pool-id)
)

(define-read-only (get-pool-stats (pool-id uint))
  (map-get? pool-statistics pool-id)
)

;; Calculate stake multiplier based on period
(define-private (calculate-stake-multiplier (stake-period uint))
  (let
    (
      (days (/ stake-period BLOCKS-PER-DAY))
    )
    (if (<= days u7)
      u100  ;; 1x multiplier
      (if (<= days u30)
        u110  ;; 1.1x multiplier
        (if (<= days u90)
          u125  ;; 1.25x multiplier
          (if (<= days u365)
            u150  ;; 1.5x multiplier
            u200  ;; 2x multiplier for > 1 year
          )
        )
      )
    )
  )
)

;; Staking functions
(define-public (stake-tokens (pool-id uint) (amount uint) (stake-period uint))
  (let
    (
      (pool-info (unwrap! (get-pool-info pool-id) ERR-POOL-NOT-FOUND))
      (user-balance (ft-get-balance reward-token tx-sender))
      (multiplier (calculate-stake-multiplier stake-period))
      (current-height stacks-block-height)
      (current-stake (default-to 
        {amount: u0, stake-start: u0, stake-period: u0, last-claim: u0, multiplier: u0}
        (map-get? user-stakes {user: tx-sender, pool-id: pool-id})
      ))
    )
    
    (asserts! (not (is-contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-pool-id pool-id) ERR-INVALID-INPUT)
    (asserts! (is-valid-amount amount) ERR-INVALID-INPUT)
    (asserts! (get active pool-info) ERR-POOL-NOT-FOUND)
    (asserts! (>= amount MIN-STAKE-AMOUNT) ERR-INVALID-AMOUNT)
    (asserts! (>= user-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= stake-period (get min-stake-period pool-info)) ERR-INVALID-PERIOD)
    (asserts! (<= stake-period (get max-stake-period pool-info)) ERR-INVALID-PERIOD)
    
    ;; Transfer tokens to contract (lock them)
    (try! (ft-transfer? reward-token amount tx-sender (as-contract tx-sender)))
    
    ;; Update user stake
    (map-set user-stakes {user: tx-sender, pool-id: pool-id}
      {
        amount: (+ (get amount current-stake) amount),
        stake-start: current-height,
        stake-period: stake-period,
        last-claim: current-height,
        multiplier: multiplier
      }
    )
    
    ;; Update pool total
    (map-set reward-pools pool-id
      (merge pool-info {total-staked: (+ (get total-staked pool-info) amount)})
    )
    
    ;; Update pool statistics
    (let
      (
        (current-stats (unwrap! (get-pool-stats pool-id) ERR-POOL-NOT-FOUND))
        (new-total (+ (get total-staked pool-info) amount))
      )
      (map-set pool-statistics pool-id
        (merge current-stats 
          {
            total-participants: (if (is-eq (get amount current-stake) u0)
              (+ (get total-participants current-stats) u1)
              (get total-participants current-stats)
            ),
            peak-staked: (if (> new-total (get peak-staked current-stats))
              new-total
              (get peak-staked current-stats)
            )
          }
        )
      )
    )
    
    (ok true)
  )
)

;; Calculate pending rewards for a user in a pool
(define-private (calculate-user-rewards (user principal) (pool-id uint))
  (let
    (
      (pool-info (unwrap! (get-pool-info pool-id) ERR-REWARD-CALCULATION-FAILED))
      (user-stake (unwrap! (map-get? user-stakes {user: user, pool-id: pool-id}) ERR-NOT-FOUND))
      (current-height stacks-block-height)
      (blocks-passed (- current-height (get last-claim user-stake)))
      (base-reward (* (* (get amount user-stake) (get reward-rate pool-info)) blocks-passed))
      (multiplier (get multiplier user-stake))
    )
    (ok (/ (* base-reward multiplier) u100))
  )
)

(define-read-only (get-pending-rewards (user principal) (pool-id uint))
  (calculate-user-rewards user pool-id)
)

;; Claim rewards
(define-public (claim-rewards (pool-id uint))
  (let
    (
      (pending-rewards (unwrap! (calculate-user-rewards tx-sender pool-id) ERR-REWARD-CALCULATION-FAILED))
      (user-stake (unwrap! (map-get? user-stakes {user: tx-sender, pool-id: pool-id}) ERR-NOT-FOUND))
      (current-height stacks-block-height)
      (current-rewards (default-to
        {total-earned: u0, total-claimed: u0, pending-rewards: u0, last-update: u0}
        (map-get? user-rewards tx-sender)
      ))
    )
    
    (asserts! (not (is-contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-pool-id pool-id) ERR-INVALID-INPUT)
    (asserts! (> pending-rewards u0) ERR-INVALID-AMOUNT)
    
    ;; Mint rewards to user
    (try! (as-contract (ft-mint? reward-token pending-rewards tx-sender)))
    
    ;; Update user stake claim time
    (map-set user-stakes {user: tx-sender, pool-id: pool-id}
      (merge user-stake {last-claim: current-height})
    )
    
    ;; Update user rewards tracking
    (map-set user-rewards tx-sender
      {
        total-earned: (+ (get total-earned current-rewards) pending-rewards),
        total-claimed: (+ (get total-claimed current-rewards) pending-rewards),
        pending-rewards: u0,
        last-update: current-height
      }
    )
    
    ;; Update pool statistics
    (let
      (
        (current-stats (unwrap! (get-pool-stats pool-id) ERR-POOL-NOT-FOUND))
      )
      (map-set pool-statistics pool-id
        (merge current-stats
          {total-rewards-distributed: (+ (get total-rewards-distributed current-stats) pending-rewards)}
        )
      )
    )
    
    (ok pending-rewards)
  )
)

;; Unstake tokens
(define-public (unstake-tokens (pool-id uint) (amount uint))
  (let
    (
      (pool-info (unwrap! (get-pool-info pool-id) ERR-POOL-NOT-FOUND))
      (user-stake (unwrap! (map-get? user-stakes {user: tx-sender, pool-id: pool-id}) ERR-NOT-FOUND))
      (current-height stacks-block-height)
      (stake-end (+ (get stake-start user-stake) (get stake-period user-stake)))
    )
    
    (asserts! (not (is-contract-paused)) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-pool-id pool-id) ERR-INVALID-INPUT)
    (asserts! (is-valid-amount amount) ERR-INVALID-INPUT)
    (asserts! (>= current-height stake-end) ERR-STAKING-LOCKED)
    (asserts! (>= (get amount user-stake) amount) ERR-INSUFFICIENT-BALANCE)
    
    ;; Claim any pending rewards first
    (try! (claim-rewards pool-id))
    
    ;; Transfer tokens back to user
    (try! (as-contract (ft-transfer? reward-token amount (as-contract tx-sender) tx-sender)))
    
    ;; Update user stake
    (let
      (
        (remaining-amount (- (get amount user-stake) amount))
      )
      (if (is-eq remaining-amount u0)
        (map-delete user-stakes {user: tx-sender, pool-id: pool-id})
        (map-set user-stakes {user: tx-sender, pool-id: pool-id}
          (merge user-stake {amount: remaining-amount})
        )
      )
    )
    
    ;; Update pool total
    (let
      (
        (current-total-staked (get total-staked pool-info))
        (new-total-staked (- current-total-staked amount))
      )
      (map-set reward-pools pool-id
        (merge pool-info {total-staked: new-total-staked})
      )
    )
    
    (ok true)
  )
)

;; Governance functions
(define-public (create-proposal 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (proposal-type (string-ascii 50))
  (voting-period uint))
  (let
    (
      (proposer-balance (ft-get-balance reward-token tx-sender))
      (proposal-id (var-get next-proposal-id))
      (current-height stacks-block-height)
    )
    
    (asserts! (var-get governance-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-long-string title) ERR-INVALID-INPUT)
    (asserts! (is-valid-description description) ERR-INVALID-INPUT)
    (asserts! (is-valid-string proposal-type) ERR-INVALID-INPUT)
    (asserts! (>= proposer-balance GOVERNANCE-THRESHOLD) ERR-INSUFFICIENT-BALANCE)
    (asserts! (> voting-period u0) ERR-INVALID-PERIOD)
    (asserts! (<= voting-period (* BLOCKS-PER-DAY u30)) ERR-INVALID-PERIOD)
    
    (map-set governance-proposals proposal-id
      {
        title: title,
        description: description,
        proposer: tx-sender,
        votes-for: u0,
        votes-against: u0,
        end-block: (+ current-height voting-period),
        executed: false,
        proposal-type: proposal-type
      }
    )
    
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

(define-public (vote-on-proposal (proposal-id uint) (vote bool))
  (let
    (
      (proposal (unwrap! (map-get? governance-proposals proposal-id) ERR-INVALID-PROPOSAL))
      (voter-balance (ft-get-balance reward-token tx-sender))
      (current-height stacks-block-height)
      (existing-vote (map-get? user-votes {user: tx-sender, proposal-id: proposal-id}))
    )
    
    (asserts! (var-get governance-enabled) ERR-NOT-AUTHORIZED)
    (asserts! (> proposal-id u0) ERR-INVALID-INPUT)
    (asserts! (< current-height (get end-block proposal)) ERR-INVALID-PROPOSAL)
    (asserts! (> voter-balance u0) ERR-INSUFFICIENT-BALANCE)
    (asserts! (is-none existing-vote) ERR-ALREADY-EXISTS)
    
    ;; Record the vote
    (map-set user-votes {user: tx-sender, proposal-id: proposal-id}
      {
        vote: vote,
        voting-power: voter-balance,
        block-voted: current-height
      }
    )
    
    ;; Update proposal vote counts
    (if vote
      (map-set governance-proposals proposal-id
        (merge proposal {votes-for: (+ (get votes-for proposal) voter-balance)})
      )
      (map-set governance-proposals proposal-id
        (merge proposal {votes-against: (+ (get votes-against proposal) voter-balance)})
      )
    )
    
    (ok true)
  )
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? governance-proposals proposal-id)
)

(define-read-only (get-user-vote (user principal) (proposal-id uint))
  (map-get? user-votes {user: user, proposal-id: proposal-id})
)

;; Administrative functions
(define-public (pause-contract)
  (begin
    (asserts! (can-admin tx-sender) ERR-NOT-AUTHORIZED)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (can-admin tx-sender) ERR-NOT-AUTHORIZED)
    (var-set contract-paused false)
    (ok true)
  )
)

(define-public (set-emergency-admin (admin (optional principal)))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    ;; Handle optional principal validation and setting
    (match admin
      some-admin (begin
        (asserts! (is-valid-principal some-admin) ERR-INVALID-INPUT)
        (var-set emergency-admin (some some-admin))
      )
      (var-set emergency-admin none)
    )
    (ok true)
  )
)

(define-public (update-pool-status (pool-id uint) (active bool))
  (let
    (
      (pool-info (unwrap! (get-pool-info pool-id) ERR-POOL-NOT-FOUND))
    )
    (asserts! (can-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-pool-id pool-id) ERR-INVALID-INPUT)
    (map-set reward-pools pool-id
      (merge pool-info {active: active})
    )
    (ok true)
  )
)

(define-public (update-protocol-fee (new-rate uint))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= new-rate u1000) ERR-INVALID-AMOUNT) ;; Max 10%
    (var-set protocol-fee-rate new-rate)
    (ok true)
  )
)

;; Emergency functions - Removing trait contract support to avoid unchecked data warnings
;; Note: This function has been simplified to only support native token emergency withdrawals
;; External token withdrawals should be handled through specific contract calls outside this contract

;; Emergency withdraw for the native reward token
(define-public (emergency-withdraw-native (amount uint) (recipient principal))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-contract-paused) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-amount amount) ERR-INVALID-INPUT)
    (asserts! (is-valid-principal recipient) ERR-INVALID-INPUT)
    (as-contract (ft-transfer? reward-token amount (as-contract tx-sender) recipient))
  )
)

;; Read-only helper functions
(define-read-only (get-user-stake-info (user principal) (pool-id uint))
  (map-get? user-stakes {user: user, pool-id: pool-id})
)

(define-read-only (get-user-reward-info (user principal))
  (map-get? user-rewards user)
)

(define-read-only (get-total-pools)
  (var-get total-pools)
)

(define-read-only (get-protocol-info)
  {
    total-pools: (var-get total-pools),
    contract-paused: (var-get contract-paused),
    protocol-fee-rate: (var-get protocol-fee-rate),
    governance-enabled: (var-get governance-enabled),
    total-supply: (ft-get-supply reward-token)
  }
)

;; Token transfer function for external use
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-amount amount) ERR-INVALID-INPUT)
    (asserts! (is-valid-principal recipient) ERR-INVALID-INPUT)
    (ft-transfer? reward-token amount sender recipient)
  )
)