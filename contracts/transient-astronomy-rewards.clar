;; Transient Astronomy Rewards Contract
;; Manages token incentives for FRB detection
;; Distributes rewards for successful localizations
;; Tracks researcher contributions and achievements

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-invalid-reward (err u401))
(define-constant err-insufficient-balance (err u402))
(define-constant err-already-claimed (err u403))
(define-constant err-invalid-detection (err u404))
(define-constant base-detection-reward u1000000) ;; 1 token in micro-tokens
(define-constant localization-bonus u2000000) ;; 2 tokens for localization
(define-constant verification-bonus u500000) ;; 0.5 tokens for verification
(define-constant quality-multiplier u2) ;; quality score multiplier

;; Token Definition
(define-fungible-token frb-research-token)

;; Data Variables
(define-data-var total-rewards-distributed uint u0)
(define-data-var active-researchers uint u0)
(define-data-var reward-pool-balance uint u0)

;; Researcher Profile
(define-map researchers
    { researcher: principal }
    {
        total-detections: uint,
        total-localizations: uint,
        total-analyses: uint,
        quality-score-sum: uint,
        total-rewards-earned: uint,
        reputation-score: uint, ;; 0-1000
        join-block: uint,
        last-activity: uint,
        achievements: (list 10 (string-ascii 20))
    }
)

;; Reward Claims
(define-map reward-claims
    { claim-id: uint }
    {
        claimer: principal,
        reward-type: (string-ascii 20),
        detection-id: (optional uint),
        localization-id: (optional uint),
        analysis-id: (optional uint),
        base-reward: uint,
        bonus-reward: uint,
        quality-bonus: uint,
        total-amount: uint,
        claim-block: uint,
        status: (string-ascii 20)
    }
)

;; Research Milestones
(define-map milestones
    { milestone-id: uint }
    {
        name: (string-ascii 50),
        description: (string-ascii 200),
        criteria-type: (string-ascii 30),
        threshold-value: uint,
        reward-amount: uint,
        achievement-badge: (string-ascii 20),
        active: bool
    }
)

;; Milestone Achievements
(define-map milestone-achievements
    { researcher: principal, milestone-id: uint }
    {
        achieved-at: uint,
        achievement-value: uint,
        claimed: bool
    }
)

;; Seasonal Campaigns
(define-map campaigns
    { campaign-id: uint }
    {
        name: (string-ascii 50),
        start-block: uint,
        end-block: uint,
        total-budget: uint,
        distributed-amount: uint,
        bonus-multiplier: uint, ;; percentage bonus
        target-detections: uint,
        active: bool
    }
)

;; Data Variables for counters
(define-data-var claim-counter uint u0)
(define-data-var milestone-counter uint u0)
(define-data-var campaign-counter uint u0)

;; Public Functions

;; Initialize researcher profile
(define-public (register-researcher)
    (begin
        (asserts! (is-none (map-get? researchers { researcher: tx-sender })) (err u405))
        
        (map-set researchers
            { researcher: tx-sender }
            {
                total-detections: u0,
                total-localizations: u0,
                total-analyses: u0,
                quality-score-sum: u0,
                total-rewards-earned: u0,
                reputation-score: u100, ;; starting reputation
                join-block: stacks-block-height,
                last-activity: stacks-block-height,
                achievements: (list)
            }
        )
        
        (var-set active-researchers (+ (var-get active-researchers) u1))
        (ok true)
    )
)

;; Claim detection reward
(define-public (claim-detection-reward (detection-id uint) (quality-score uint))
    (let
        (
            (new-claim-id (+ (var-get claim-counter) u1))
            (base-reward base-detection-reward)
            (quality-bonus (/ (* base-reward quality-score quality-multiplier) u100))
            (total-reward (+ base-reward quality-bonus))
        )
        ;; Validate parameters
        (asserts! (<= quality-score u100) err-invalid-reward)
        (asserts! (> total-reward u0) err-invalid-reward)
        
        ;; Check if already claimed (simplified check)
        (asserts! (is-none (map-get? reward-claims { claim-id: detection-id })) err-already-claimed)
        
        ;; Create reward claim
        (map-set reward-claims
            { claim-id: new-claim-id }
            {
                claimer: tx-sender,
                reward-type: "detection",
                detection-id: (some detection-id),
                localization-id: none,
                analysis-id: none,
                base-reward: base-reward,
                bonus-reward: u0,
                quality-bonus: quality-bonus,
                total-amount: total-reward,
                claim-block: stacks-block-height,
                status: "approved"
            }
        )
        
        ;; Mint and transfer tokens
        (try! (ft-mint? frb-research-token total-reward tx-sender))
        
        ;; Update researcher profile
        (update-researcher-stats tx-sender u1 u0 u0 quality-score total-reward)
        
        ;; Update counters
        (var-set claim-counter new-claim-id)
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) total-reward))
        
        ;; Check for milestone achievements
        (check-milestones tx-sender)
        
        (ok new-claim-id)
    )
)

;; Claim localization reward
(define-public (claim-localization-reward (localization-id uint) (accuracy-score uint))
    (let
        (
            (new-claim-id (+ (var-get claim-counter) u1))
            (base-reward localization-bonus)
            (accuracy-bonus (/ (* base-reward accuracy-score) u100))
            (total-reward (+ base-reward accuracy-bonus))
        )
        ;; Validate parameters
        (asserts! (<= accuracy-score u100) err-invalid-reward)
        
        ;; Create reward claim
        (map-set reward-claims
            { claim-id: new-claim-id }
            {
                claimer: tx-sender,
                reward-type: "localization",
                detection-id: none,
                localization-id: (some localization-id),
                analysis-id: none,
                base-reward: base-reward,
                bonus-reward: accuracy-bonus,
                quality-bonus: u0,
                total-amount: total-reward,
                claim-block: stacks-block-height,
                status: "approved"
            }
        )
        
        ;; Mint and transfer tokens
        (try! (ft-mint? frb-research-token total-reward tx-sender))
        
        ;; Update researcher profile
        (update-researcher-stats tx-sender u0 u1 u0 accuracy-score total-reward)
        
        ;; Update counters
        (var-set claim-counter new-claim-id)
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) total-reward))
        
        (ok new-claim-id)
    )
)

;; Claim analysis reward
(define-public (claim-analysis-reward (analysis-id uint) (analysis-quality uint))
    (let
        (
            (new-claim-id (+ (var-get claim-counter) u1))
            (base-reward verification-bonus)
            (quality-bonus (/ (* base-reward analysis-quality) u100))
            (total-reward (+ base-reward quality-bonus))
        )
        ;; Validate parameters
        (asserts! (<= analysis-quality u100) err-invalid-reward)
        
        ;; Create reward claim
        (map-set reward-claims
            { claim-id: new-claim-id }
            {
                claimer: tx-sender,
                reward-type: "analysis",
                detection-id: none,
                localization-id: none,
                analysis-id: (some analysis-id),
                base-reward: base-reward,
                bonus-reward: u0,
                quality-bonus: quality-bonus,
                total-amount: total-reward,
                claim-block: stacks-block-height,
                status: "approved"
            }
        )
        
        ;; Mint and transfer tokens
        (try! (ft-mint? frb-research-token total-reward tx-sender))
        
        ;; Update researcher profile
        (update-researcher-stats tx-sender u0 u0 u1 analysis-quality total-reward)
        
        ;; Update counters
        (var-set claim-counter new-claim-id)
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) total-reward))
        
        (ok new-claim-id)
    )
)

;; Create milestone (admin only)
(define-public (create-milestone
    (name (string-ascii 50))
    (description (string-ascii 200))
    (criteria-type (string-ascii 30))
    (threshold-value uint)
    (reward-amount uint)
    (achievement-badge (string-ascii 20))
)
    (let
        ((new-id (+ (var-get milestone-counter) u1)))
        
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set milestones
            { milestone-id: new-id }
            {
                name: name,
                description: description,
                criteria-type: criteria-type,
                threshold-value: threshold-value,
                reward-amount: reward-amount,
                achievement-badge: achievement-badge,
                active: true
            }
        )
        
        (var-set milestone-counter new-id)
        (ok new-id)
    )
)

;; Read-only functions

;; Get researcher profile
(define-read-only (get-researcher (researcher principal))
    (map-get? researchers { researcher: researcher })
)

;; Get reward claim
(define-read-only (get-reward-claim (claim-id uint))
    (map-get? reward-claims { claim-id: claim-id })
)

;; Get milestone
(define-read-only (get-milestone (milestone-id uint))
    (map-get? milestones { milestone-id: milestone-id })
)

;; Get token balance
(define-read-only (get-balance (account principal))
    (ft-get-balance frb-research-token account)
)

;; Get total supply
(define-read-only (get-total-supply)
    (ft-get-supply frb-research-token)
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-rewards-distributed: (var-get total-rewards-distributed),
        active-researchers: (var-get active-researchers),
        total-claims: (var-get claim-counter)
    }
)

;; Calculate researcher reputation
(define-read-only (calculate-reputation (researcher principal))
    (match (map-get? researchers { researcher: researcher })
        researcher-data
        (let
            (
                (detections (get total-detections researcher-data))
                (localizations (get total-localizations researcher-data))
                (analyses (get total-analyses researcher-data))
                (avg-quality (if (> (+ detections localizations analyses) u0)
                                (/ (get quality-score-sum researcher-data) (+ detections localizations analyses))
                                u0))
            )
            ;; Simple reputation calculation
            (+ (* detections u10) (* localizations u20) (* analyses u5) avg-quality)
        )
        u0
    )
)

;; Private functions

;; Update researcher statistics
(define-private (update-researcher-stats
    (researcher principal)
    (new-detections uint)
    (new-localizations uint)
    (new-analyses uint)
    (quality-score uint)
    (reward-amount uint)
)
    (match (map-get? researchers { researcher: researcher })
        current-stats
        (begin
            (map-set researchers
                { researcher: researcher }
                {
                    total-detections: (+ (get total-detections current-stats) new-detections),
                    total-localizations: (+ (get total-localizations current-stats) new-localizations),
                    total-analyses: (+ (get total-analyses current-stats) new-analyses),
                    quality-score-sum: (+ (get quality-score-sum current-stats) quality-score),
                    total-rewards-earned: (+ (get total-rewards-earned current-stats) reward-amount),
                    reputation-score: (calculate-reputation researcher),
                    join-block: (get join-block current-stats),
                    last-activity: stacks-block-height,
                    achievements: (get achievements current-stats)
                }
            )
            true
        )
        ;; If no profile exists, return true (simplified)
        true
    )
)

;; Check milestone achievements
(define-private (check-milestones (researcher principal))
    (match (map-get? researchers { researcher: researcher })
        researcher-data
        (let
            ((total-contributions (+ (get total-detections researcher-data) 
                                   (get total-localizations researcher-data) 
                                   (get total-analyses researcher-data))))
            ;; Check various milestone criteria (simplified)
            (if (>= total-contributions u10)
                (achieve-milestone researcher u1) ;; First milestone at 10 contributions
                true
            )
        )
        false
    )
)

;; Achieve milestone
(define-private (achieve-milestone (researcher principal) (milestone-id uint))
    (match (map-get? milestone-achievements { researcher: researcher, milestone-id: milestone-id })
        existing-achievement false ;; already achieved
        (map-set milestone-achievements
            { researcher: researcher, milestone-id: milestone-id }
            {
                achieved-at: stacks-block-height,
                achievement-value: u1,
                claimed: false
            }
        )
    )
)

