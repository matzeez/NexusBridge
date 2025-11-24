;; NexusBridge - Cross-Asset Bridge Protocol for Stacks
;; Allows users to bridge token pairs and receive bridge credits

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-amount (err u101))
(define-constant err-insufficient-balance (err u102))
(define-constant err-bridge-not-found (err u103))
(define-constant err-slippage-exceeded (err u104))
(define-constant err-invalid-token (err u105))
(define-constant err-already-initialized (err u106))
(define-constant err-not-initialized (err u107))
(define-constant err-transfer-failed (err u108))

;; Data Variables
(define-data-var bridge-toll-rate uint u30) ;; 0.3% fee (30 basis points)
(define-data-var nexus-treasury principal contract-owner)
(define-data-var total-crossings uint u0)
(define-data-var contract-paused bool false)

;; Data Maps
(define-map bridge-channels
  { channel-id: uint }
  {
    origin-token: principal,
    destination-token: principal,
    origin-balance: uint,
    destination-balance: uint,
    total-credits: uint,
    active: bool
  }
)

(define-map traveler-credits
  { traveler: principal, channel-id: uint }
  { credit-balance: uint }
)

(define-map channel-counter
  { counter: bool }
  { value: uint }
)

(define-map crossing-history
  { crossing-id: uint }
  {
    traveler: principal,
    channel-id: uint,
    amount-bridged: uint,
    credits-received: uint,
    timestamp: uint
  }
)

;; Initialize channel counter
(map-set channel-counter { counter: true } { value: u0 })

;; Read-only functions
(define-read-only (get-bridge-toll-rate)
  (ok (var-get bridge-toll-rate))
)

(define-read-only (get-nexus-treasury)
  (ok (var-get nexus-treasury))
)

(define-read-only (get-total-crossings)
  (ok (var-get total-crossings))
)

(define-read-only (is-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-channel (channel-id uint))
  (ok (map-get? bridge-channels { channel-id: channel-id }))
)

(define-read-only (get-traveler-credits (traveler principal) (channel-id uint))
  (ok (map-get? traveler-credits { traveler: traveler, channel-id: channel-id }))
)

(define-read-only (get-channel-count)
  (ok (default-to u0 (get value (map-get? channel-counter { counter: true }))))
)

(define-read-only (get-crossing-history (crossing-id uint))
  (ok (map-get? crossing-history { crossing-id: crossing-id }))
)

(define-read-only (calculate-bridge-credits (channel-id uint) (bridge-amount uint))
  (let (
    (channel (unwrap! (map-get? bridge-channels { channel-id: channel-id }) err-bridge-not-found))
    (origin-balance (get origin-balance channel))
    (destination-balance (get destination-balance channel))
    (total-credits (get total-credits channel))
    (toll (/ (* bridge-amount (var-get bridge-toll-rate)) u10000))
    (amount-after-toll (- bridge-amount toll))
    (origin-share (/ amount-after-toll u2))
    (destination-share (/ amount-after-toll u2))
  )
    (if (is-eq total-credits u0)
      (ok (* origin-share destination-share))
      (ok (/ (* (min origin-share destination-share) total-credits) (max origin-balance destination-balance)))
    )
  )
)

;; Private functions
(define-private (min (a uint) (b uint))
  (if (< a b) a b)
)

(define-private (max (a uint) (b uint))
  (if (> a b) a b)
)

(define-private (increment-channel-counter)
  (let (
    (current-count (default-to u0 (get value (map-get? channel-counter { counter: true }))))
    (new-count (+ current-count u1))
  )
    (map-set channel-counter { counter: true } { value: new-count })
    new-count
  )
)

;; Public functions
(define-public (establish-channel (origin-token principal) (destination-token principal))
  (let (
    (new-channel-id (increment-channel-counter))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (var-get contract-paused)) err-not-initialized)
    (asserts! (not (is-eq origin-token destination-token)) err-invalid-token)
    
    (ok (map-set bridge-channels
      { channel-id: new-channel-id }
      {
        origin-token: origin-token,
        destination-token: destination-token,
        origin-balance: u0,
        destination-balance: u0,
        total-credits: u0,
        active: true
      }
    ))
  )
)

(define-public (seed-channel (channel-id uint) (origin-amount uint) (destination-amount uint))
  (let (
    (channel (unwrap! (map-get? bridge-channels { channel-id: channel-id }) err-bridge-not-found))
  )
    (asserts! (get active channel) err-bridge-not-found)
    (asserts! (> origin-amount u0) err-invalid-amount)
    (asserts! (> destination-amount u0) err-invalid-amount)
    (asserts! (is-eq (get total-credits channel) u0) err-already-initialized)
    
    (let (
      (initial-credits (* origin-amount destination-amount))
      (traveler-current-credits (default-to u0 (get credit-balance (map-get? traveler-credits { traveler: tx-sender, channel-id: channel-id }))))
    )
      (map-set bridge-channels
        { channel-id: channel-id }
        (merge channel {
          origin-balance: origin-amount,
          destination-balance: destination-amount,
          total-credits: initial-credits
        })
      )
      
      (map-set traveler-credits
        { traveler: tx-sender, channel-id: channel-id }
        { credit-balance: (+ traveler-current-credits initial-credits) }
      )
      
      (ok initial-credits)
    )
  )
)

(define-public (cross-bridge (channel-id uint) (bridge-amount uint) (min-credits-out uint))
  (let (
    (channel (unwrap! (map-get? bridge-channels { channel-id: channel-id }) err-bridge-not-found))
    (origin-balance (get origin-balance channel))
    (destination-balance (get destination-balance channel))
    (total-credits (get total-credits channel))
  )
    (asserts! (not (var-get contract-paused)) err-not-initialized)
    (asserts! (get active channel) err-bridge-not-found)
    (asserts! (> bridge-amount u0) err-invalid-amount)
    (asserts! (> total-credits u0) err-not-initialized)
    
    (let (
      (toll (/ (* bridge-amount (var-get bridge-toll-rate)) u10000))
      (amount-after-toll (- bridge-amount toll))
      (origin-share (/ amount-after-toll u2))
      (destination-share (/ amount-after-toll u2))
      (credits-minted (/ (* (min origin-share destination-share) total-credits) (max origin-balance destination-balance)))
      (traveler-current-credits (default-to u0 (get credit-balance (map-get? traveler-credits { traveler: tx-sender, channel-id: channel-id }))))
      (current-crossing-count (var-get total-crossings))
    )
      (asserts! (>= credits-minted min-credits-out) err-slippage-exceeded)
      
      (map-set bridge-channels
        { channel-id: channel-id }
        (merge channel {
          origin-balance: (+ origin-balance origin-share),
          destination-balance: (+ destination-balance destination-share),
          total-credits: (+ total-credits credits-minted)
        })
      )
      
      (map-set traveler-credits
        { traveler: tx-sender, channel-id: channel-id }
        { credit-balance: (+ traveler-current-credits credits-minted) }
      )
      
      (map-set crossing-history
        { crossing-id: current-crossing-count }
        {
          traveler: tx-sender,
          channel-id: channel-id,
          amount-bridged: bridge-amount,
          credits-received: credits-minted,
          timestamp: stacks-block-height
        }
      )
      
      (var-set total-crossings (+ current-crossing-count u1))
      
      (ok credits-minted)
    )
  )
)

(define-public (exit-bridge (channel-id uint) (credits-to-burn uint) (min-amount-out uint))
  (let (
    (channel (unwrap! (map-get? bridge-channels { channel-id: channel-id }) err-bridge-not-found))
    (traveler-credits-data (unwrap! (map-get? traveler-credits { traveler: tx-sender, channel-id: channel-id }) err-insufficient-balance))
    (traveler-credit-balance (get credit-balance traveler-credits-data))
    (total-credits (get total-credits channel))
    (origin-balance (get origin-balance channel))
    (destination-balance (get destination-balance channel))
  )
    (asserts! (not (var-get contract-paused)) err-not-initialized)
    (asserts! (get active channel) err-bridge-not-found)
    (asserts! (> credits-to-burn u0) err-invalid-amount)
    (asserts! (>= traveler-credit-balance credits-to-burn) err-insufficient-balance)
    
    (let (
      (origin-out (/ (* credits-to-burn origin-balance) total-credits))
      (destination-out (/ (* credits-to-burn destination-balance) total-credits))
      (total-amount-out (+ origin-out destination-out))
    )
      (asserts! (>= total-amount-out min-amount-out) err-slippage-exceeded)
      
      (map-set bridge-channels
        { channel-id: channel-id }
        (merge channel {
          origin-balance: (- origin-balance origin-out),
          destination-balance: (- destination-balance destination-out),
          total-credits: (- total-credits credits-to-burn)
        })
      )
      
      (map-set traveler-credits
        { traveler: tx-sender, channel-id: channel-id }
        { credit-balance: (- traveler-credit-balance credits-to-burn) }
      )
      
      (ok total-amount-out)
    )
  )
)

;; Admin functions
(define-public (set-bridge-toll (new-toll uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-toll u1000) err-invalid-amount)
    (var-set bridge-toll-rate new-toll)
    (ok true)
  )
)

(define-public (set-nexus-treasury (new-treasury principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set nexus-treasury new-treasury)
    (ok true)
  )
)

(define-public (toggle-pause)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused (not (var-get contract-paused)))
    (ok (var-get contract-paused))
  )
)

(define-public (deactivate-channel (channel-id uint))
  (let (
    (channel (unwrap! (map-get? bridge-channels { channel-id: channel-id }) err-bridge-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set bridge-channels
      { channel-id: channel-id }
      (merge channel { active: false })
    ))
  )
)