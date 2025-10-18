;; Structured Debt Securities Pool Smart Contract
;; Implements a multi-tranche investment vehicle with waterfall payment distribution,
;; allowing investors to participate in diversified debt portfolios with varying risk/return profiles.
;; Senior tranches receive priority payments, mezzanine tranches receive intermediate priority,
;; and equity tranches absorb first losses while earning highest potential returns.

;; Error code definitions
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-UNAUTHORIZED-ACCESS (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-TRANCHE-NOT-FOUND (err u104))
(define-constant ERR-POOL-CLOSED (err u105))
(define-constant ERR-INVALID-TRANCHE (err u106))
(define-constant ERR-ALREADY-INITIALIZED (err u107))
(define-constant ERR-NOT-INITIALIZED (err u108))
(define-constant ERR-INVALID-MATURITY (err u109))
(define-constant ERR-DISTRIBUTION-FAILED (err u110))
(define-constant ERR-ASSET-NOT-FOUND (err u111))
(define-constant ERR-INVALID-CREDIT-RATING (err u112))
(define-constant ERR-INVALID-PRINCIPAL (err u113))
(define-constant ERR-INVALID-INTEREST-RATE (err u114))

;; Contract ownership and tranche type identifiers
(define-constant contract-owner tx-sender)
(define-constant senior-tranche u1)
(define-constant mezzanine-tranche u2)
(define-constant equity-tranche u3)

;; Pool operational status constants
(define-constant pool-active u1)
(define-constant pool-closed u2)
(define-constant pool-defaulted u3)

;; Core pool state tracking variables
(define-data-var is-pool-initialized bool false)
(define-data-var current-pool-status uint pool-active)
(define-data-var aggregate-pool-value uint u0)
(define-data-var upcoming-asset-identifier uint u1)
(define-data-var upcoming-investor-identifier uint u1)
(define-data-var pool-creation-block-height uint u0)
(define-data-var pool-maturity-block-height uint u0)
(define-data-var last-payment-distribution-block uint u0)

;; Storage map for underlying debt securities in the pool
(define-map underlying-debt-securities
  { asset-id: uint }
  {
    debt-issuer: principal,
    principal-face-value: uint,
    annual-interest-rate: uint,
    maturity-block-height: uint,
    credit-quality-rating: uint,
    current-market-value: uint,
    has-defaulted: bool,
    last-payment-block: uint
  }
)

;; Storage map for investment tranche configurations and state
(define-map investment-tranches
  { tranche-type: uint }
  {
    maximum-capacity: uint,
    total-invested: uint,
    tranche-interest-rate: uint,
    payment-priority-level: uint,
    total-accumulated-interest: uint,
    last-interest-payment-block: uint
  }
)

;; Storage map for individual investor holdings per tranche
(define-map investor-tranche-holdings
  { investor: principal, tranche-type: uint }
  {
    principal-invested: uint,
    investment-entry-block: uint,
    earned-accumulated-interest: uint,
    last-interest-claim-block: uint
  }
)

;; Storage map for aggregate investor balances across all tranches
(define-map investor-aggregate-balances
  { investor: principal }
  { 
    total-principal-invested: uint, 
    total-interest-earned: uint 
  }
)

;; Storage map for authorized pool management principals
(define-map authorized-pool-managers
  { manager: principal }
  { has-authorization: bool }
)

;; Check if caller is the contract owner
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

;; Check if caller is an authorized pool manager
(define-private (has-manager-authorization)
  (default-to false (get has-authorization (map-get? authorized-pool-managers { manager: tx-sender })))
)

;; Check if caller has either owner or manager privileges
(define-private (has-administrative-privileges)
  (or (is-contract-owner) (has-manager-authorization))
)

;; Validate tranche type identifier
(define-private (is-tranche-type-valid (tranche-type uint))
  (or (is-eq tranche-type senior-tranche)
      (or (is-eq tranche-type mezzanine-tranche)
          (is-eq tranche-type equity-tranche)))
)

;; Validate principal address is not the contract owner
(define-private (is-principal-address-valid (address principal))
  (not (is-eq address contract-owner))
)

;; Validate interest rate is within acceptable range (0% to 100%)
(define-private (is-interest-rate-valid (rate uint))
  (and (>= rate u0) (<= rate u10000))
)

;; Validate maturity is in the future
(define-private (is-maturity-date-valid (maturity uint))
  (> maturity stacks-block-height)
)

;; Initialize the structured debt securities pool with tranches
(define-public (initialize-pool (maturity-duration-blocks uint))
  (begin
    (asserts! (is-contract-owner) ERR-OWNER-ONLY)
    (asserts! (not (var-get is-pool-initialized)) ERR-ALREADY-INITIALIZED)
    (asserts! (> maturity-duration-blocks u0) ERR-INVALID-MATURITY)
    
    (var-set is-pool-initialized true)
    (var-set pool-creation-block-height stacks-block-height)
    (var-set pool-maturity-block-height (+ stacks-block-height maturity-duration-blocks))
    (var-set last-payment-distribution-block stacks-block-height)
    
    (map-set investment-tranches { tranche-type: senior-tranche }
      {
        maximum-capacity: u10000000000,
        total-invested: u0,
        tranche-interest-rate: u300,
        payment-priority-level: u1,
        total-accumulated-interest: u0,
        last-interest-payment-block: stacks-block-height
      }
    )
    
    (map-set investment-tranches { tranche-type: mezzanine-tranche }
      {
        maximum-capacity: u5000000000,
        total-invested: u0,
        tranche-interest-rate: u600,
        payment-priority-level: u2,
        total-accumulated-interest: u0,
        last-interest-payment-block: stacks-block-height
      }
    )
    
    (map-set investment-tranches { tranche-type: equity-tranche }
      {
        maximum-capacity: u2000000000,
        total-invested: u0,
        tranche-interest-rate: u1200,
        payment-priority-level: u3,
        total-accumulated-interest: u0,
        last-interest-payment-block: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Add a new debt security to the underlying asset pool
(define-public (add-pool-asset 
  (issuer principal)
  (face-value uint)
  (interest-rate uint)
  (maturity-date uint)
  (credit-rating uint))
  (let
    (
      (new-asset-id (var-get upcoming-asset-identifier))
    )
    (asserts! (has-administrative-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (var-get is-pool-initialized) ERR-NOT-INITIALIZED)
    (asserts! (> face-value u0) ERR-INVALID-AMOUNT)
    (asserts! (<= credit-rating u10) ERR-INVALID-CREDIT-RATING)
    (asserts! (>= credit-rating u1) ERR-INVALID-CREDIT-RATING)
    (asserts! (is-interest-rate-valid interest-rate) ERR-INVALID-INTEREST-RATE)
    (asserts! (is-maturity-date-valid maturity-date) ERR-INVALID-MATURITY)
    (asserts! (not (is-eq issuer contract-owner)) ERR-INVALID-PRINCIPAL)
    
    (map-set underlying-debt-securities { asset-id: new-asset-id }
      {
        debt-issuer: issuer,
        principal-face-value: face-value,
        annual-interest-rate: interest-rate,
        maturity-block-height: maturity-date,
        credit-quality-rating: credit-rating,
        current-market-value: face-value,
        has-defaulted: false,
        last-payment-block: stacks-block-height
      }
    )
    
    (var-set aggregate-pool-value (+ (var-get aggregate-pool-value) face-value))
    (var-set upcoming-asset-identifier (+ new-asset-id u1))
    
    (ok new-asset-id)
  )
)

;; Mark an asset as defaulted and update its recovery value
(define-public (mark-asset-default (asset-id uint) (recovery-rate uint))
  (let
    (
      (asset-record (unwrap! (map-get? underlying-debt-securities { asset-id: asset-id }) ERR-ASSET-NOT-FOUND))
      (previous-value (get current-market-value asset-record))
      (recovered-value (/ (* previous-value recovery-rate) u10000))
      (validated-asset-id asset-id)
    )
    (asserts! (has-administrative-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (<= recovery-rate u10000) ERR-INVALID-AMOUNT)
    (asserts! (< asset-id (var-get upcoming-asset-identifier)) ERR-ASSET-NOT-FOUND)
    
    (map-set underlying-debt-securities { asset-id: validated-asset-id }
      (merge asset-record {
        has-defaulted: true,
        current-market-value: recovered-value
      })
    )
    
    (var-set aggregate-pool-value 
      (- (+ (var-get aggregate-pool-value) recovered-value) previous-value))
    
    (ok true)
  )
)

;; Allow investors to invest in a specific tranche
(define-public (invest-in-tranche (tranche-type uint) (investment-amount uint))
  (let
    (
      (tranche-data (unwrap! (map-get? investment-tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (existing-position (default-to 
        { principal-invested: u0, investment-entry-block: u0, earned-accumulated-interest: u0, last-interest-claim-block: u0 }
        (map-get? investor-tranche-holdings { investor: tx-sender, tranche-type: tranche-type })))
      (investor-totals (default-to 
        { total-principal-invested: u0, total-interest-earned: u0 }
        (map-get? investor-aggregate-balances { investor: tx-sender })))
    )
    (asserts! (var-get is-pool-initialized) ERR-NOT-INITIALIZED)
    (asserts! (is-eq (var-get current-pool-status) pool-active) ERR-POOL-CLOSED)
    (asserts! (> investment-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-tranche-type-valid tranche-type) ERR-INVALID-TRANCHE)
    (asserts! (<= (+ (get total-invested tranche-data) investment-amount) 
                  (get maximum-capacity tranche-data)) ERR-INSUFFICIENT-BALANCE)
    
    (map-set investment-tranches { tranche-type: tranche-type }
      (merge tranche-data {
        total-invested: (+ (get total-invested tranche-data) investment-amount)
      })
    )
    
    (map-set investor-tranche-holdings { investor: tx-sender, tranche-type: tranche-type }
      {
        principal-invested: (+ (get principal-invested existing-position) investment-amount),
        investment-entry-block: (if (is-eq (get principal-invested existing-position) u0) 
                       stacks-block-height 
                       (get investment-entry-block existing-position)),
        earned-accumulated-interest: (get earned-accumulated-interest existing-position),
        last-interest-claim-block: stacks-block-height
      }
    )
    
    (map-set investor-aggregate-balances { investor: tx-sender }
      {
        total-principal-invested: (+ (get total-principal-invested investor-totals) investment-amount),
        total-interest-earned: (get total-interest-earned investor-totals)
      }
    )
    
    (ok true)
  )
)

;; Calculate simple interest for a given principal, rate, and time period
(define-private (compute-simple-interest (principal-amount uint) (rate-in-basis-points uint) (block-periods uint))
  (/ (* (* principal-amount rate-in-basis-points) block-periods) (* u10000 u365))
)

;; Calculate accrued interest for a specific investor position
(define-public (calculate-investor-interest (investor principal) (tranche-type uint))
  (let
    (
      (investor-position (unwrap! (map-get? investor-tranche-holdings 
                         { investor: investor, tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (tranche-details (unwrap! (map-get? investment-tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (blocks-since-last-claim (- stacks-block-height (get last-interest-claim-block investor-position)))
      (accrued-interest (compute-simple-interest 
                 (get principal-invested investor-position)
                 (get tranche-interest-rate tranche-details)
                 blocks-since-last-claim))
    )
    (ok accrued-interest)
  )
)

;; Calculate total interest owed to a tranche
(define-private (compute-tranche-total-interest (tranche-type uint))
  (let
    (
      (tranche-details (unwrap-panic (map-get? investment-tranches { tranche-type: tranche-type })))
      (blocks-since-payment (- stacks-block-height (get last-interest-payment-block tranche-details)))
    )
    (compute-simple-interest 
      (get total-invested tranche-details)
      (get tranche-interest-rate tranche-details)
      blocks-since-payment)
  )
)

;; Update tranche accumulated interest
(define-private (credit-tranche-interest (tranche-type uint) (interest-payment uint))
  (let
    (
      (tranche-details (unwrap! (map-get? investment-tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
    )
    (map-set investment-tranches { tranche-type: tranche-type }
      (merge tranche-details {
        total-accumulated-interest: (+ (get total-accumulated-interest tranche-details) interest-payment),
        last-interest-payment-block: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Distribute payments using waterfall methodology (senior priority)
(define-public (distribute-payments)
  (let
    (
      (available-funds (var-get aggregate-pool-value))
      (senior-tranche-data (unwrap! (map-get? investment-tranches { tranche-type: senior-tranche }) 
                              ERR-TRANCHE-NOT-FOUND))
      (mezzanine-tranche-data (unwrap! (map-get? investment-tranches { tranche-type: mezzanine-tranche }) 
                            ERR-TRANCHE-NOT-FOUND))
      (equity-tranche-data (unwrap! (map-get? investment-tranches { tranche-type: equity-tranche }) 
                              ERR-TRANCHE-NOT-FOUND))
    )
    (asserts! (has-administrative-privileges) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (var-get is-pool-initialized) ERR-NOT-INITIALIZED)
    
    (let
      (
        (senior-interest-due (compute-tranche-total-interest senior-tranche))
        (mezzanine-interest-due (compute-tranche-total-interest mezzanine-tranche))
        (equity-interest-due (compute-tranche-total-interest equity-tranche))
        (total-interest-obligations (+ (+ senior-interest-due mezzanine-interest-due) equity-interest-due))
      )
      
      (if (>= available-funds senior-interest-due)
        (begin
          (try! (credit-tranche-interest senior-tranche senior-interest-due))
          (if (>= (- available-funds senior-interest-due) mezzanine-interest-due)
            (begin
              (try! (credit-tranche-interest mezzanine-tranche mezzanine-interest-due))
              (if (>= (- (- available-funds senior-interest-due) mezzanine-interest-due) equity-interest-due)
                (try! (credit-tranche-interest equity-tranche equity-interest-due))
                (try! (credit-tranche-interest equity-tranche 
                      (- (- available-funds senior-interest-due) mezzanine-interest-due)))
              )
            )
            (try! (credit-tranche-interest mezzanine-tranche 
                  (- available-funds senior-interest-due)))
          )
        )
        (try! (credit-tranche-interest senior-tranche available-funds))
      )
      
      (var-set last-payment-distribution-block stacks-block-height)
      (ok true)
    )
  )
)

;; Allow investors to claim their earned interest
(define-public (claim-interest (tranche-type uint))
  (let
    (
      (investor-position (unwrap! (map-get? investor-tranche-holdings 
                         { investor: tx-sender, tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (tranche-details (unwrap! (map-get? investment-tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (investor-totals (default-to 
        { total-principal-invested: u0, total-interest-earned: u0 }
        (map-get? investor-aggregate-balances { investor: tx-sender })))
      (claimable-interest (unwrap! (calculate-investor-interest tx-sender tranche-type) ERR-DISTRIBUTION-FAILED))
    )
    (asserts! (> claimable-interest u0) ERR-INVALID-AMOUNT)
    
    (map-set investor-tranche-holdings { investor: tx-sender, tranche-type: tranche-type }
      (merge investor-position {
        earned-accumulated-interest: (+ (get earned-accumulated-interest investor-position) claimable-interest),
        last-interest-claim-block: stacks-block-height
      })
    )
    
    (map-set investor-aggregate-balances { investor: tx-sender }
      {
        total-principal-invested: (get total-principal-invested investor-totals),
        total-interest-earned: (+ (get total-interest-earned investor-totals) claimable-interest)
      }
    )
    
    (ok claimable-interest)
  )
)

;; Allow investors to withdraw principal after maturity
(define-public (withdraw-investment (tranche-type uint) (withdrawal-amount uint))
  (let
    (
      (investor-position (unwrap! (map-get? investor-tranche-holdings 
                         { investor: tx-sender, tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (tranche-details (unwrap! (map-get? investment-tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (investor-totals (unwrap! (map-get? investor-aggregate-balances { investor: tx-sender }) 
                             ERR-INSUFFICIENT-BALANCE))
    )
    (asserts! (> withdrawal-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= withdrawal-amount (get principal-invested investor-position)) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= stacks-block-height (var-get pool-maturity-block-height)) ERR-POOL-CLOSED)
    (asserts! (is-tranche-type-valid tranche-type) ERR-INVALID-TRANCHE)
    
    (map-set investment-tranches { tranche-type: tranche-type }
      (merge tranche-details {
        total-invested: (- (get total-invested tranche-details) withdrawal-amount)
      })
    )
    
    (map-set investor-tranche-holdings { investor: tx-sender, tranche-type: tranche-type }
      (merge investor-position {
        principal-invested: (- (get principal-invested investor-position) withdrawal-amount)
      })
    )
    
    (map-set investor-aggregate-balances { investor: tx-sender }
      {
        total-principal-invested: (- (get total-principal-invested investor-totals) withdrawal-amount),
        total-interest-earned: (get total-interest-earned investor-totals)
      }
    )
    
    (ok withdrawal-amount)
  )
)

;; Grant administrative privileges to a new manager
(define-public (add-authorized-manager (manager principal))
  (begin
    (asserts! (is-contract-owner) ERR-OWNER-ONLY)
    (asserts! (not (is-eq manager contract-owner)) ERR-INVALID-PRINCIPAL)
    (asserts! (not (is-eq manager tx-sender)) ERR-INVALID-PRINCIPAL)
    (map-set authorized-pool-managers { manager: manager } { has-authorization: true })
    (ok true)
  )
)

;; Revoke administrative privileges from a manager
(define-public (remove-authorized-manager (manager principal))
  (begin
    (asserts! (is-contract-owner) ERR-OWNER-ONLY)
    (asserts! (not (is-eq manager contract-owner)) ERR-INVALID-PRINCIPAL)
    (map-set authorized-pool-managers { manager: manager } { has-authorization: false })
    (ok true)
  )
)

;; Close the pool to new investments
(define-public (close-pool)
  (begin
    (asserts! (is-contract-owner) ERR-OWNER-ONLY)
    (var-set current-pool-status pool-closed)
    (ok true)
  )
)

;; Emergency stop function for critical situations
(define-public (emergency-stop)
  (begin
    (asserts! (is-contract-owner) ERR-OWNER-ONLY)
    (var-set current-pool-status pool-defaulted)
    (ok true)
  )
)

;; Retrieve comprehensive pool information
(define-read-only (get-pool-info)
  {
    initialized: (var-get is-pool-initialized),
    status: (var-get current-pool-status),
    total-value: (var-get aggregate-pool-value),
    creation-time: (var-get pool-creation-block-height),
    maturity-time: (var-get pool-maturity-block-height),
    last-distribution: (var-get last-payment-distribution-block)
  }
)

;; Retrieve details for a specific tranche
(define-read-only (get-tranche-info (tranche-type uint))
  (map-get? investment-tranches { tranche-type: tranche-type })
)

;; Retrieve investor position in a specific tranche
(define-read-only (get-investor-position (investor principal) (tranche-type uint))
  (map-get? investor-tranche-holdings { investor: investor, tranche-type: tranche-type })
)

;; Retrieve details for a specific underlying asset
(define-read-only (get-asset-info (asset-id uint))
  (map-get? underlying-debt-securities { asset-id: asset-id })
)

;; Retrieve aggregate balance information for an investor
(define-read-only (get-total-investor-balance (investor principal))
  (map-get? investor-aggregate-balances { investor: investor })
)

;; Check if a principal has manager authorization
(define-read-only (is-manager-authorized (manager principal))
  (default-to false (get has-authorization (map-get? authorized-pool-managers { manager: manager })))
)

;; Calculate utilization percentage for each tranche
(define-read-only (get-pool-utilization)
  (let
    (
      (senior-data (default-to { total-invested: u0, maximum-capacity: u1 } 
                         (map-get? investment-tranches { tranche-type: senior-tranche })))
      (mezzanine-data (default-to { total-invested: u0, maximum-capacity: u1 } 
                       (map-get? investment-tranches { tranche-type: mezzanine-tranche })))
      (equity-data (default-to { total-invested: u0, maximum-capacity: u1 } 
                         (map-get? investment-tranches { tranche-type: equity-tranche })))
    )
    {
      senior-utilization: (/ (* (get total-invested senior-data) u10000) (get maximum-capacity senior-data)),
      mezz-utilization: (/ (* (get total-invested mezzanine-data) u10000) (get maximum-capacity mezzanine-data)),
      equity-utilization: (/ (* (get total-invested equity-data) u10000) (get maximum-capacity equity-data))
    }
  )
)

;; Calculate overall pool yield based on asset-to-investment ratio
(define-read-only (calculate-pool-yield)
  (let
    (
      (total-underlying-assets (var-get aggregate-pool-value))
      (senior-capital (default-to u0 (get total-invested 
                                        (map-get? investment-tranches { tranche-type: senior-tranche }))))
      (mezzanine-capital (default-to u0 (get total-invested 
                                      (map-get? investment-tranches { tranche-type: mezzanine-tranche }))))
      (equity-capital (default-to u0 (get total-invested 
                                        (map-get? investment-tranches { tranche-type: equity-tranche }))))
      (aggregate-capital (+ (+ senior-capital mezzanine-capital) equity-capital))
    )
    (if (> aggregate-capital u0)
      (/ (* total-underlying-assets u10000) aggregate-capital)
      u0
    )
  )
)

;; Calculate remaining blocks until pool maturity
(define-read-only (get-time-to-maturity)
  (if (> (var-get pool-maturity-block-height) stacks-block-height)
    (- (var-get pool-maturity-block-height) stacks-block-height)
    u0
  )
)