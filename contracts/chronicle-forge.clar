;; ChronicleForge - Decentralized Narrative Creation Platform

;; Constants
(define-constant platform-administrator tx-sender)
(define-constant error-admin-access-denied (err u100))
(define-constant error-chronicle-not-found (err u101))
(define-constant error-chronicle-already-exists (err u102))
(define-constant error-consensus-period-expired (err u103))
(define-constant error-invalid-selection (err u104))
(define-constant error-invalid-parameters (err u105))
(define-constant error-empty-content (err u106))

;; Data Storage Maps
(define-map chronicle-repository
  { chronicle-id: uint }
  { chronicle-title: (string-ascii 100), current-segment-count: uint, chronicle-sealed: bool }
)

(define-map segment-storage
  { chronicle-id: uint, segment-index: uint }
  { segment-content: (string-utf8 1000), segment-author: principal }
)

(define-map narrative-decisions
  { chronicle-id: uint, decision-id: uint }
  { decision-options: (list 2 (string-ascii 100)), option-votes: (list 2 uint), consensus-active: bool }
)

(define-map author-registry { chronicle-id: uint, author-wallet: principal } bool)

;; NFT Token Definition
(define-non-fungible-token chronicle-ownership uint)

;; State Variables
(define-data-var total-chronicles-minted uint u0)
(define-data-var total-decisions-created uint u0)

;; Internal Helper Functions
(define-private (verify-admin-privileges)
  (is-eq tx-sender platform-administrator)
)

(define-private (validate-ascii-content (input (string-ascii 100)))
  (> (len input) u0)
)

(define-private (validate-utf8-content (input (string-utf8 1000)))
  (> (len input) u0)
)

(define-private (validate-chronicle-existence (chronicle-id uint))
  (and (> chronicle-id u0) (<= chronicle-id (var-get total-chronicles-minted)))
)

(define-private (validate-decision-existence (decision-id uint))
  (and (> decision-id u0) (<= decision-id (var-get total-decisions-created)))
)

;; Public Interface Functions
(define-public (forge-chronicle-segment (chronicle-id uint) (segment-content (string-utf8 1000)))
  (let
    (
      (verified-chronicle-id chronicle-id)
      (verified-segment-content segment-content)
      (current-chronicle (unwrap! (map-get? chronicle-repository { chronicle-id: verified-chronicle-id }) (err error-chronicle-not-found)))
      (next-segment-index (+ (get current-segment-count current-chronicle) u1))
    )
    ;; Validate inputs
    (asserts! (validate-chronicle-existence verified-chronicle-id) (err error-invalid-parameters))
    (asserts! (validate-utf8-content verified-segment-content) (err error-empty-content))
    (asserts! (not (get chronicle-sealed current-chronicle)) (err error-consensus-period-expired))
    
    (map-set segment-storage { chronicle-id: verified-chronicle-id, segment-index: next-segment-index } 
      { segment-content: verified-segment-content, segment-author: tx-sender })
    (map-set chronicle-repository { chronicle-id: verified-chronicle-id }
      (merge current-chronicle { current-segment-count: next-segment-index }))
    (map-set author-registry { chronicle-id: verified-chronicle-id, author-wallet: tx-sender } true)
    (ok next-segment-index)
  )
)

(define-public (propose-narrative-fork (chronicle-id uint) (primary-path (string-ascii 100)) (alternate-path (string-ascii 100)))
  (let
    (
      (verified-chronicle-id chronicle-id)
      (verified-primary-path primary-path)
      (verified-alternate-path alternate-path)
      (current-chronicle (unwrap! (map-get? chronicle-repository { chronicle-id: verified-chronicle-id }) (err error-chronicle-not-found)))
      (next-decision-id (+ (var-get total-decisions-created) u1))
    )
    ;; Validate inputs
    (asserts! (validate-chronicle-existence verified-chronicle-id) (err error-invalid-parameters))
    (asserts! (validate-ascii-content verified-primary-path) (err error-empty-content))
    (asserts! (validate-ascii-content verified-alternate-path) (err error-empty-content))
    (asserts! (not (get chronicle-sealed current-chronicle)) (err error-consensus-period-expired))
    
    (map-set narrative-decisions { chronicle-id: verified-chronicle-id, decision-id: next-decision-id }
      { decision-options: (list verified-primary-path verified-alternate-path), option-votes: (list u0 u0), consensus-active: true })
    (var-set total-decisions-created next-decision-id)
    (ok next-decision-id)
  )
)

(define-public (submit-consensus-vote (chronicle-id uint) (decision-id uint) (chosen-option uint))
  (let
    (
      (verified-chronicle-id chronicle-id)
      (verified-decision-id decision-id)
      (verified-chosen-option chosen-option)
      (current-decision (unwrap! (map-get? narrative-decisions { chronicle-id: verified-chronicle-id, decision-id: verified-decision-id }) (err error-chronicle-not-found)))
      (current-votes (get option-votes current-decision))
    )
    ;; Validate inputs
    (asserts! (validate-chronicle-existence verified-chronicle-id) (err error-invalid-parameters))
    (asserts! (validate-decision-existence verified-decision-id) (err error-invalid-parameters))
    (asserts! (get consensus-active current-decision) (err error-consensus-period-expired))
    (asserts! (or (is-eq verified-chosen-option u0) (is-eq verified-chosen-option u1)) (err error-invalid-selection))
    
    (ok (map-set narrative-decisions { chronicle-id: verified-chronicle-id, decision-id: verified-decision-id }
      (merge current-decision { option-votes: (list
        (if (is-eq verified-chosen-option u0) 
            (+ (default-to u0 (element-at? current-votes u0)) u1) 
            (default-to u0 (element-at? current-votes u0)))
        (if (is-eq verified-chosen-option u1) 
            (+ (default-to u0 (element-at? current-votes u1)) u1) 
            (default-to u0 (element-at? current-votes u1)))
      )})))
  )
)

(define-public (close-consensus-period (chronicle-id uint) (decision-id uint))
  (let
    (
      (verified-chronicle-id chronicle-id)
      (verified-decision-id decision-id)
      (current-decision (unwrap! (map-get? narrative-decisions { chronicle-id: verified-chronicle-id, decision-id: verified-decision-id }) (err error-chronicle-not-found)))
    )
    ;; Validate inputs and permissions
    (asserts! (validate-chronicle-existence verified-chronicle-id) (err error-invalid-parameters))
    (asserts! (validate-decision-existence verified-decision-id) (err error-invalid-parameters))
    (asserts! (verify-admin-privileges) (err error-admin-access-denied))
    
    (ok (map-set narrative-decisions { chronicle-id: verified-chronicle-id, decision-id: verified-decision-id }
      (merge current-decision { consensus-active: false })))
  )
)

(define-public (seal-chronicle (chronicle-id uint))
  (let
    (
      (verified-chronicle-id chronicle-id)
      (current-chronicle (unwrap! (map-get? chronicle-repository { chronicle-id: verified-chronicle-id }) (err error-chronicle-not-found)))
    )
    ;; Validate inputs and permissions
    (asserts! (validate-chronicle-existence verified-chronicle-id) (err error-invalid-parameters))
    (asserts! (verify-admin-privileges) (err error-admin-access-denied))
    
    (ok (map-set chronicle-repository { chronicle-id: verified-chronicle-id }
      (merge current-chronicle { chronicle-sealed: true })))
  )
)

;; Query Functions (Read-only)
(define-read-only (get-chronicle-metadata (chronicle-id uint))
  (map-get? chronicle-repository { chronicle-id: chronicle-id })
)

(define-read-only (get-segment-data (chronicle-id uint) (segment-index uint))
  (map-get? segment-storage { chronicle-id: chronicle-id, segment-index: segment-index })
)

(define-read-only (get-narrative-decision (chronicle-id uint) (decision-id uint))
  (map-get? narrative-decisions { chronicle-id: chronicle-id, decision-id: decision-id })
)

(define-read-only (verify-author-status (chronicle-id uint) (author-wallet principal))
  (default-to false (map-get? author-registry { chronicle-id: chronicle-id, author-wallet: author-wallet }))
)

(define-read-only (get-chronicles-count)
  (var-get total-chronicles-minted)
)

(define-read-only (get-decisions-count)
  (var-get total-decisions-created)
)