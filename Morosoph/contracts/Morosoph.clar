;; Morosoph - Maternal Health Program
;; A novel DeFi protocol for maternal healthcare access combining outcome-based financing,
;; community health pools, and provider incentive alignment

;; ========================================
;; Constants and Error Codes
;; ========================================

(define-constant CONTRACT_OWNER tx-sender)
(define-constant CONTRACT_ADDRESS (as-contract tx-sender))

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u1000))
(define-constant ERR_INVALID_AMOUNT (err u1001))
(define-constant ERR_PATIENT_EXISTS (err u1002))
(define-constant ERR_PATIENT_NOT_FOUND (err u1003))
(define-constant ERR_PROVIDER_NOT_FOUND (err u1004))
(define-constant ERR_INVALID_STAGE (err u1005))
(define-constant ERR_INSUFFICIENT_BALANCE (err u1006))
(define-constant ERR_MILESTONE_COMPLETED (err u1007))
(define-constant ERR_MILESTONE_NOT_DUE (err u1008))
(define-constant ERR_INVALID_VERIFICATION (err u1009))
(define-constant ERR_POOL_INSUFFICIENT (err u1010))
(define-constant ERR_ALREADY_STAKED (err u1011))
(define-constant ERR_NO_STAKE_FOUND (err u1012))
(define-constant ERR_LOCK_PERIOD_ACTIVE (err u1013))
(define-constant ERR_EMERGENCY_PAUSE (err u1014))
(define-constant ERR_PROVIDER_EXISTS (err u1015))

;; Care stage constants
(define-constant STAGE_PRENATAL u1)
(define-constant STAGE_DELIVERY u2)
(define-constant STAGE_POSTNATAL u3)

;; Milestone types
(define-constant MILESTONE_REGISTRATION u1)
(define-constant MILESTONE_FIRST_TRIMESTER u2)
(define-constant MILESTONE_SECOND_TRIMESTER u3)
(define-constant MILESTONE_THIRD_TRIMESTER u4)
(define-constant MILESTONE_DELIVERY u5)
(define-constant MILESTONE_POSTNATAL_1WEEK u6)
(define-constant MILESTONE_POSTNATAL_6WEEKS u7)

;; Financial constants
(define-constant BASE_COVERAGE_AMOUNT u1000000000) ;; 1000 STX
(define-constant MILESTONE_PAYMENT_PCT u15) ;; 15% per milestone
(define-constant OUTCOME_BONUS_PCT u10) ;; 10% bonus for good outcomes
(define-constant COMMUNITY_POOL_FEE u5) ;; 5% to community pool
(define-constant PROVIDER_STAKE_AMOUNT u100000000) ;; 100 STX stake
(define-constant STAKE_LOCK_BLOCKS u4320) ;; ~30 days

;; ========================================
;; Data Variables
;; ========================================

(define-data-var total-patients uint u0)
(define-data-var total-providers uint u0)
(define-data-var community-pool-balance uint u0)
(define-data-var emergency-pause bool false)
(define-data-var protocol-fee-collector principal CONTRACT_OWNER)

;; ========================================
;; Data Maps
;; ========================================

;; Patient registry with comprehensive health tracking
(define-map patients
    { patient-id: principal }
    {
        registered-at: uint,
        due-date: uint,
        current-stage: uint,
        provider: principal,
        total-allocated: uint,
        total-disbursed: uint,
        risk-score: uint, ;; 1-100, higher = more risk
        completed-milestones: (list 10 uint),
        active: bool
    }
)

;; Healthcare provider registry with reputation tracking
(define-map providers
    { provider-id: principal }
    {
        registered-at: uint,
        name: (string-ascii 50),
        license-id: (string-ascii 50),
        total-patients: uint,
        successful-outcomes: uint,
        total-disbursed: uint,
        reputation-score: uint, ;; 1-100
        staked-amount: uint,
        stake-locked-until: uint,
        active: bool
    }
)

;; Milestone tracking for outcome-based payments
(define-map patient-milestones
    { patient-id: principal, milestone-id: uint }
    {
        completed: bool,
        completion-block: uint,
        verified-by: (optional principal),
        outcome-quality: uint, ;; 1-10 rating
        payment-released: uint
    }
)

;; Community health pools - location or demographic based
(define-map community-pools
    { pool-id: uint }
    {
        name: (string-ascii 50),
        balance: uint,
        total-contributed: uint,
        total-disbursed: uint,
        participants: uint,
        active: bool
    }
)

;; Community pool contributions
(define-map pool-contributions
    { contributor: principal, pool-id: uint }
    {
        amount: uint,
        contributed-at: uint,
        share-tokens: uint
    }
)

;; Emergency fund allocations
(define-map emergency-allocations
    { patient-id: principal }
    {
        approved: bool,
        amount: uint,
        reason: (string-ascii 200),
        approved-at: uint,
        disbursed: bool
    }
)

;; ========================================
;; Read-Only Functions
;; ========================================

(define-read-only (get-patient-info (patient principal))
    (map-get? patients { patient-id: patient })
)

(define-read-only (get-provider-info (provider principal))
    (map-get? providers { provider-id: provider })
)

(define-read-only (get-milestone-info (patient principal) (milestone uint))
    (map-get? patient-milestones { patient-id: patient, milestone-id: milestone })
)

(define-read-only (get-community-pool-info (pool-id uint))
    (map-get? community-pools { pool-id: pool-id })
)

(define-read-only (get-pool-contribution (contributor principal) (pool-id uint))
    (map-get? pool-contributions { contributor: contributor, pool-id: pool-id })
)

(define-read-only (get-emergency-allocation (patient principal))
    (map-get? emergency-allocations { patient-id: patient })
)

(define-read-only (get-contract-stats)
    (ok {
        total-patients: (var-get total-patients),
        total-providers: (var-get total-providers),
        community-pool-balance: (var-get community-pool-balance),
        emergency-pause: (var-get emergency-pause)
    })
)

(define-read-only (calculate-milestone-payment (patient principal) (milestone uint))
    (let
        (
            (patient-data (unwrap! (get-patient-info patient) ERR_PATIENT_NOT_FOUND))
            (base-amount (get total-allocated patient-data))
        )
        (ok (/ (* base-amount MILESTONE_PAYMENT_PCT) u100))
    )
)

(define-read-only (get-provider-reputation (provider principal))
    (let
        (
            (provider-data (unwrap! (get-provider-info provider) ERR_PROVIDER_NOT_FOUND))
            (total-cases (get total-patients provider-data))
            (successful (get successful-outcomes provider-data))
        )
        (if (> total-cases u0)
            (ok (/ (* successful u100) total-cases))
            (ok u0)
        )
    )
)

;; ========================================
;; Provider Management Functions
;; ========================================

(define-public (register-provider (name (string-ascii 50)) (license-id (string-ascii 50)))
    (let
        (
            (caller tx-sender)
            (existing (map-get? providers { provider-id: caller }))
        )
        (asserts! (is-none existing) ERR_PROVIDER_EXISTS)
        (asserts! (not (var-get emergency-pause)) ERR_EMERGENCY_PAUSE)
        
        ;; Provider must stake tokens
        (try! (stx-transfer? PROVIDER_STAKE_AMOUNT caller CONTRACT_ADDRESS))
        
        (map-set providers
            { provider-id: caller }
            {
                registered-at: stacks-block-height,
                name: name,
                license-id: license-id,
                total-patients: u0,
                successful-outcomes: u0,
                total-disbursed: u0,
                reputation-score: u50,
                staked-amount: PROVIDER_STAKE_AMOUNT,
                stake-locked-until: (+ stacks-block-height STAKE_LOCK_BLOCKS),
                active: true
            }
        )
        
        (var-set total-providers (+ (var-get total-providers) u1))
        (ok true)
    )
)

(define-public (provider-stake-additional (amount uint))
    (let
        (
            (caller tx-sender)
            (provider-data (unwrap! (get-provider-info caller) ERR_PROVIDER_NOT_FOUND))
        )
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (get active provider-data) ERR_UNAUTHORIZED)
        
        (try! (stx-transfer? amount caller CONTRACT_ADDRESS))
        
        (map-set providers
            { provider-id: caller }
            (merge provider-data {
                staked-amount: (+ (get staked-amount provider-data) amount),
                stake-locked-until: (+ stacks-block-height STAKE_LOCK_BLOCKS)
            })
        )
        
        (ok true)
    )
)

(define-public (provider-withdraw-stake)
    (let
        (
            (caller tx-sender)
            (provider-data (unwrap! (get-provider-info caller) ERR_PROVIDER_NOT_FOUND))
            (stake-amount (get staked-amount provider-data))
        )
        (asserts! (>= stacks-block-height (get stake-locked-until provider-data)) ERR_LOCK_PERIOD_ACTIVE)
        (asserts! (> stake-amount u0) ERR_INSUFFICIENT_BALANCE)
        
        (try! (as-contract (stx-transfer? stake-amount CONTRACT_ADDRESS caller)))
        
        (map-set providers
            { provider-id: caller }
            (merge provider-data {
                staked-amount: u0,
                active: false
            })
        )
        
        (ok stake-amount)
    )
)

;; ========================================
;; Patient Registration and Management
;; ========================================

(define-public (register-patient (due-date uint) (provider principal) (risk-score uint))
    (let
        (
            (caller tx-sender)
            (existing (map-get? patients { patient-id: caller }))
            (provider-data (unwrap! (get-provider-info provider) ERR_PROVIDER_NOT_FOUND))
        )
        (asserts! (is-none existing) ERR_PATIENT_EXISTS)
        (asserts! (not (var-get emergency-pause)) ERR_EMERGENCY_PAUSE)
        (asserts! (get active provider-data) ERR_UNAUTHORIZED)
        (asserts! (and (>= risk-score u1) (<= risk-score u100)) ERR_INVALID_AMOUNT)
        
        ;; Calculate coverage amount based on risk score
        (let
            (
                (risk-multiplier (+ u100 (/ risk-score u10)))
                (coverage-amount (/ (* BASE_COVERAGE_AMOUNT risk-multiplier) u100))
                (pool-fee (/ (* coverage-amount COMMUNITY_POOL_FEE) u100))
                (net-coverage (- coverage-amount pool-fee))
            )
            
            ;; Patient contributes base amount, high-risk patients get subsidy from pool
            (try! (stx-transfer? BASE_COVERAGE_AMOUNT caller CONTRACT_ADDRESS))
            
            ;; Transfer pool fee to community pool
            (var-set community-pool-balance (+ (var-get community-pool-balance) pool-fee))
            
            (map-set patients
                { patient-id: caller }
                {
                    registered-at: stacks-block-height,
                    due-date: due-date,
                    current-stage: STAGE_PRENATAL,
                    provider: provider,
                    total-allocated: net-coverage,
                    total-disbursed: u0,
                    risk-score: risk-score,
                    completed-milestones: (list),
                    active: true
                }
            )
            
            ;; Update provider stats
            (map-set providers
                { provider-id: provider }
                (merge provider-data {
                    total-patients: (+ (get total-patients provider-data) u1)
                })
            )
            
            (var-set total-patients (+ (var-get total-patients) u1))
            (ok net-coverage)
        )
    )
)

;; ========================================
;; Milestone Completion and Verification
;; ========================================

(define-public (complete-milestone (patient principal) (milestone-id uint) (outcome-quality uint))
    (let
        (
            (caller tx-sender)
            (patient-data (unwrap! (get-patient-info patient) ERR_PATIENT_NOT_FOUND))
            (existing-milestone (map-get? patient-milestones { patient-id: patient, milestone-id: milestone-id }))
        )
        (asserts! (is-eq caller (get provider patient-data)) ERR_UNAUTHORIZED)
        (asserts! (get active patient-data) ERR_UNAUTHORIZED)
        (asserts! (is-none existing-milestone) ERR_MILESTONE_COMPLETED)
        (asserts! (and (>= outcome-quality u1) (<= outcome-quality u10)) ERR_INVALID_AMOUNT)
        (asserts! (not (var-get emergency-pause)) ERR_EMERGENCY_PAUSE)
        
        ;; Calculate payment amount
        (let
            (
                (base-payment (try! (calculate-milestone-payment patient milestone-id)))
                (quality-bonus (if (>= outcome-quality u8)
                    (/ (* base-payment OUTCOME_BONUS_PCT) u100)
                    u0
                ))
                (total-payment (+ base-payment quality-bonus))
            )
            
            ;; Verify patient has sufficient allocation
            (asserts! (<= (+ (get total-disbursed patient-data) total-payment) 
                         (get total-allocated patient-data)) 
                      ERR_INSUFFICIENT_BALANCE)
            
            ;; Record milestone completion
            (map-set patient-milestones
                { patient-id: patient, milestone-id: milestone-id }
                {
                    completed: true,
                    completion-block: stacks-block-height,
                    verified-by: (some caller),
                    outcome-quality: outcome-quality,
                    payment-released: total-payment
                }
            )
            
            ;; Release payment to provider
            (try! (as-contract (stx-transfer? total-payment CONTRACT_ADDRESS caller)))
            
            ;; Update patient record
            (map-set patients
                { patient-id: patient }
                (merge patient-data {
                    total-disbursed: (+ (get total-disbursed patient-data) total-payment),
                    completed-milestones: (unwrap-panic 
                        (as-max-len? (append (get completed-milestones patient-data) milestone-id) u10))
                })
            )
            
            ;; Update provider stats
            (let
                (
                    (provider-data (unwrap-panic (get-provider-info caller)))
                )
                (map-set providers
                    { provider-id: caller }
                    (merge provider-data {
                        total-disbursed: (+ (get total-disbursed provider-data) total-payment)
                    })
                )
            )
            
            (ok total-payment)
        )
    )
)

(define-public (verify-successful-outcome (patient principal))
    (let
        (
            (caller tx-sender)
            (patient-data (unwrap! (get-patient-info patient) ERR_PATIENT_NOT_FOUND))
            (provider (get provider patient-data))
            (provider-data (unwrap! (get-provider-info provider) ERR_PROVIDER_NOT_FOUND))
        )
        ;; Only contract owner or authorized verifier can mark successful outcomes
        (asserts! (is-eq caller CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (get active patient-data) ERR_UNAUTHORIZED)
        
        ;; Update provider success count
        (map-set providers
            { provider-id: provider }
            (merge provider-data {
                successful-outcomes: (+ (get successful-outcomes provider-data) u1)
            })
        )
        
        ;; Mark patient as complete
        (map-set patients
            { patient-id: patient }
            (merge patient-data {
                active: false
            })
        )
        
        (ok true)
    )
)

;; ========================================
;; Community Pool Functions
;; ========================================

(define-public (create-community-pool (pool-id uint) (name (string-ascii 50)))
    (let
        (
            (existing (map-get? community-pools { pool-id: pool-id }))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (is-none existing) ERR_ALREADY_STAKED)
        
        (map-set community-pools
            { pool-id: pool-id }
            {
                name: name,
                balance: u0,
                total-contributed: u0,
                total-disbursed: u0,
                participants: u0,
                active: true
            }
        )
        
        (ok true)
    )
)

(define-public (contribute-to-pool (pool-id uint) (amount uint))
    (let
        (
            (caller tx-sender)
            (pool-data (unwrap! (get-community-pool-info pool-id) ERR_POOL_INSUFFICIENT))
            (existing-contribution (map-get? pool-contributions { contributor: caller, pool-id: pool-id }))
        )
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (get active pool-data) ERR_UNAUTHORIZED)
        
        (try! (stx-transfer? amount caller CONTRACT_ADDRESS))
        
        ;; Calculate share tokens (1:1 for simplicity, could be more complex)
        (let
            (
                (share-tokens amount)
            )
            
            (match existing-contribution
                contribution
                ;; Update existing contribution
                (map-set pool-contributions
                    { contributor: caller, pool-id: pool-id }
                    {
                        amount: (+ (get amount contribution) amount),
                        contributed-at: (get contributed-at contribution),
                        share-tokens: (+ (get share-tokens contribution) share-tokens)
                    }
                )
                ;; Create new contribution
                (begin
                    (map-set pool-contributions
                        { contributor: caller, pool-id: pool-id }
                        {
                            amount: amount,
                            contributed-at: stacks-block-height,
                            share-tokens: share-tokens
                        }
                    )
                    (map-set community-pools
                        { pool-id: pool-id }
                        (merge pool-data {
                            participants: (+ (get participants pool-data) u1)
                        })
                    )
                )
            )
            
            ;; Update pool balance
            (map-set community-pools
                { pool-id: pool-id }
                (merge pool-data {
                    balance: (+ (get balance pool-data) amount),
                    total-contributed: (+ (get total-contributed pool-data) amount)
                })
            )
            
            (ok share-tokens)
        )
    )
)

(define-public (pool-subsidize-patient (pool-id uint) (patient principal) (amount uint))
    (let
        (
            (pool-data (unwrap! (get-community-pool-info pool-id) ERR_POOL_INSUFFICIENT))
            (patient-data (unwrap! (get-patient-info patient) ERR_PATIENT_NOT_FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (>= (get balance pool-data) amount) ERR_POOL_INSUFFICIENT)
        (asserts! (get active patient-data) ERR_UNAUTHORIZED)
        
        ;; Update pool balance
        (map-set community-pools
            { pool-id: pool-id }
            (merge pool-data {
                balance: (- (get balance pool-data) amount),
                total-disbursed: (+ (get total-disbursed pool-data) amount)
            })
        )
        
        ;; Increase patient allocation
        (map-set patients
            { patient-id: patient }
            (merge patient-data {
                total-allocated: (+ (get total-allocated patient-data) amount)
            })
        )
        
        (ok true)
    )
)

;; ========================================
;; Emergency Fund Functions
;; ========================================

(define-public (request-emergency-funds (reason (string-ascii 200)) (amount uint))
    (let
        (
            (caller tx-sender)
            (patient-data (unwrap! (get-patient-info caller) ERR_PATIENT_NOT_FOUND))
            (existing (map-get? emergency-allocations { patient-id: caller }))
        )
        (asserts! (get active patient-data) ERR_UNAUTHORIZED)
        (asserts! (is-none existing) ERR_ALREADY_STAKED)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        
        (map-set emergency-allocations
            { patient-id: caller }
            {
                approved: false,
                amount: amount,
                reason: reason,
                approved-at: u0,
                disbursed: false
            }
        )
        
        (ok true)
    )
)

(define-public (approve-emergency-funds (patient principal))
    (let
        (
            (allocation (unwrap! (get-emergency-allocation patient) ERR_PATIENT_NOT_FOUND))
            (amount (get amount allocation))
            (pool-balance (var-get community-pool-balance))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (not (get approved allocation)) ERR_MILESTONE_COMPLETED)
        (asserts! (>= pool-balance amount) ERR_POOL_INSUFFICIENT)
        
        ;; Deduct from community pool
        (var-set community-pool-balance (- pool-balance amount))
        
        ;; Release funds to patient
        (try! (as-contract (stx-transfer? amount CONTRACT_ADDRESS patient)))
        
        (map-set emergency-allocations
            { patient-id: patient }
            (merge allocation {
                approved: true,
                approved-at: stacks-block-height,
                disbursed: true
            })
        )
        
        (ok true)
    )
)

;; ========================================
;; Administrative Functions
;; ========================================

(define-public (toggle-emergency-pause)
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set emergency-pause (not (var-get emergency-pause)))
        (ok (var-get emergency-pause))
    )
)

(define-public (update-fee-collector (new-collector principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (var-set protocol-fee-collector new-collector)
        (ok true)
    )
)

(define-public (withdraw-protocol-fees (amount uint))
    (let
        (
            (collector (var-get protocol-fee-collector))
            (pool-balance (var-get community-pool-balance))
        )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
        (asserts! (>= pool-balance amount) ERR_INSUFFICIENT_BALANCE)
        
        (var-set community-pool-balance (- pool-balance amount))
        (try! (as-contract (stx-transfer? amount CONTRACT_ADDRESS collector)))
        
        (ok true)
    )
)