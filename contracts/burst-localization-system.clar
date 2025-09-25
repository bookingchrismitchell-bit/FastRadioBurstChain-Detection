;; Burst Localization System Contract
;; Implements interferometric positioning algorithms
;; Manages precise sky coordinate calculations
;; Tracks source location accuracy metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-localization (err u201))
(define-constant err-localization-exists (err u202))
(define-constant err-invalid-coordinates (err u203))
(define-constant err-insufficient-stations (err u204))
(define-constant min-stations u3) ;; minimum stations for triangulation
(define-constant max-error-radius u3600000) ;; 1 degree in milliarcseconds

;; Data Variables
(define-data-var localization-counter uint u0)
(define-data-var active-localizations uint u0)

;; Localization Data Structure
(define-map localizations
    { localization-id: uint }
    {
        detection-id: uint,
        coordinating-station: principal,
        participating-stations: (list 10 uint),
        sky-position: { ra: uint, dec: int }, ;; RA in milliarcsec, Dec in milliarcsec
        position-error: { major-axis: uint, minor-axis: uint, angle: uint },
        confidence-level: uint, ;; percentage
        method: (string-ascii 20),
        baseline-length: uint, ;; maximum baseline in meters
        timestamp-precision: uint, ;; nanoseconds
        verification-status: (string-ascii 20),
        creation-block: uint
    }
)

;; Station Position Data
(define-map station-positions
    { station-id: uint }
    {
        x: int, ;; ECEF X coordinate in meters
        y: int, ;; ECEF Y coordinate in meters  
        z: int, ;; ECEF Z coordinate in meters
        uncertainty: uint, ;; position uncertainty in millimeters
        last-updated: uint
    }
)

;; Timing Measurements
(define-map timing-measurements
    { localization-id: uint, station-id: uint }
    {
        arrival-time: uint, ;; GPS time in nanoseconds
        time-uncertainty: uint, ;; uncertainty in nanoseconds
        signal-quality: uint, ;; quality metric 0-100
        processing-delay: uint ;; known system delays in nanoseconds
    }
)

;; Cross-correlation Results
(define-map correlations
    { localization-id: uint, station-pair: { station1: uint, station2: uint } }
    {
        time-delay: int, ;; delay in nanoseconds (can be negative)
        correlation-peak: uint, ;; correlation coefficient * 1000
        delay-uncertainty: uint, ;; uncertainty in nanoseconds
        snr: uint ;; signal-to-noise ratio * 10
    }
)

;; Public Functions

;; Register station position
(define-public (register-station-position
    (station-id uint)
    (x int)
    (y int) 
    (z int)
    (uncertainty uint)
)
    (begin
        ;; Validate coordinates (basic Earth radius check)
        (asserts! (and (>= x -6400000) (<= x 6400000)) err-invalid-coordinates)
        (asserts! (and (>= y -6400000) (<= y 6400000)) err-invalid-coordinates)
        (asserts! (and (>= z -6400000) (<= z 6400000)) err-invalid-coordinates)
        (asserts! (< uncertainty u1000000) err-invalid-coordinates) ;; less than 1km uncertainty
        
        (map-set station-positions
            { station-id: station-id }
            {
                x: x,
                y: y,
                z: z,
                uncertainty: uncertainty,
                last-updated: stacks-block-height
            }
        )
        (ok true)
    )
)

;; Submit timing measurement
(define-public (submit-timing-measurement
    (localization-id uint)
    (station-id uint)
    (arrival-time uint)
    (time-uncertainty uint)
    (signal-quality uint)
    (processing-delay uint)
)
    (begin
        ;; Validate parameters
        (asserts! (> arrival-time u0) err-invalid-localization)
        (asserts! (< time-uncertainty u1000000000) err-invalid-localization) ;; less than 1 second
        (asserts! (<= signal-quality u100) err-invalid-localization)
        
        (map-set timing-measurements
            { localization-id: localization-id, station-id: station-id }
            {
                arrival-time: arrival-time,
                time-uncertainty: time-uncertainty,
                signal-quality: signal-quality,
                processing-delay: processing-delay
            }
        )
        (ok true)
    )
)

;; Submit cross-correlation result
(define-public (submit-correlation
    (localization-id uint)
    (station1 uint)
    (station2 uint)
    (time-delay int)
    (correlation-peak uint)
    (delay-uncertainty uint)
    (snr uint)
)
    (begin
        ;; Validate parameters
        (asserts! (not (is-eq station1 station2)) err-invalid-localization)
        (asserts! (<= correlation-peak u1000) err-invalid-localization)
        (asserts! (< delay-uncertainty u1000000000) err-invalid-localization)
        
        (map-set correlations
            { localization-id: localization-id, station-pair: { station1: station1, station2: station2 } }
            {
                time-delay: time-delay,
                correlation-peak: correlation-peak,
                delay-uncertainty: delay-uncertainty,
                snr: snr
            }
        )
        (ok true)
    )
)

;; Create localization solution
(define-public (create-localization
    (detection-id uint)
    (participating-stations (list 10 uint))
    (sky-position { ra: uint, dec: int })
    (position-error { major-axis: uint, minor-axis: uint, angle: uint })
    (confidence-level uint)
    (method (string-ascii 20))
    (baseline-length uint)
    (timestamp-precision uint)
)
    (let
        (
            (new-id (+ (var-get localization-counter) u1))
            (station-count (len participating-stations))
        )
        ;; Validate parameters
        (asserts! (>= station-count min-stations) err-insufficient-stations)
        (asserts! (< (get ra sky-position) u1296000000) err-invalid-coordinates) ;; 24h * 54000000 milliarcsec
        (asserts! (and (>= (get dec sky-position) -324000000) (<= (get dec sky-position) 324000000)) err-invalid-coordinates) ;; +/-90 degrees
        (asserts! (<= (get major-axis position-error) max-error-radius) err-invalid-coordinates)
        (asserts! (<= confidence-level u100) err-invalid-localization)
        
        ;; Create localization record
        (map-set localizations
            { localization-id: new-id }
            {
                detection-id: detection-id,
                coordinating-station: tx-sender,
                participating-stations: participating-stations,
                sky-position: sky-position,
                position-error: position-error,
                confidence-level: confidence-level,
                method: method,
                baseline-length: baseline-length,
                timestamp-precision: timestamp-precision,
                verification-status: "pending",
                creation-block: stacks-block-height
            }
        )
        
        ;; Update counters
        (var-set localization-counter new-id)
        (var-set active-localizations (+ (var-get active-localizations) u1))
        
        (ok new-id)
    )
)

;; Update verification status (admin only)
(define-public (update-verification-status (localization-id uint) (status (string-ascii 20)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-some (map-get? localizations { localization-id: localization-id })) err-invalid-localization)
        
        (match (map-get? localizations { localization-id: localization-id })
            localization-data
            (map-set localizations
                { localization-id: localization-id }
                (merge localization-data { verification-status: status })
            )
            false
        )
        (ok true)
    )
)

;; Read-only functions

;; Get localization information
(define-read-only (get-localization (localization-id uint))
    (map-get? localizations { localization-id: localization-id })
)

;; Get station position
(define-read-only (get-station-position (station-id uint))
    (map-get? station-positions { station-id: station-id })
)

;; Get timing measurement
(define-read-only (get-timing-measurement (localization-id uint) (station-id uint))
    (map-get? timing-measurements { localization-id: localization-id, station-id: station-id })
)

;; Get correlation result
(define-read-only (get-correlation (localization-id uint) (station1 uint) (station2 uint))
    (map-get? correlations { localization-id: localization-id, station-pair: { station1: station1, station2: station2 } })
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-localizations: (var-get localization-counter),
        active-localizations: (var-get active-localizations)
    }
)

;; Calculate angular separation between two positions
(define-read-only (calculate-angular-separation
    (pos1 { ra: uint, dec: int })
    (pos2 { ra: uint, dec: int })
)
    (let
        (
            (delta-ra (if (> (get ra pos1) (get ra pos2))
                         (- (get ra pos1) (get ra pos2))
                         (- (get ra pos2) (get ra pos1))))
            (delta-dec-abs (if (> (get dec pos1) (get dec pos2))
                          (to-uint (- (get dec pos1) (get dec pos2)))
                          (to-uint (- (get dec pos2) (get dec pos1)))))
        )
        ;; Simplified angular separation (small angle approximation)
        (+ (* delta-ra delta-ra) (* delta-dec-abs delta-dec-abs))
    )
)

;; Private functions

;; Calculate localization quality score
(define-private (calculate-quality-score 
    (confidence uint)
    (error-major uint) 
    (baseline uint)
    (station-count uint)
)
    (let
        (
            (conf-score (/ (* confidence u25) u100))
            (error-score (if (< error-major u36000) u25 (- u25 (/ (* error-major u25) u360000))))
            (baseline-score (if (> baseline u1000000) u25 (/ (* baseline u25) u1000000)))
            (station-score (if (>= station-count u5) u25 (/ (* station-count u5) u1)))
        )
        (+ conf-score error-score baseline-score station-score)
    )
)

