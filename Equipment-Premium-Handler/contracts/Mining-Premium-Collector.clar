;; Decentralized Mining Equipment Insurance Platform Smart Contract
;; This smart contract implements a blockchain-based insurance system for mining equipment,
;; enabling automated policy creation, premium collection, claim submission, and payout
;; processing with transparent verification and instant settlement mechanisms.

;; Administrator principal for contract governance
(define-constant contract-administrator tx-sender)

;; Error codes for access control violations
(define-constant ERR-ADMINISTRATOR-ONLY (err u100))
(define-constant ERR-UNAUTHORIZED-ACCESS (err u110))

;; Error codes for policy-related operations
(define-constant ERR-POLICY-NOT-FOUND (err u101))
(define-constant ERR-POLICY-ALREADY-EXISTS (err u102))
(define-constant ERR-POLICY-EXPIRED (err u104))
(define-constant ERR-POLICY-NOT-ACTIVE (err u105))

;; Error codes for financial operations
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-INVALID-AMOUNT (err u109))
(define-constant ERR-PREMIUM-PAYMENT-OVERDUE (err u108))

;; Error codes for claim processing
(define-constant ERR-CLAIM-ALREADY-PROCESSED (err u106))
(define-constant ERR-INVALID-CLAIM-DATA (err u107))

;; Error codes for input validation
(define-constant ERR-INVALID-INPUT-DATA (err u111))

;; Policy lifecycle state identifiers
(define-constant status-active u1)
(define-constant status-expired u2)
(define-constant status-cancelled u3)

;; Claim processing state identifiers
(define-constant claim-pending u1)
(define-constant claim-approved u2)
(define-constant claim-rejected u3)
(define-constant claim-paid u4)

;; Equipment risk tier identifiers
(define-constant risk-tier-low u1)
(define-constant risk-tier-medium u2)
(define-constant risk-tier-high u3)

;; Contract state management variables
(define-data-var policy-id-counter uint u1)
(define-data-var claim-id-counter uint u1)
(define-data-var insurance-fund-balance uint u0)
(define-data-var minimum-premium-threshold uint u1000000)

;; Core insurance policy data structure
(define-map policies
    { policy-id: uint }
    {
        policyholder-address: principal,
        maximum-coverage-amount: uint,
        monthly-premium-cost: uint,
        equipment-risk-tier: uint,
        coverage-start-height: uint,
        coverage-end-height: uint,
        policy-status: uint,
        equipment-location: (string-ascii 100),
        total-equipment-value: uint,
        last-premium-payment-height: uint
    }
)

;; Insurance claim records for damage incidents
(define-map claims
    { claim-id: uint }
    {
        associated-policy-id: uint,
        claimant-address: principal,
        claim-amount-requested: uint,
        damage-description: (string-ascii 500),
        incident-occurred-height: uint,
        claim-submitted-height: uint,
        claim-status: uint,
        reviewing-assessor: (optional principal),
        payout-amount-approved: uint
    }
)

;; Premium payment transaction ledger
(define-map payment-records
    { policy-identifier: uint, payment-sequence: uint }
    {
        payment-amount: uint,
        payment-block-height: uint,
        coverage-period-start: uint,
        coverage-period-end: uint
    }
)

;; Authorized claim assessor registry
(define-map assessor-registry
    { assessor-address: principal }
    { authorization-active: bool }
)

;; Mapping of policyholders to their policy identifiers
(define-map policyholder-registry
    { owner-address: principal }
    { owned-policy-ids: (list 100 uint) }
)

;; Validates that string content is not empty
(define-private (is-valid-text-content (text-input (string-ascii 500)))
    (> (len text-input) u0)
)

;; Validates location string meets format requirements
(define-private (is-valid-location-format (location-text (string-ascii 100)))
    (and 
        (> (len location-text) u0) 
        (<= (len location-text) u100)
    )
)

;; Verifies policy identifier exists in the system
(define-private (does-policy-exist (policy-identifier uint))
    (and 
        (> policy-identifier u0) 
        (< policy-identifier (var-get policy-id-counter))
    )
)

;; Verifies claim identifier exists in the system
(define-private (does-claim-exist (claim-identifier uint))
    (and 
        (> claim-identifier u0) 
        (< claim-identifier (var-get claim-id-counter))
    )
)

;; Confirms address is not the contract principal
(define-private (is-external-address (wallet-address principal))
    (not (is-eq wallet-address (as-contract tx-sender)))
)

;; Computes premium based on coverage amount, risk level, and duration
(define-private (compute-premium-amount (coverage-value uint) (risk-classification uint) (coverage-duration-blocks uint))
    (let
        (
            (base-premium-rate (/ coverage-value u100))
            (risk-multiplier 
                (if (is-eq risk-classification risk-tier-low) u1
                (if (is-eq risk-classification risk-tier-medium) u2 u3)))
            (time-factor coverage-duration-blocks)
        )
        (* base-premium-rate (* risk-multiplier (/ time-factor u2100)))
    )
)

;; Checks whether policy is currently valid and not expired
(define-private (is-policy-currently-active (policy-identifier uint))
    (match (map-get? policies { policy-id: policy-identifier })
        policy-data 
        (and 
            (is-eq (get policy-status policy-data) status-active)
            (< block-height (get coverage-end-height policy-data))
        )
        false
    )
)

;; Verifies policy premium payments are not overdue
(define-private (are-premiums-current (policy-identifier uint))
    (match (map-get? policies { policy-id: policy-identifier })
        policy-data
        (let
            (
                (blocks-per-month u4320)
                (last-payment-height (get last-premium-payment-height policy-data))
                (grace-period-blocks u1440)
            )
            (< (- block-height last-payment-height) (+ blocks-per-month grace-period-blocks))
        )
        false
    )
)

;; Links newly created policy to policyholder's account
(define-private (link-policy-to-holder (holder-principal principal) (new-policy-id uint))
    (let
        (
            (current-policy-list 
                (default-to 
                    (list) 
                    (get owned-policy-ids (map-get? policyholder-registry { owner-address: holder-principal }))
                )
            )
            (updated-policy-list (unwrap! (as-max-len? (append current-policy-list new-policy-id) u100) (err u999)))
        )
        (begin
            (map-set policyholder-registry 
                { owner-address: holder-principal }
                { owned-policy-ids: updated-policy-list }
            )
            (ok true)
        )
    )
)

;; Initiates new insurance policy with specified coverage parameters
(define-public (initiate-policy 
    (desired-coverage-amount uint) 
    (equipment-risk-classification uint) 
    (coverage-duration-blocks uint) 
    (mining-site-location (string-ascii 100))
    (equipment-total-value uint)
)
    (let
        (
            (validated-location mining-site-location)
            (new-policy-identifier (var-get policy-id-counter))
            (premium-cost (compute-premium-amount desired-coverage-amount equipment-risk-classification coverage-duration-blocks))
            (coverage-begins-height block-height)
            (coverage-expires-height (+ block-height coverage-duration-blocks))
        )
        ;; Input validation checks
        (asserts! (> desired-coverage-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (>= equipment-total-value u0) ERR-INVALID-AMOUNT)
        (asserts! (>= premium-cost (var-get minimum-premium-threshold)) ERR-INVALID-AMOUNT)
        (asserts! (or (is-eq equipment-risk-classification risk-tier-low) 
                     (or (is-eq equipment-risk-classification risk-tier-medium) 
                         (is-eq equipment-risk-classification risk-tier-high))) 
                 ERR-INVALID-AMOUNT)
        (asserts! (is-valid-location-format validated-location) ERR-INVALID-INPUT-DATA)
        (asserts! (> coverage-duration-blocks u0) ERR-INVALID-AMOUNT)
        
        ;; Collect initial premium payment
        (try! (stx-transfer? premium-cost tx-sender (as-contract tx-sender)))
        
        ;; Record new policy in contract storage
        (map-set policies
            { policy-id: new-policy-identifier }
            {
                policyholder-address: tx-sender,
                maximum-coverage-amount: desired-coverage-amount,
                monthly-premium-cost: premium-cost,
                equipment-risk-tier: equipment-risk-classification,
                coverage-start-height: coverage-begins-height,
                coverage-end-height: coverage-expires-height,
                policy-status: status-active,
                equipment-location: validated-location,
                total-equipment-value: equipment-total-value,
                last-premium-payment-height: block-height
            }
        )
        
        ;; Associate policy with holder's account
        (try! (link-policy-to-holder tx-sender new-policy-identifier))
        
        ;; Update global contract state
        (var-set insurance-fund-balance (+ (var-get insurance-fund-balance) premium-cost))
        (var-set policy-id-counter (+ new-policy-identifier u1))
        
        (ok new-policy-identifier)
    )
)

;; Processes recurring premium payment for existing policy
(define-public (submit-premium-payment (policy-identifier uint))
    (let
        (
            (validated-policy-id policy-identifier)
        )
        (asserts! (does-policy-exist validated-policy-id) ERR-INVALID-INPUT-DATA)
        
        (match (map-get? policies { policy-id: validated-policy-id })
            policy-data
            (let
                (
                    (required-payment-amount (get monthly-premium-cost policy-data))
                    (policyholder-principal (get policyholder-address policy-data))
                )
                ;; Authorization and status verification
                (asserts! (is-eq tx-sender policyholder-principal) ERR-UNAUTHORIZED-ACCESS)
                (asserts! (is-eq (get policy-status policy-data) status-active) ERR-POLICY-NOT-ACTIVE)
                (asserts! (< block-height (get coverage-end-height policy-data)) ERR-POLICY-EXPIRED)
                
                ;; Execute premium transfer
                (try! (stx-transfer? required-payment-amount tx-sender (as-contract tx-sender)))
                
                ;; Update last payment timestamp
                (map-set policies
                    { policy-id: validated-policy-id }
                    (merge policy-data { last-premium-payment-height: block-height })
                )
                
                ;; Increment insurance fund
                (var-set insurance-fund-balance (+ (var-get insurance-fund-balance) required-payment-amount))
                
                (ok true)
            )
            ERR-POLICY-NOT-FOUND
        )
    )
)

;; Registers new equipment damage claim
(define-public (file-damage-claim 
    (policy-identifier uint) 
    (requested-claim-amount uint) 
    (incident-details (string-ascii 500))
    (incident-block-height uint)
)
    (let
        (
            (validated-policy-id policy-identifier)
            (validated-incident-description incident-details)
            (new-claim-identifier (var-get claim-id-counter))
        )
        ;; Input validation for claim submission
        (asserts! (does-policy-exist validated-policy-id) ERR-INVALID-INPUT-DATA)
        (asserts! (is-valid-text-content validated-incident-description) ERR-INVALID-INPUT-DATA)
        (asserts! (> requested-claim-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (<= incident-block-height block-height) ERR-INVALID-CLAIM-DATA)
        
        ;; Verify policy validity for claims
        (asserts! (is-some (map-get? policies { policy-id: validated-policy-id })) ERR-POLICY-NOT-FOUND)
        (asserts! (is-policy-currently-active validated-policy-id) ERR-POLICY-NOT-ACTIVE)
        (asserts! (are-premiums-current validated-policy-id) ERR-PREMIUM-PAYMENT-OVERDUE)
        
        (let
            (
                (policy-data (unwrap! (map-get? policies { policy-id: validated-policy-id }) ERR-POLICY-NOT-FOUND))
            )
            ;; Verify claimant authorization and claim boundaries
            (asserts! (is-eq tx-sender (get policyholder-address policy-data)) ERR-UNAUTHORIZED-ACCESS)
            (asserts! (<= requested-claim-amount (get maximum-coverage-amount policy-data)) ERR-INVALID-AMOUNT)
            (asserts! (>= incident-block-height (get coverage-start-height policy-data)) ERR-INVALID-CLAIM-DATA)
            (asserts! (<= incident-block-height (get coverage-end-height policy-data)) ERR-INVALID-CLAIM-DATA)
            
            ;; Store claim record in contract
            (map-set claims
                { claim-id: new-claim-identifier }
                {
                    associated-policy-id: validated-policy-id,
                    claimant-address: tx-sender,
                    claim-amount-requested: requested-claim-amount,
                    damage-description: validated-incident-description,
                    incident-occurred-height: incident-block-height,
                    claim-submitted-height: block-height,
                    claim-status: claim-pending,
                    reviewing-assessor: none,
                    payout-amount-approved: u0
                }
            )
            
            ;; Update claim identifier counter
            (var-set claim-id-counter (+ new-claim-identifier u1))
            (ok new-claim-identifier)
        )
    )
)

;; Authorizes new assessor for claim evaluation
(define-public (authorize-assessor (new-assessor-address principal))
    (let
        (
            (validated-assessor-principal new-assessor-address)
        )
        ;; Verify administrator authorization
        (asserts! (is-eq tx-sender contract-administrator) ERR-ADMINISTRATOR-ONLY)
        (asserts! (is-external-address validated-assessor-principal) ERR-INVALID-INPUT-DATA)
        
        ;; Add assessor to authorized registry
        (map-set assessor-registry { assessor-address: validated-assessor-principal } { authorization-active: true })
        (ok true)
    )
)

;; Evaluates and processes claim approval or rejection
(define-public (evaluate-claim (claim-identifier uint) (approval-decision bool) (authorized-payout-amount uint))
    (let
        (
            (validated-claim-id claim-identifier)
        )
        (asserts! (does-claim-exist validated-claim-id) ERR-INVALID-INPUT-DATA)
        (asserts! (>= authorized-payout-amount u0) ERR-INVALID-AMOUNT)
        
        (match (map-get? claims { claim-id: validated-claim-id })
            claim-data
            (begin
                ;; Verify assessor credentials
                (asserts! (default-to false (get authorization-active (map-get? assessor-registry { assessor-address: tx-sender }))) ERR-UNAUTHORIZED-ACCESS)
                (asserts! (is-eq (get claim-status claim-data) claim-pending) ERR-CLAIM-ALREADY-PROCESSED)
                
                (let
                    (
                        (resolved-claim-status (if approval-decision claim-approved claim-rejected))
                        (final-authorized-amount (if approval-decision authorized-payout-amount u0))
                    )
                    ;; Validate payout does not exceed request
                    (asserts! (<= authorized-payout-amount (get claim-amount-requested claim-data)) ERR-INVALID-AMOUNT)
                    
                    ;; Update claim with assessment results
                    (map-set claims
                        { claim-id: validated-claim-id }
                        (merge claim-data {
                            claim-status: resolved-claim-status,
                            reviewing-assessor: (some tx-sender),
                            payout-amount-approved: final-authorized-amount
                        })
                    )
                    
                    ;; Trigger payout for approved claims
                    (if (and approval-decision (> final-authorized-amount u0))
                        (transfer-claim-payout validated-claim-id)
                        (ok true)
                    )
                )
            )
            ERR-POLICY-NOT-FOUND
        )
    )
)

;; Transfers approved claim funds to policyholder
(define-private (transfer-claim-payout (claim-identifier uint))
    (match (map-get? claims { claim-id: claim-identifier })
        claim-data
        (begin
            ;; Verify claim approval and fund availability
            (asserts! (is-eq (get claim-status claim-data) claim-approved) ERR-INVALID-CLAIM-DATA)
            (asserts! (>= (var-get insurance-fund-balance) (get payout-amount-approved claim-data)) ERR-INSUFFICIENT-BALANCE)
            
            ;; Execute payout transfer
            (try! (as-contract (stx-transfer? (get payout-amount-approved claim-data) tx-sender (get claimant-address claim-data))))
            
            ;; Mark claim as paid
            (map-set claims
                { claim-id: claim-identifier }
                (merge claim-data { claim-status: claim-paid })
            )
            
            ;; Reduce insurance fund balance
            (var-set insurance-fund-balance (- (var-get insurance-fund-balance) (get payout-amount-approved claim-data)))
            
            (ok true)
        )
        ERR-POLICY-NOT-FOUND
    )
)

;; Terminates active insurance policy
(define-public (terminate-policy (policy-identifier uint))
    (let
        (
            (validated-policy-id policy-identifier)
        )
        (asserts! (does-policy-exist validated-policy-id) ERR-INVALID-INPUT-DATA)
        
        (match (map-get? policies { policy-id: validated-policy-id })
            policy-data
            (begin
                ;; Verify policyholder authorization
                (asserts! (is-eq tx-sender (get policyholder-address policy-data)) ERR-UNAUTHORIZED-ACCESS)
                (asserts! (is-eq (get policy-status policy-data) status-active) ERR-POLICY-NOT-ACTIVE)
                
                ;; Update policy to cancelled status
                (map-set policies
                    { policy-id: validated-policy-id }
                    (merge policy-data { policy-status: status-cancelled })
                )
                
                (ok true)
            )
            ERR-POLICY-NOT-FOUND
        )
    )
)

;; Retrieves full policy information by identifier
(define-read-only (fetch-policy-data (policy-identifier uint))
    (map-get? policies { policy-id: policy-identifier })
)

;; Retrieves full claim information by identifier
(define-read-only (fetch-claim-data (claim-identifier uint))
    (map-get? claims { claim-id: claim-identifier })
)

;; Returns all policy identifiers owned by address
(define-read-only (fetch-holder-policies (holder-principal principal))
    (get owned-policy-ids (map-get? policyholder-registry { owner-address: holder-principal }))
)

;; Verifies assessor authorization status
(define-read-only (verify-assessor-authorization (assessor-principal principal))
    (default-to false (get authorization-active (map-get? assessor-registry { assessor-address: assessor-principal })))
)

;; Returns current total insurance fund balance
(define-read-only (fetch-fund-balance)
    (var-get insurance-fund-balance)
)

;; Returns next policy identifier to be assigned
(define-read-only (fetch-next-policy-id)
    (var-get policy-id-counter)
)

;; Returns next claim identifier to be assigned
(define-read-only (fetch-next-claim-id)
    (var-get claim-id-counter)
)

;; Validates policy active status and payment currency
(define-read-only (validate-policy-standing (policy-identifier uint))
    (let
        (
            (validated-policy-id policy-identifier)
        )
        (and (is-policy-currently-active validated-policy-id) (are-premiums-current validated-policy-id))
    )
)

;; Calculates estimated premium for coverage specifications
(define-read-only (estimate-premium-cost (coverage-value uint) (risk-classification uint) (coverage-duration-blocks uint))
    (compute-premium-amount coverage-value risk-classification coverage-duration-blocks)
)

;; Withdraws surplus funds from insurance pool (administrator only)
(define-public (extract-contract-funds (withdrawal-amount uint))
    (begin
        ;; Verify administrator privileges
        (asserts! (is-eq tx-sender contract-administrator) ERR-ADMINISTRATOR-ONLY)
        (asserts! (> withdrawal-amount u0) ERR-INVALID-AMOUNT)
        (asserts! (<= withdrawal-amount (var-get insurance-fund-balance)) ERR-INSUFFICIENT-BALANCE)
        
        ;; Process fund withdrawal
        (try! (as-contract (stx-transfer? withdrawal-amount tx-sender contract-administrator)))
        (var-set insurance-fund-balance (- (var-get insurance-fund-balance) withdrawal-amount))
        
        (ok withdrawal-amount)
    )
)

;; Modifies minimum premium requirement (administrator only)
(define-public (adjust-minimum-premium (updated-minimum-amount uint))
    (let
        (
            (validated-minimum-value updated-minimum-amount)
        )
        ;; Verify administrator authorization
        (asserts! (is-eq tx-sender contract-administrator) ERR-ADMINISTRATOR-ONLY)
        (asserts! (> validated-minimum-value u0) ERR-INVALID-AMOUNT)
        
        ;; Apply new minimum threshold
        (var-set minimum-premium-threshold validated-minimum-value)
        (ok true)
    )
)