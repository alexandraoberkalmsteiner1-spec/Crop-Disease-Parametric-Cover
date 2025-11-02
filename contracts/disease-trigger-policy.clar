;; Disease Trigger Policy Contract
;; Trigger logic combining spectral and IoT thresholds for payout

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-unauthorized (err u301))
(define-constant err-policy-not-found (err u302))
(define-constant err-already-enrolled (err u303))
(define-constant err-insufficient-payment (err u304))
(define-constant err-policy-expired (err u305))
(define-constant err-policy-inactive (err u306))
(define-constant err-threshold-not-met (err u307))
(define-constant err-already-paid (err u308))
(define-constant err-payout-failed (err u309))

;; Policy parameters
(define-constant min-premium-amount u1000000) ;; 1 STX in micro-STX
(define-constant default-coverage-period u4320) ;; 30 days in blocks (~10min blocks)
(define-constant max-coverage-multiplier u10) ;; 10x premium max payout
(define-constant spectral-weight u40) ;; 40% weight
(define-constant iot-weight u60) ;; 60% weight
(define-constant combined-threshold u7000) ;; 70% combined risk triggers payout

;; Data Variables
(define-data-var policy-count uint u0)
(define-data-var total-premiums-collected uint u0)
(define-data-var total-payouts-made uint u0)
(define-data-var payout-count uint u0)
(define-data-var contract-balance uint u0)

;; Data Maps
(define-map policy-registry
  uint ;; policy-id
  {
    holder: principal,
    field-id: (string-ascii 32),
    premium-paid: uint,
    coverage-amount: uint,
    start-block: uint,
    end-block: uint,
    active: bool,
    triggered: bool,
    payout-made: bool,
    payout-amount: uint
  }
)

(define-map holder-policies
  principal ;; policy holder
  (list 50 uint) ;; list of policy-ids
)

(define-map field-policies
  (string-ascii 32) ;; field-id
  (list 100 uint) ;; list of policy-ids
)

(define-map policy-triggers
  uint ;; policy-id
  {
    spectral-risk: uint,
    iot-risk: uint,
    combined-risk: uint,
    triggered-block: uint,
    trigger-timestamp: uint
  }
)

(define-map payout-history
  uint ;; payout-id
  {
    policy-id: uint,
    recipient: principal,
    amount: uint,
    block-height: uint,
    timestamp: uint
  }
)

;; Policy Enrollment Functions

(define-public (enroll-policy
  (field-id (string-ascii 32))
  (coverage-amount uint)
  (coverage-blocks uint)
  )
  (let
    (
      (policy-id (+ (var-get policy-count) u1))
      (premium-amount (/ coverage-amount max-coverage-multiplier))
      (end-block (+ stacks-block-height coverage-blocks))
    )
    ;; Validations
    (asserts! (>= premium-amount min-premium-amount) err-insufficient-payment)
    (asserts! (<= coverage-blocks default-coverage-period) err-policy-expired)
    
    ;; Transfer premium from holder to contract
    (try! (stx-transfer? premium-amount tx-sender (as-contract tx-sender)))
    
    ;; Create policy
    (map-set policy-registry policy-id {
      holder: tx-sender,
      field-id: field-id,
      premium-paid: premium-amount,
      coverage-amount: coverage-amount,
      start-block: stacks-block-height,
      end-block: end-block,
      active: true,
      triggered: false,
      payout-made: false,
      payout-amount: u0
    })
    
    ;; Update holder policies
    (match (map-get? holder-policies tx-sender)
      existing-policies
        (map-set holder-policies tx-sender (unwrap-panic (as-max-len? (append existing-policies policy-id) u50)))
      (map-set holder-policies tx-sender (list policy-id))
    )
    
    ;; Update field policies
    (match (map-get? field-policies field-id)
      existing-policies
        (map-set field-policies field-id (unwrap-panic (as-max-len? (append existing-policies policy-id) u100)))
      (map-set field-policies field-id (list policy-id))
    )
    
    ;; Update counters
    (var-set policy-count policy-id)
    (var-set total-premiums-collected (+ (var-get total-premiums-collected) premium-amount))
    (var-set contract-balance (+ (var-get contract-balance) premium-amount))
    
    (ok policy-id)
  )
)

(define-public (cancel-policy (policy-id uint))
  (match (map-get? policy-registry policy-id)
    policy
      (begin
        (asserts! (is-eq tx-sender (get holder policy)) err-unauthorized)
        (asserts! (get active policy) err-policy-inactive)
        (asserts! (not (get triggered policy)) err-already-paid)
        (map-set policy-registry policy-id (merge policy { active: false }))
        (ok true)
      )
    err-policy-not-found
  )
)

;; Trigger Evaluation Functions

(define-public (evaluate-trigger
  (policy-id uint)
  (spectral-risk uint)
  (iot-risk uint)
  )
  (let
    (
      (combined-risk (/ (+ (* spectral-risk spectral-weight) (* iot-risk iot-weight)) u100))
    )
    (match (map-get? policy-registry policy-id)
      policy
        (begin
          ;; Validations
          (asserts! (get active policy) err-policy-inactive)
          (asserts! (<= stacks-block-height (get end-block policy)) err-policy-expired)
          (asserts! (not (get triggered policy)) err-already-paid)
          
          ;; Check if threshold is met
          (if (>= combined-risk combined-threshold)
            (begin
              ;; Mark as triggered
              (map-set policy-registry policy-id (merge policy { triggered: true }))
              
              ;; Store trigger details
              (map-set policy-triggers policy-id {
                spectral-risk: spectral-risk,
                iot-risk: iot-risk,
                combined-risk: combined-risk,
                triggered-block: stacks-block-height,
                trigger-timestamp: u0
              })
              
              ;; Process payout
              (try! (execute-payout policy-id))
              (ok true)
            )
            err-threshold-not-met
          )
        )
      err-policy-not-found
    )
  )
)

(define-private (execute-payout (policy-id uint))
  (match (map-get? policy-registry policy-id)
    policy
      (let
        (
          (payout-id (+ (var-get payout-count) u1))
          (payout-amount (get coverage-amount policy))
          (recipient (get holder policy))
        )
        ;; Validations
        (asserts! (not (get payout-made policy)) err-already-paid)
        (asserts! (>= (var-get contract-balance) payout-amount) err-payout-failed)
        
        ;; Transfer payout
        (try! (as-contract (stx-transfer? payout-amount tx-sender recipient)))
        
        ;; Update policy
        (map-set policy-registry policy-id (merge policy {
          payout-made: true,
          payout-amount: payout-amount,
          active: false
        }))
        
        ;; Record payout
        (map-set payout-history payout-id {
          policy-id: policy-id,
          recipient: recipient,
          amount: payout-amount,
          block-height: stacks-block-height,
          timestamp: u0
        })
        
        ;; Update counters
        (var-set payout-count payout-id)
        (var-set total-payouts-made (+ (var-get total-payouts-made) payout-amount))
        (var-set contract-balance (- (var-get contract-balance) payout-amount))
        
        (ok payout-id)
      )
    err-policy-not-found
  )
)

;; Administrative Functions

(define-public (fund-contract (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set contract-balance (+ (var-get contract-balance) amount))
    (ok true)
  )
)

(define-public (withdraw-funds (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (>= (var-get contract-balance) amount) err-insufficient-payment)
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set contract-balance (- (var-get contract-balance) amount))
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-policy (policy-id uint))
  (map-get? policy-registry policy-id)
)

(define-read-only (get-holder-policies (holder principal))
  (map-get? holder-policies holder)
)

(define-read-only (get-field-policies (field-id (string-ascii 32)))
  (map-get? field-policies field-id)
)

(define-read-only (get-policy-trigger (policy-id uint))
  (map-get? policy-triggers policy-id)
)

(define-read-only (get-payout (payout-id uint))
  (map-get? payout-history payout-id)
)

(define-read-only (is-policy-active (policy-id uint))
  (match (map-get? policy-registry policy-id)
    policy (and (get active policy) (<= stacks-block-height (get end-block policy)))
    false
  )
)

(define-read-only (is-policy-triggered (policy-id uint))
  (match (map-get? policy-registry policy-id)
    policy (get triggered policy)
    false
  )
)

(define-read-only (calculate-combined-risk (spectral-risk uint) (iot-risk uint))
  (/ (+ (* spectral-risk spectral-weight) (* iot-risk iot-weight)) u100)
)

(define-read-only (is-trigger-threshold-met (combined-risk uint))
  (>= combined-risk combined-threshold)
)

(define-read-only (get-policy-count)
  (var-get policy-count)
)

(define-read-only (get-total-premiums)
  (var-get total-premiums-collected)
)

(define-read-only (get-total-payouts)
  (var-get total-payouts-made)
)

(define-read-only (get-contract-balance)
  (var-get contract-balance)
)

(define-read-only (get-payout-count)
  (var-get payout-count)
)

(define-read-only (get-min-premium)
  min-premium-amount
)

(define-read-only (get-coverage-multiplier)
  max-coverage-multiplier
)

;; title: disease-trigger-policy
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

