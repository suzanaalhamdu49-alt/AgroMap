;; AgroMap Core Contract - Farmland Mapping and Coverage Tracking
;; This contract manages field registrations and mapping sessions for agricultural drone operations

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u1))
(define-constant ERR-FIELD-NOT-FOUND (err u2))
(define-constant ERR-SESSION-NOT-FOUND (err u3))
(define-constant ERR-INVALID-COVERAGE (err u4))
(define-constant ERR-SESSION-ALREADY-COMPLETED (err u5))
(define-constant ERR-INVALID-FIELD-DATA (err u6))
(define-constant ERR-SESSION-IN-PROGRESS (err u7))
(define-constant ERR-INSUFFICIENT-PERMISSIONS (err u8))
(define-constant ERR-INVALID-COORDINATES (err u9))
(define-constant ERR-FIELD-ALREADY-EXISTS (err u10))

;; Contract owner and admin functions
(define-constant CONTRACT-OWNER tx-sender)
(define-data-var contract-admin principal tx-sender)

;; Field registration data
(define-map fields uint {
    owner: principal,
    total-area: uint,
    coordinates: {lat: int, lng: int},
    field-type: (string-ascii 50),
    status: (string-ascii 20),
    registration-time: uint,
    last-updated: uint
})

;; Mapping sessions data
(define-map mapping-sessions uint {
    field-id: uint,
    drone-id: uint,
    operator: principal,
    coverage-percentage: uint,
    start-time: uint,
    completion-time: (optional uint),
    status: (string-ascii 20),
    coverage-areas: (list 10 {lat: int, lng: int, area: uint})
})

;; Field permissions for delegated access
(define-map field-permissions {field-id: uint, operator: principal} bool)

;; Coverage history for verification
(define-map coverage-history uint {
    session-id: uint,
    timestamp: uint,
    coverage-delta: uint,
    verified-by: principal
})

;; Auto-incrementing counters
(define-data-var field-counter uint u0)
(define-data-var session-counter uint u0)
(define-data-var coverage-history-counter uint u0)

;; Statistics tracking
(define-data-var total-fields-registered uint u0)
(define-data-var total-sessions-completed uint u0)
(define-data-var total-area-mapped uint u0)

;; Admin functions
(define-public (set-contract-admin (new-admin principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
        (ok (var-set contract-admin new-admin))
    )
)

;; Field registration function
(define-public (register-field (total-area uint) (coordinates {lat: int, lng: int}) (field-type (string-ascii 50)))
    (let (
        (field-id (+ (var-get field-counter) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
        ;; Validate input data
        (asserts! (> total-area u0) ERR-INVALID-FIELD-DATA)
        (asserts! (and (> (get lat coordinates) -90000000) (< (get lat coordinates) 90000000)) ERR-INVALID-COORDINATES)
        (asserts! (and (> (get lng coordinates) -180000000) (< (get lng coordinates) 180000000)) ERR-INVALID-COORDINATES)
        
        ;; Store field data
        (map-set fields field-id {
            owner: tx-sender,
            total-area: total-area,
            coordinates: coordinates,
            field-type: field-type,
            status: "active",
            registration-time: current-time,
            last-updated: current-time
        })
        
        ;; Update counters
        (var-set field-counter field-id)
        (var-set total-fields-registered (+ (var-get total-fields-registered) u1))
        
        (ok field-id)
    )
)

;; Start a new mapping session
(define-public (start-mapping-session (field-id uint) (drone-id uint) (operator principal))
    (let (
        (session-id (+ (var-get session-counter) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (field-data (unwrap! (map-get? fields field-id) ERR-FIELD-NOT-FOUND))
    )
        ;; Check permissions
        (asserts! (or 
            (is-eq tx-sender (get owner field-data))
            (default-to false (map-get? field-permissions {field-id: field-id, operator: tx-sender}))
        ) ERR-NOT-AUTHORIZED)
        
        ;; Validate drone and field status
        (asserts! (is-eq (get status field-data) "active") ERR-INVALID-FIELD-DATA)
        
        ;; Create new session
        (map-set mapping-sessions session-id {
            field-id: field-id,
            drone-id: drone-id,
            operator: operator,
            coverage-percentage: u0,
            start-time: current-time,
            completion-time: none,
            status: "in-progress",
            coverage-areas: (list)
        })
        
        ;; Update session counter
        (var-set session-counter session-id)
        
        (ok session-id)
    )
)

;; Update coverage progress for an active session
(define-public (update-coverage (session-id uint) (new-coverage uint) (coverage-area {lat: int, lng: int, area: uint}))
    (let (
        (session-data (unwrap! (map-get? mapping-sessions session-id) ERR-SESSION-NOT-FOUND))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (coverage-delta (if (> new-coverage (get coverage-percentage session-data))
            (- new-coverage (get coverage-percentage session-data))
            u0
        ))
        (history-id (+ (var-get coverage-history-counter) u1))
    )
        ;; Validate session status and coverage
        (asserts! (is-eq (get status session-data) "in-progress") ERR-SESSION-ALREADY-COMPLETED)
        (asserts! (<= new-coverage u100) ERR-INVALID-COVERAGE)
        (asserts! (>= new-coverage (get coverage-percentage session-data)) ERR-INVALID-COVERAGE)
        
        ;; Check operator permissions
        (asserts! (is-eq tx-sender (get operator session-data)) ERR-NOT-AUTHORIZED)
        
        ;; Update session with new coverage
        (map-set mapping-sessions session-id (merge session-data {
            coverage-percentage: new-coverage,
            coverage-areas: (unwrap-panic (as-max-len? 
                (append (get coverage-areas session-data) coverage-area) u10
            ))
        }))
        
        ;; Record coverage history
        (map-set coverage-history history-id {
            session-id: session-id,
            timestamp: current-time,
            coverage-delta: coverage-delta,
            verified-by: tx-sender
        })
        
        (var-set coverage-history-counter history-id)
        
        (ok new-coverage)
    )
)

;; Complete a mapping session
(define-public (complete-session (session-id uint))
    (let (
        (session-data (unwrap! (map-get? mapping-sessions session-id) ERR-SESSION-NOT-FOUND))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (field-data (unwrap! (map-get? fields (get field-id session-data)) ERR-FIELD-NOT-FOUND))
    )
        ;; Validate session and permissions
        (asserts! (is-eq (get status session-data) "in-progress") ERR-SESSION-ALREADY-COMPLETED)
        (asserts! (or 
            (is-eq tx-sender (get operator session-data))
            (is-eq tx-sender (get owner field-data))
        ) ERR-NOT-AUTHORIZED)
        
        ;; Update session completion
        (map-set mapping-sessions session-id (merge session-data {
            completion-time: (some current-time),
            status: "completed"
        }))
        
        ;; Update statistics
        (var-set total-sessions-completed (+ (var-get total-sessions-completed) u1))
        (var-set total-area-mapped (+ (var-get total-area-mapped) 
            (/ (* (get total-area field-data) (get coverage-percentage session-data)) u100)
        ))
        
        (ok true)
    )
)

;; Grant field access permissions to operators
(define-public (grant-field-permission (field-id uint) (operator principal))
    (let (
        (field-data (unwrap! (map-get? fields field-id) ERR-FIELD-NOT-FOUND))
    )
        (asserts! (is-eq tx-sender (get owner field-data)) ERR-NOT-AUTHORIZED)
        (map-set field-permissions {field-id: field-id, operator: operator} true)
        (ok true)
    )
)

;; Revoke field access permissions
(define-public (revoke-field-permission (field-id uint) (operator principal))
    (let (
        (field-data (unwrap! (map-get? fields field-id) ERR-FIELD-NOT-FOUND))
    )
        (asserts! (is-eq tx-sender (get owner field-data)) ERR-NOT-AUTHORIZED)
        (map-set field-permissions {field-id: field-id, operator: operator} false)
        (ok true)
    )
)

;; Update field status (active, maintenance, inactive)
(define-public (update-field-status (field-id uint) (new-status (string-ascii 20)))
    (let (
        (field-data (unwrap! (map-get? fields field-id) ERR-FIELD-NOT-FOUND))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
        (asserts! (is-eq tx-sender (get owner field-data)) ERR-NOT-AUTHORIZED)
        
        (map-set fields field-id (merge field-data {
            status: new-status,
            last-updated: current-time
        }))
        
        (ok true)
    )
)

;; Read-only functions for data retrieval
(define-read-only (get-field-info (field-id uint))
    (map-get? fields field-id)
)

(define-read-only (get-session-info (session-id uint))
    (map-get? mapping-sessions session-id)
)

(define-read-only (get-coverage-history (history-id uint))
    (map-get? coverage-history history-id)
)

(define-read-only (has-field-permission (field-id uint) (operator principal))
    (default-to false (map-get? field-permissions {field-id: field-id, operator: operator}))
)

;; Verification functions
(define-read-only (verify-coverage-claim (session-id uint) (claimed-percentage uint))
    (match (map-get? mapping-sessions session-id)
        session-data (ok (is-eq (get coverage-percentage session-data) claimed-percentage))
        ERR-SESSION-NOT-FOUND
    )
)

;; Calculate total coverage for a field across all sessions
(define-read-only (calculate-field-total-coverage (field-id uint))
    (let (
        (field-data (unwrap! (map-get? fields field-id) ERR-FIELD-NOT-FOUND))
    )
        ;; This would require iteration in a real implementation
        ;; For now, return basic field info
        (ok (get total-area field-data))
    )
)

;; Get system statistics
(define-read-only (get-system-stats)
    {
        total-fields: (var-get total-fields-registered),
        total-sessions: (var-get total-sessions-completed),
        total-area-mapped: (var-get total-area-mapped),
        field-counter: (var-get field-counter),
        session-counter: (var-get session-counter)
    }
)

;; Get contract admin
(define-read-only (get-contract-admin)
    (var-get contract-admin)
)

;; title: agro-map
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

