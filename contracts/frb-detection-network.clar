;; FRB Detection Network Contract
;; Manages radio telescope array registration and coordination
;; Handles real-time signal processing and detection alerts
;; Coordinates between multiple observatory nodes

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-observatory (err u101))
(define-constant err-observatory-exists (err u102))
(define-constant err-invalid-detection (err u103))
(define-constant err-detection-exists (err u104))
(define-constant min-frequency u400000000) ;; 400 MHz minimum
(define-constant max-frequency u10000000000) ;; 10 GHz maximum

;; Data Variables
(define-data-var observatory-counter uint u0)
(define-data-var detection-counter uint u0)
(define-data-var network-status bool true)

;; Observatory Data Structure
(define-map observatories
    { observatory-id: uint }
    {
        name: (string-ascii 50),
        operator: principal,
        location: { latitude: int, longitude: int },
        frequency-range: { min-freq: uint, max-freq: uint },
        sensitivity: uint, ;; minimum detectable flux in mJy
        status: (string-ascii 20),
        registration-block: uint,
        total-detections: uint
    }
)

;; FRB Detection Data Structure
(define-map detections
    { detection-id: uint }
    {
        observatory-id: uint,
        timestamp: uint,
        duration: uint, ;; milliseconds
        flux-density: uint, ;; mJy
        frequency: uint, ;; Hz
        bandwidth: uint, ;; Hz
        dispersion-measure: uint, ;; pc cm^-3 * 1000
        snr: uint, ;; signal-to-noise ratio * 10
        confidence: uint, ;; percentage
        verified: bool,
        detection-block: uint
    }
)

;; Observatory by operator mapping
(define-map observatory-operators
    { operator: principal }
    { observatory-id: uint }
)

;; Public Functions

;; Register a new observatory in the network
(define-public (register-observatory 
    (name (string-ascii 50))
    (location { latitude: int, longitude: int })
    (frequency-range { min-freq: uint, max-freq: uint })
    (sensitivity uint)
)
    (let 
        (
            (new-id (+ (var-get observatory-counter) u1))
            (min-freq (get min-freq frequency-range))
            (max-freq (get max-freq frequency-range))
        )
        ;; Validate frequency range
        (asserts! (and (>= min-freq min-frequency) (<= max-freq max-frequency)) err-invalid-observatory)
        (asserts! (< min-freq max-freq) err-invalid-observatory)
        (asserts! (is-none (map-get? observatory-operators { operator: tx-sender })) err-observatory-exists)
        
        ;; Register the observatory
        (map-set observatories
            { observatory-id: new-id }
            {
                name: name,
                operator: tx-sender,
                location: location,
                frequency-range: frequency-range,
                sensitivity: sensitivity,
                status: "active",
                registration-block: stacks-block-height,
                total-detections: u0
            }
        )
        
        ;; Map operator to observatory
        (map-set observatory-operators
            { operator: tx-sender }
            { observatory-id: new-id }
        )
        
        ;; Update counter
        (var-set observatory-counter new-id)
        
        (ok new-id)
    )
)

;; Report a new FRB detection
(define-public (report-detection
    (timestamp uint)
    (duration uint)
    (flux-density uint)
    (frequency uint)
    (bandwidth uint)
    (dispersion-measure uint)
    (snr uint)
    (confidence uint)
)
    (let
        (
            (operator-info (unwrap! (map-get? observatory-operators { operator: tx-sender }) err-invalid-observatory))
            (observatory-id (get observatory-id operator-info))
            (new-detection-id (+ (var-get detection-counter) u1))
        )
        ;; Validate detection parameters
        (asserts! (> duration u0) err-invalid-detection)
        (asserts! (> flux-density u0) err-invalid-detection)
        (asserts! (and (>= frequency min-frequency) (<= frequency max-frequency)) err-invalid-detection)
        (asserts! (> bandwidth u0) err-invalid-detection)
        (asserts! (> snr u0) err-invalid-detection)
        (asserts! (and (>= confidence u1) (<= confidence u100)) err-invalid-detection)
        
        ;; Record the detection
        (map-set detections
            { detection-id: new-detection-id }
            {
                observatory-id: observatory-id,
                timestamp: timestamp,
                duration: duration,
                flux-density: flux-density,
                frequency: frequency,
                bandwidth: bandwidth,
                dispersion-measure: dispersion-measure,
                snr: snr,
                confidence: confidence,
                verified: false,
                detection-block: stacks-block-height
            }
        )
        
        ;; Update observatory detection count
        (match (map-get? observatories { observatory-id: observatory-id })
            observatory-data
            (map-set observatories
                { observatory-id: observatory-id }
                (merge observatory-data { total-detections: (+ (get total-detections observatory-data) u1) })
            )
            false
        )
        
        ;; Update detection counter
        (var-set detection-counter new-detection-id)
        
        (ok new-detection-id)
    )
)

;; Update observatory status (admin only)
(define-public (update-observatory-status (observatory-id uint) (new-status (string-ascii 20)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-some (map-get? observatories { observatory-id: observatory-id })) err-invalid-observatory)
        
        (match (map-get? observatories { observatory-id: observatory-id })
            observatory-data
            (map-set observatories
                { observatory-id: observatory-id }
                (merge observatory-data { status: new-status })
            )
            false
        )
        (ok true)
    )
)

;; Read-only functions

;; Get observatory information
(define-read-only (get-observatory (observatory-id uint))
    (map-get? observatories { observatory-id: observatory-id })
)

;; Get detection information
(define-read-only (get-detection (detection-id uint))
    (map-get? detections { detection-id: detection-id })
)

;; Get observatory by operator
(define-read-only (get-observatory-by-operator (operator principal))
    (match (map-get? observatory-operators { operator: operator })
        operator-info (map-get? observatories { observatory-id: (get observatory-id operator-info) })
        none
    )
)

;; Get network statistics
(define-read-only (get-network-stats)
    {
        total-observatories: (var-get observatory-counter),
        total-detections: (var-get detection-counter),
        network-status: (var-get network-status)
    }
)

;; Get detection count for observatory
(define-read-only (get-observatory-detections (observatory-id uint))
    (match (map-get? observatories { observatory-id: observatory-id })
        observatory-data (get total-detections observatory-data)
        u0
    )
)

