;; Hyperspectral Oracle Contract
;; Satellite hyperspectral anomaly detection feed for disease signatures

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-invalid-data (err u102))
(define-constant err-stale-data (err u103))
(define-constant err-reading-not-found (err u104))
(define-constant err-oracle-not-found (err u105))

;; Data thresholds
(define-constant max-disease-risk u10000) ;; 100.00% in basis points
(define-constant max-staleness-blocks u144) ;; ~24 hours at 10min blocks

;; Data Variables
(define-data-var oracle-count uint u0)
(define-data-var reading-count uint u0)
(define-data-var min-risk-threshold uint u2500) ;; 25.00% default threshold

;; Data Maps
(define-map authorized-oracles principal bool)
(define-map oracle-metadata 
  principal 
  {
    name: (string-ascii 64),
    active: bool,
    last-update: uint,
    total-readings: uint
  }
)

(define-map spectral-readings
  uint ;; reading-id
  {
    oracle: principal,
    field-id: (string-ascii 32),
    disease-risk-score: uint, ;; 0-10000 (basis points)
    spectral-anomaly-index: uint, ;; 0-10000
    confidence-level: uint, ;; 0-10000
    block-height: uint,
    timestamp: uint
  }
)

(define-map field-latest-reading
  (string-ascii 32) ;; field-id
  uint ;; reading-id
)

(define-map field-risk-history
  { field-id: (string-ascii 32), reading-id: uint }
  {
    risk-score: uint,
    block-height: uint
  }
)

;; Authorization Functions

(define-public (authorize-oracle (oracle principal) (name (string-ascii 64)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-oracles oracle true)
    (map-set oracle-metadata oracle {
      name: name,
      active: true,
      last-update: stacks-block-height,
      total-readings: u0
    })
    (var-set oracle-count (+ (var-get oracle-count) u1))
    (ok true)
  )
)

(define-public (deactivate-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? oracle-metadata oracle)
      metadata (begin
        (map-set oracle-metadata oracle (merge metadata { active: false }))
        (ok true)
      )
      err-oracle-not-found
    )
  )
)

(define-public (update-risk-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-threshold max-disease-risk) err-invalid-data)
    (var-set min-risk-threshold new-threshold)
    (ok true)
  )
)

;; Core Oracle Functions

(define-public (submit-spectral-reading
  (field-id (string-ascii 32))
  (disease-risk-score uint)
  (spectral-anomaly-index uint)
  (confidence-level uint)
  (timestamp uint)
  )
  (let
    (
      (reading-id (+ (var-get reading-count) u1))
      (oracle tx-sender)
    )
    ;; Validations
    (asserts! (is-oracle-authorized oracle) err-unauthorized)
    (asserts! (is-oracle-active oracle) err-unauthorized)
    (asserts! (<= disease-risk-score max-disease-risk) err-invalid-data)
    (asserts! (<= spectral-anomaly-index max-disease-risk) err-invalid-data)
    (asserts! (<= confidence-level max-disease-risk) err-invalid-data)
    
    ;; Store reading
    (map-set spectral-readings reading-id {
      oracle: oracle,
      field-id: field-id,
      disease-risk-score: disease-risk-score,
      spectral-anomaly-index: spectral-anomaly-index,
      confidence-level: confidence-level,
      block-height: stacks-block-height,
      timestamp: timestamp
    })
    
    ;; Update latest reading for field
    (map-set field-latest-reading field-id reading-id)
    
    ;; Store in history
    (map-set field-risk-history 
      { field-id: field-id, reading-id: reading-id }
      { risk-score: disease-risk-score, block-height: stacks-block-height }
    )
    
    ;; Update oracle metadata
    (match (map-get? oracle-metadata oracle)
      metadata (map-set oracle-metadata oracle 
        (merge metadata {
          last-update: stacks-block-height,
          total-readings: (+ (get total-readings metadata) u1)
        })
      )
      false
    )
    
    ;; Update reading count
    (var-set reading-count reading-id)
    (ok reading-id)
  )
)

;; Read-only Functions

(define-read-only (is-oracle-authorized (oracle principal))
  (default-to false (map-get? authorized-oracles oracle))
)

(define-read-only (is-oracle-active (oracle principal))
  (match (map-get? oracle-metadata oracle)
    metadata (get active metadata)
    false
  )
)

(define-read-only (get-oracle-info (oracle principal))
  (map-get? oracle-metadata oracle)
)

(define-read-only (get-reading (reading-id uint))
  (map-get? spectral-readings reading-id)
)

(define-read-only (get-latest-field-reading (field-id (string-ascii 32)))
  (match (map-get? field-latest-reading field-id)
    reading-id (map-get? spectral-readings reading-id)
    none
  )
)

(define-read-only (get-field-risk-score (field-id (string-ascii 32)))
  (match (get-latest-field-reading field-id)
    reading (some (get disease-risk-score reading))
    none
  )
)

(define-read-only (is-reading-stale (reading-id uint))
  (match (map-get? spectral-readings reading-id)
    reading 
      (let ((blocks-elapsed (- stacks-block-height (get block-height reading))))
        (> blocks-elapsed max-staleness-blocks)
      )
    true
  )
)

(define-read-only (check-disease-threshold (field-id (string-ascii 32)))
  (match (get-field-risk-score field-id)
    risk-score (>= risk-score (var-get min-risk-threshold))
    false
  )
)

(define-read-only (get-current-threshold)
  (var-get min-risk-threshold)
)

(define-read-only (get-oracle-count)
  (var-get oracle-count)
)

(define-read-only (get-reading-count)
  (var-get reading-count)
)

(define-read-only (get-field-history (field-id (string-ascii 32)) (reading-id uint))
  (map-get? field-risk-history { field-id: field-id, reading-id: reading-id })
)

;; title: hyperspectral-oracle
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

