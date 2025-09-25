;; Dispersion Measure Analysis Contract
;; Analyzes radio signal dispersion patterns
;; Maps intergalactic medium density variations
;; Correlates dispersion with distance measurements

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-invalid-dm-data (err u301))
(define-constant err-analysis-exists (err u302))
(define-constant err-invalid-frequency (err u303))
(define-constant err-insufficient-data (err u304))
(define-constant dm-constant u41) ;; dispersion constant approximation
(define-constant max-dm u10000000) ;; maximum DM in pc cm^-3 * 1000
(define-constant min-frequency-channels u8) ;; minimum frequency channels

;; Data Variables
(define-data-var analysis-counter uint u0)
(define-data-var total-dm-measurements uint u0)

;; DM Analysis Data Structure
(define-map dm-analyses
    { analysis-id: uint }
    {
        detection-id: uint,
        analyst: principal,
        total-dm: uint, ;; pc cm^-3 * 1000
        galactic-dm: uint, ;; known galactic contribution
        extragalactic-dm: uint, ;; extragalactic component
        dm-uncertainty: uint, ;; uncertainty in DM measurement
        distance-estimate: uint, ;; Mpc * 1000
        distance-uncertainty: uint,
        analysis-method: (string-ascii 30),
        frequency-channels: uint,
        bandwidth: uint, ;; total bandwidth in Hz
        time-resolution: uint, ;; microseconds
        scattering-timescale: uint, ;; microseconds
        quality-score: uint, ;; 0-100
        verification-status: (string-ascii 20),
        creation-block: uint
    }
)

;; Frequency Channel Data
(define-map frequency-channels
    { analysis-id: uint, channel-id: uint }
    {
        center-frequency: uint, ;; Hz
        arrival-time: uint, ;; GPS time in nanoseconds
        time-uncertainty: uint, ;; nanoseconds
        flux-density: uint, ;; mJy
        noise-level: uint, ;; mJy
        scintillation-index: uint ;; * 1000
    }
)

;; DM-Distance Calibrations
(define-map dm-distance-calibrations
    { calibration-id: uint }
    {
        source-name: (string-ascii 50),
        measured-dm: uint,
        known-distance: uint, ;; Mpc * 1000  
        distance-method: (string-ascii 30),
        uncertainty: uint,
        reference: (string-ascii 100),
        added-by: principal,
        creation-block: uint
    }
)

;; Galactic DM Model
(define-map galactic-dm-model
    { region-id: uint }
    {
        ra-range: { min-ra: uint, max-ra: uint }, ;; milliarcseconds
        dec-range: { min-dec: int, max-dec: int }, ;; milliarcseconds
        average-dm: uint, ;; pc cm^-3 * 1000
        dm-variance: uint,
        model-version: uint,
        last-updated: uint
    }
)

;; Public Functions

;; Submit DM analysis
(define-public (submit-dm-analysis
    (detection-id uint)
    (total-dm uint)
    (galactic-dm uint)
    (dm-uncertainty uint)
    (analysis-method (string-ascii 30))
    (freq-channels uint)
    (bandwidth uint)
    (time-resolution uint)
    (scattering-timescale uint)
)
    (let
        (
            (new-id (+ (var-get analysis-counter) u1))
            (extragalactic-dm (if (> total-dm galactic-dm) (- total-dm galactic-dm) u0))
            (distance-est (calculate-distance-estimate extragalactic-dm))
        )
        ;; Validate parameters
        (asserts! (< total-dm max-dm) err-invalid-dm-data)
        (asserts! (<= galactic-dm total-dm) err-invalid-dm-data)
        (asserts! (>= freq-channels min-frequency-channels) err-insufficient-data)
        (asserts! (> bandwidth u0) err-invalid-dm-data)
        (asserts! (> time-resolution u0) err-invalid-dm-data)
        
        ;; Calculate quality score
        (let
            ((quality (calculate-analysis-quality freq-channels dm-uncertainty bandwidth time-resolution)))
            
            ;; Create analysis record
            (map-set dm-analyses
                { analysis-id: new-id }
                {
                    detection-id: detection-id,
                    analyst: tx-sender,
                    total-dm: total-dm,
                    galactic-dm: galactic-dm,
                    extragalactic-dm: extragalactic-dm,
                    dm-uncertainty: dm-uncertainty,
                    distance-estimate: distance-est,
                    distance-uncertainty: (calculate-distance-uncertainty extragalactic-dm dm-uncertainty),
                    analysis-method: analysis-method,
                    frequency-channels: freq-channels,
                    bandwidth: bandwidth,
                    time-resolution: time-resolution,
                    scattering-timescale: scattering-timescale,
                    quality-score: quality,
                    verification-status: "pending",
                    creation-block: stacks-block-height
                }
            )
            
            ;; Update counters
            (var-set analysis-counter new-id)
            (var-set total-dm-measurements (+ (var-get total-dm-measurements) u1))
            
            (ok new-id)
        )
    )
)

;; Add frequency channel data
(define-public (add-frequency-channel-data
    (analysis-id uint)
    (channel-id uint)
    (center-frequency uint)
    (arrival-time uint)
    (time-uncertainty uint)
    (flux-density uint)
    (noise-level uint)
    (scintillation-index uint)
)
    (begin
        ;; Validate parameters
        (asserts! (is-some (map-get? dm-analyses { analysis-id: analysis-id })) err-invalid-dm-data)
        (asserts! (> center-frequency u0) err-invalid-frequency)
        (asserts! (> arrival-time u0) err-invalid-dm-data)
        (asserts! (> flux-density u0) err-invalid-dm-data)
        (asserts! (<= scintillation-index u10000) err-invalid-dm-data)
        
        (map-set frequency-channels
            { analysis-id: analysis-id, channel-id: channel-id }
            {
                center-frequency: center-frequency,
                arrival-time: arrival-time,
                time-uncertainty: time-uncertainty,
                flux-density: flux-density,
                noise-level: noise-level,
                scintillation-index: scintillation-index
            }
        )
        (ok true)
    )
)

;; Add DM-distance calibration point
(define-public (add-dm-distance-calibration
    (source-name (string-ascii 50))
    (measured-dm uint)
    (known-distance uint)
    (distance-method (string-ascii 30))
    (uncertainty uint)
    (reference (string-ascii 100))
)
    (let
        ((new-id (+ (var-get analysis-counter) u1)))
        
        ;; Validate parameters
        (asserts! (< measured-dm max-dm) err-invalid-dm-data)
        (asserts! (> known-distance u0) err-invalid-dm-data)
        (asserts! (< uncertainty known-distance) err-invalid-dm-data)
        
        (map-set dm-distance-calibrations
            { calibration-id: new-id }
            {
                source-name: source-name,
                measured-dm: measured-dm,
                known-distance: known-distance,
                distance-method: distance-method,
                uncertainty: uncertainty,
                reference: reference,
                added-by: tx-sender,
                creation-block: stacks-block-height
            }
        )
        (ok new-id)
    )
)

;; Update galactic DM model
(define-public (update-galactic-dm-model
    (region-id uint)
    (ra-range { min-ra: uint, max-ra: uint })
    (dec-range { min-dec: int, max-dec: int })
    (average-dm uint)
    (dm-variance uint)
    (model-version uint)
)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (< (get min-ra ra-range) (get max-ra ra-range)) err-invalid-dm-data)
        (asserts! (< (get min-dec dec-range) (get max-dec dec-range)) err-invalid-dm-data)
        (asserts! (< average-dm max-dm) err-invalid-dm-data)
        
        (map-set galactic-dm-model
            { region-id: region-id }
            {
                ra-range: ra-range,
                dec-range: dec-range,
                average-dm: average-dm,
                dm-variance: dm-variance,
                model-version: model-version,
                last-updated: stacks-block-height
            }
        )
        (ok true)
    )
)

;; Read-only functions

;; Get DM analysis
(define-read-only (get-dm-analysis (analysis-id uint))
    (map-get? dm-analyses { analysis-id: analysis-id })
)

;; Get frequency channel data
(define-read-only (get-frequency-channel (analysis-id uint) (channel-id uint))
    (map-get? frequency-channels { analysis-id: analysis-id, channel-id: channel-id })
)

;; Get DM-distance calibration
(define-read-only (get-dm-distance-calibration (calibration-id uint))
    (map-get? dm-distance-calibrations { calibration-id: calibration-id })
)

;; Get galactic DM model
(define-read-only (get-galactic-dm-model (region-id uint))
    (map-get? galactic-dm-model { region-id: region-id })
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-analyses: (var-get analysis-counter),
        total-dm-measurements: (var-get total-dm-measurements)
    }
)

;; Calculate expected arrival time difference
(define-read-only (calculate-time-delay (dm uint) (freq1 uint) (freq2 uint))
    (let
        (
            (inv-freq1-sq (/ u1000000000000000 (* freq1 freq1)))
            (inv-freq2-sq (/ u1000000000000000 (* freq2 freq2)))
            (freq-diff (if (> inv-freq1-sq inv-freq2-sq)
                          (- inv-freq1-sq inv-freq2-sq)
                          (- inv-freq2-sq inv-freq1-sq)))
        )
        ;; Time delay in microseconds
        (/ (* dm dm-constant freq-diff) u1000)
    )
)

;; Private functions

;; Calculate distance estimate from extragalactic DM
(define-private (calculate-distance-estimate (extragalactic-dm uint))
    ;; Simple linear relationship: D ~= DM_extragalactic / 1000 Mpc (very rough)
    (/ extragalactic-dm u1000)
)

;; Calculate distance uncertainty
(define-private (calculate-distance-uncertainty (extragalactic-dm uint) (dm-uncertainty uint))
    ;; Propagate DM uncertainty to distance uncertainty
    (/ (* (calculate-distance-estimate extragalactic-dm) dm-uncertainty) extragalactic-dm)
)

;; Calculate analysis quality score
(define-private (calculate-analysis-quality
    (num-channels uint)
    (dm-uncertainty uint) 
    (bandwidth uint)
    (time-resolution uint)
)
    (let
        (
            (channel-score (if (>= num-channels u16) u25 (/ (* num-channels u25) u16)))
            (precision-score (if (< dm-uncertainty u1000) u25 (- u25 (/ (* dm-uncertainty u25) u10000))))
            (bandwidth-score (if (> bandwidth u100000000) u25 (/ (* bandwidth u25) u100000000)))
            (time-score (if (< time-resolution u1000) u25 (- u25 (/ (* time-resolution u25) u10000))))
        )
        (+ channel-score precision-score bandwidth-score time-score)
    )
)

