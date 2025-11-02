;; Field IoT Gateway Contract
;; Soil moisture, leaf wetness, and canopy temp oracle aggregation

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-invalid-data (err u202))
(define-constant err-sensor-not-found (err u203))
(define-constant err-field-not-found (err u204))
(define-constant err-stale-data (err u205))

;; Data thresholds and limits
(define-constant max-moisture-level u10000) ;; 100.00% in basis points
(define-constant max-temperature u10000) ;; 100.00C * 100
(define-constant max-wetness-duration u14400) ;; 240 hours in minutes
(define-constant max-staleness-blocks u72) ;; ~12 hours at 10min blocks
(define-constant critical-wetness-threshold u1440) ;; 24 hours in minutes
(define-constant critical-moisture-threshold u8500) ;; 85% soil moisture

;; Data Variables
(define-data-var sensor-count uint u0)
(define-data-var field-count uint u0)
(define-data-var reading-count uint u0)
(define-data-var gateway-count uint u0)

;; Data Maps
(define-map authorized-gateways principal bool)
(define-map gateway-metadata
  principal
  {
    name: (string-ascii 64),
    location: (string-ascii 128),
    active: bool,
    total-readings: uint,
    last-update: uint
  }
)

(define-map registered-sensors
  (string-ascii 32) ;; sensor-id
  {
    field-id: (string-ascii 32),
    sensor-type: (string-ascii 16), ;; "moisture", "wetness", "temperature"
    gateway: principal,
    active: bool,
    calibration-offset: int,
    last-reading: uint
  }
)

(define-map field-registry
  (string-ascii 32) ;; field-id
  {
    location: (string-ascii 128),
    crop-type: (string-ascii 32),
    area-hectares: uint,
    active: bool,
    sensor-count: uint
  }
)

(define-map iot-readings
  uint ;; reading-id
  {
    sensor-id: (string-ascii 32),
    field-id: (string-ascii 32),
    soil-moisture: uint, ;; 0-10000 basis points
    leaf-wetness: uint, ;; duration in minutes
    canopy-temp: uint, ;; celsius * 100
    ambient-temp: uint, ;; celsius * 100
    gateway: principal,
    block-height: uint,
    timestamp: uint
  }
)

(define-map field-latest-reading
  (string-ascii 32) ;; field-id
  uint ;; reading-id
)

(define-map aggregated-risk-scores
  (string-ascii 32) ;; field-id
  {
    environmental-risk: uint, ;; 0-10000
    moisture-risk: uint,
    wetness-risk: uint,
    temperature-risk: uint,
    last-calculated: uint,
    reading-count: uint
  }
)

;; Gateway Management Functions

(define-public (register-gateway (gateway principal) (name (string-ascii 64)) (location (string-ascii 128)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set authorized-gateways gateway true)
    (map-set gateway-metadata gateway {
      name: name,
      location: location,
      active: true,
      total-readings: u0,
      last-update: stacks-block-height
    })
    (var-set gateway-count (+ (var-get gateway-count) u1))
    (ok true)
  )
)

(define-public (deactivate-gateway (gateway principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? gateway-metadata gateway)
      metadata (begin
        (map-set gateway-metadata gateway (merge metadata { active: false }))
        (ok true)
      )
      err-sensor-not-found
    )
  )
)

;; Field Management Functions

(define-public (register-field 
  (field-id (string-ascii 32))
  (location (string-ascii 128))
  (crop-type (string-ascii 32))
  (area-hectares uint)
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set field-registry field-id {
      location: location,
      crop-type: crop-type,
      area-hectares: area-hectares,
      active: true,
      sensor-count: u0
    })
    (var-set field-count (+ (var-get field-count) u1))
    (ok true)
  )
)

(define-public (register-sensor
  (sensor-id (string-ascii 32))
  (field-id (string-ascii 32))
  (sensor-type (string-ascii 16))
  (calibration-offset int)
  )
  (begin
    (asserts! (is-gateway-authorized tx-sender) err-unauthorized)
    (asserts! (is-some (map-get? field-registry field-id)) err-field-not-found)
    
    (map-set registered-sensors sensor-id {
      field-id: field-id,
      sensor-type: sensor-type,
      gateway: tx-sender,
      active: true,
      calibration-offset: calibration-offset,
      last-reading: u0
    })
    
    ;; Update field sensor count
    (match (map-get? field-registry field-id)
      field-data (map-set field-registry field-id
        (merge field-data { sensor-count: (+ (get sensor-count field-data) u1) })
      )
      false
    )
    
    (var-set sensor-count (+ (var-get sensor-count) u1))
    (ok true)
  )
)

;; Core IoT Functions

(define-public (submit-iot-reading
  (sensor-id (string-ascii 32))
  (field-id (string-ascii 32))
  (soil-moisture uint)
  (leaf-wetness uint)
  (canopy-temp uint)
  (ambient-temp uint)
  (timestamp uint)
  )
  (let
    (
      (reading-id (+ (var-get reading-count) u1))
      (gateway tx-sender)
    )
    ;; Validations
    (asserts! (is-gateway-authorized gateway) err-unauthorized)
    (asserts! (is-gateway-active gateway) err-unauthorized)
    (asserts! (<= soil-moisture max-moisture-level) err-invalid-data)
    (asserts! (<= leaf-wetness max-wetness-duration) err-invalid-data)
    (asserts! (<= canopy-temp max-temperature) err-invalid-data)
    (asserts! (<= ambient-temp max-temperature) err-invalid-data)
    
    ;; Store reading
    (map-set iot-readings reading-id {
      sensor-id: sensor-id,
      field-id: field-id,
      soil-moisture: soil-moisture,
      leaf-wetness: leaf-wetness,
      canopy-temp: canopy-temp,
      ambient-temp: ambient-temp,
      gateway: gateway,
      block-height: stacks-block-height,
      timestamp: timestamp
    })
    
    ;; Update latest reading
    (map-set field-latest-reading field-id reading-id)
    
    ;; Update sensor metadata
    (match (map-get? registered-sensors sensor-id)
      sensor (map-set registered-sensors sensor-id
        (merge sensor { last-reading: reading-id })
      )
      false
    )
    
    ;; Update gateway metadata
    (match (map-get? gateway-metadata gateway)
      metadata (map-set gateway-metadata gateway
        (merge metadata {
          total-readings: (+ (get total-readings metadata) u1),
          last-update: stacks-block-height
        })
      )
      false
    )
    
    ;; Calculate and update risk scores
    (unwrap-panic (calculate-environmental-risk field-id soil-moisture leaf-wetness canopy-temp))
    
    (var-set reading-count reading-id)
    (ok reading-id)
  )
)

(define-private (calculate-environmental-risk
  (field-id (string-ascii 32))
  (moisture uint)
  (wetness uint)
  (temp uint)
  )
  (let
    (
      (moisture-risk (if (>= moisture critical-moisture-threshold) u10000 (/ (* moisture u10000) critical-moisture-threshold)))
      (wetness-risk (if (>= wetness critical-wetness-threshold) u10000 (/ (* wetness u10000) critical-wetness-threshold)))
      (temp-risk (if (and (>= temp u2000) (<= temp u3500)) u8000 u2000)) ;; 20-35C is high risk
      (environmental-risk (/ (+ moisture-risk wetness-risk temp-risk) u3))
    )
    (match (map-get? aggregated-risk-scores field-id)
      existing-risk
        (map-set aggregated-risk-scores field-id {
          environmental-risk: environmental-risk,
          moisture-risk: moisture-risk,
          wetness-risk: wetness-risk,
          temperature-risk: temp-risk,
          last-calculated: stacks-block-height,
          reading-count: (+ (get reading-count existing-risk) u1)
        })
      (map-set aggregated-risk-scores field-id {
        environmental-risk: environmental-risk,
        moisture-risk: moisture-risk,
        wetness-risk: wetness-risk,
        temperature-risk: temp-risk,
        last-calculated: stacks-block-height,
        reading-count: u1
      })
    )
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (is-gateway-authorized (gateway principal))
  (default-to false (map-get? authorized-gateways gateway))
)

(define-read-only (is-gateway-active (gateway principal))
  (match (map-get? gateway-metadata gateway)
    metadata (get active metadata)
    false
  )
)

(define-read-only (get-gateway-info (gateway principal))
  (map-get? gateway-metadata gateway)
)

(define-read-only (get-field-info (field-id (string-ascii 32)))
  (map-get? field-registry field-id)
)

(define-read-only (get-sensor-info (sensor-id (string-ascii 32)))
  (map-get? registered-sensors sensor-id)
)

(define-read-only (get-reading (reading-id uint))
  (map-get? iot-readings reading-id)
)

(define-read-only (get-latest-field-reading (field-id (string-ascii 32)))
  (match (map-get? field-latest-reading field-id)
    reading-id (map-get? iot-readings reading-id)
    none
  )
)

(define-read-only (get-field-risk-scores (field-id (string-ascii 32)))
  (map-get? aggregated-risk-scores field-id)
)

(define-read-only (get-environmental-risk (field-id (string-ascii 32)))
  (match (map-get? aggregated-risk-scores field-id)
    risk-data (some (get environmental-risk risk-data))
    none
  )
)

(define-read-only (is-reading-stale (reading-id uint))
  (match (map-get? iot-readings reading-id)
    reading
      (let ((blocks-elapsed (- stacks-block-height (get block-height reading))))
        (> blocks-elapsed max-staleness-blocks)
      )
    true
  )
)

(define-read-only (get-sensor-count)
  (var-get sensor-count)
)

(define-read-only (get-field-count)
  (var-get field-count)
)

(define-read-only (get-reading-count)
  (var-get reading-count)
)

(define-read-only (get-gateway-count)
  (var-get gateway-count)
)

