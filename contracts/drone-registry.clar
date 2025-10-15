;; AgroMap Drone Registry Contract - Drone and Operator Management
;; This contract manages drone registrations, operator certifications, and operational tracking

;; Constants for error handling
(define-constant ERR-NOT-AUTHORIZED (err u1))
(define-constant ERR-DRONE-NOT-FOUND (err u2))
(define-constant ERR-OPERATOR-NOT-FOUND (err u3))
(define-constant ERR-INVALID-DRONE-DATA (err u4))
(define-constant ERR-DRONE-NOT-OPERATIONAL (err u5))
(define-constant ERR-OPERATOR-NOT-CERTIFIED (err u6))
(define-constant ERR-INVALID-CERTIFICATION (err u7))
(define-constant ERR-MAINTENANCE-REQUIRED (err u8))
(define-constant ERR-DRONE-ALREADY-REGISTERED (err u9))
(define-constant ERR-INVALID-FLIGHT-HOURS (err u10))

;; Contract admin
(define-data-var contract-admin principal tx-sender)

;; Drone registration data
(define-map drones uint {
    owner: principal,
    model: (string-ascii 50),
    manufacturer: (string-ascii 50),
    max-coverage-area: uint,
    max-flight-time: uint,
    operational-status: (string-ascii 20),
    registration-date: uint,
    last-maintenance: uint,
    flight-hours: uint,
    sensor-types: (list 5 (string-ascii 30))
})

;; Operator certification data
(define-map operators principal {
    certification-level: (string-ascii 20),
    certification-date: uint,
    expiry-date: uint,
    flight-experience: uint,
    specializations: (list 5 (string-ascii 30)),
    status: (string-ascii 20),
    verified-by: principal
})

;; Drone-operator assignments for tracking who can operate which drone
(define-map drone-operator-assignments {drone-id: uint, operator: principal} {
    assigned-date: uint,
    assignment-status: (string-ascii 20),
    flight-hours-together: uint,
    last-operation: uint
})

;; Flight operation records
(define-map flight-operations uint {
    drone-id: uint,
    operator: principal,
    operation-type: (string-ascii 30),
    start-time: uint,
    end-time: (optional uint),
    flight-duration: uint,
    area-covered: uint,
    fuel-consumed: uint,
    status: (string-ascii 20)
})

;; Maintenance records
(define-map maintenance-records uint {
    drone-id: uint,
    maintenance-type: (string-ascii 30),
    performed-by: principal,
    maintenance-date: uint,
    cost: uint,
    description: (string-ascii 200),
    next-maintenance-due: uint
})

;; Auto-incrementing counters
(define-data-var drone-counter uint u0)
(define-data-var operation-counter uint u0)
(define-data-var maintenance-counter uint u0)

;; Registry statistics
(define-data-var total-drones-registered uint u0)
(define-data-var total-operators-certified uint u0)
(define-data-var total-flight-hours uint u0)
(define-data-var total-operations uint u0)

;; Admin functions
(define-public (set-contract-admin (new-admin principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
        (ok (var-set contract-admin new-admin))
    )
)

;; Register a new drone in the system
(define-public (register-drone 
    (model (string-ascii 50)) 
    (manufacturer (string-ascii 50)) 
    (max-coverage-area uint) 
    (max-flight-time uint)
    (sensor-types (list 5 (string-ascii 30)))
)
    (let (
        (drone-id (+ (var-get drone-counter) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
        ;; Validate input data
        (asserts! (> max-coverage-area u0) ERR-INVALID-DRONE-DATA)
        (asserts! (> max-flight-time u0) ERR-INVALID-DRONE-DATA)
        
        ;; Store drone data
        (map-set drones drone-id {
            owner: tx-sender,
            model: model,
            manufacturer: manufacturer,
            max-coverage-area: max-coverage-area,
            max-flight-time: max-flight-time,
            operational-status: "operational",
            registration-date: current-time,
            last-maintenance: current-time,
            flight-hours: u0,
            sensor-types: sensor-types
        })
        
        ;; Update counters
        (var-set drone-counter drone-id)
        (var-set total-drones-registered (+ (var-get total-drones-registered) u1))
        
        (ok drone-id)
    )
)

;; Certify an operator
(define-public (certify-operator 
    (operator principal) 
    (certification-level (string-ascii 20))
    (flight-experience uint)
    (specializations (list 5 (string-ascii 30)))
    (validity-period uint)
)
    (let (
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (expiry-time (+ current-time validity-period))
    )
        ;; Only admin can certify operators
        (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
        
        ;; Store operator certification
        (map-set operators operator {
            certification-level: certification-level,
            certification-date: current-time,
            expiry-date: expiry-time,
            flight-experience: flight-experience,
            specializations: specializations,
            status: "certified",
            verified-by: tx-sender
        })
        
        ;; Update statistics
        (var-set total-operators-certified (+ (var-get total-operators-certified) u1))
        
        (ok true)
    )
)

;; Assign operator to drone
(define-public (assign-operator-to-drone (drone-id uint) (operator principal))
    (let (
        (drone-data (unwrap! (map-get? drones drone-id) ERR-DRONE-NOT-FOUND))
        (operator-data (unwrap! (map-get? operators operator) ERR-OPERATOR-NOT-FOUND))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
        ;; Check permissions - drone owner or admin can assign
        (asserts! (or 
            (is-eq tx-sender (get owner drone-data))
            (is-eq tx-sender (var-get contract-admin))
        ) ERR-NOT-AUTHORIZED)
        
        ;; Validate operator certification
        (asserts! (is-eq (get status operator-data) "certified") ERR-OPERATOR-NOT-CERTIFIED)
        (asserts! (> (get expiry-date operator-data) current-time) ERR-INVALID-CERTIFICATION)
        
        ;; Create assignment
        (map-set drone-operator-assignments {drone-id: drone-id, operator: operator} {
            assigned-date: current-time,
            assignment-status: "active",
            flight-hours-together: u0,
            last-operation: u0
        })
        
        (ok true)
    )
)

;; Start flight operation
(define-public (start-flight-operation 
    (drone-id uint)
    (operation-type (string-ascii 30))
    (estimated-area uint)
)
    (let (
        (operation-id (+ (var-get operation-counter) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (drone-data (unwrap! (map-get? drones drone-id) ERR-DRONE-NOT-FOUND))
        (operator-data (unwrap! (map-get? operators tx-sender) ERR-OPERATOR-NOT-FOUND))
    )
        ;; Validate drone and operator status
        (asserts! (is-eq (get operational-status drone-data) "operational") ERR-DRONE-NOT-OPERATIONAL)
        (asserts! (is-eq (get status operator-data) "certified") ERR-OPERATOR-NOT-CERTIFIED)
        (asserts! (> (get expiry-date operator-data) current-time) ERR-INVALID-CERTIFICATION)
        
        ;; Check if operator is assigned to this drone
        (asserts! (is-some (map-get? drone-operator-assignments {drone-id: drone-id, operator: tx-sender})) ERR-NOT-AUTHORIZED)
        
        ;; Create flight operation record
        (map-set flight-operations operation-id {
            drone-id: drone-id,
            operator: tx-sender,
            operation-type: operation-type,
            start-time: current-time,
            end-time: none,
            flight-duration: u0,
            area-covered: u0,
            fuel-consumed: u0,
            status: "in-progress"
        })
        
        ;; Update operation counter
        (var-set operation-counter operation-id)
        
        (ok operation-id)
    )
)

;; Complete flight operation
(define-public (complete-flight-operation 
    (operation-id uint)
    (area-covered uint)
    (fuel-consumed uint)
)
    (let (
        (operation-data (unwrap! (map-get? flight-operations operation-id) ERR-DRONE-NOT-FOUND))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (flight-duration (- current-time (get start-time operation-data)))
        (drone-id (get drone-id operation-data))
        (drone-data (unwrap! (map-get? drones drone-id) ERR-DRONE-NOT-FOUND))
    )
        ;; Validate operator permissions
        (asserts! (is-eq tx-sender (get operator operation-data)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status operation-data) "in-progress") ERR-INVALID-DRONE-DATA)
        
        ;; Update operation record
        (map-set flight-operations operation-id (merge operation-data {
            end-time: (some current-time),
            flight-duration: flight-duration,
            area-covered: area-covered,
            fuel-consumed: fuel-consumed,
            status: "completed"
        }))
        
        ;; Update drone flight hours
        (map-set drones drone-id (merge drone-data {
            flight-hours: (+ (get flight-hours drone-data) flight-duration)
        }))
        
        ;; Update assignment tracking
        (match (map-get? drone-operator-assignments {drone-id: drone-id, operator: tx-sender})
            assignment-data 
            (map-set drone-operator-assignments {drone-id: drone-id, operator: tx-sender} (merge assignment-data {
                flight-hours-together: (+ (get flight-hours-together assignment-data) flight-duration),
                last-operation: current-time
            }))
            true ;; If no assignment found, continue anyway
        )
        
        ;; Update global statistics
        (var-set total-flight-hours (+ (var-get total-flight-hours) flight-duration))
        (var-set total-operations (+ (var-get total-operations) u1))
        
        (ok true)
    )
)

;; Schedule maintenance for a drone
(define-public (schedule-maintenance 
    (drone-id uint)
    (maintenance-type (string-ascii 30))
    (cost uint)
    (description (string-ascii 200))
    (next-due uint)
)
    (let (
        (maintenance-id (+ (var-get maintenance-counter) u1))
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
        (drone-data (unwrap! (map-get? drones drone-id) ERR-DRONE-NOT-FOUND))
    )
        ;; Check permissions
        (asserts! (or 
            (is-eq tx-sender (get owner drone-data))
            (is-eq tx-sender (var-get contract-admin))
        ) ERR-NOT-AUTHORIZED)
        
        ;; Record maintenance
        (map-set maintenance-records maintenance-id {
            drone-id: drone-id,
            maintenance-type: maintenance-type,
            performed-by: tx-sender,
            maintenance-date: current-time,
            cost: cost,
            description: description,
            next-maintenance-due: next-due
        })
        
        ;; Update drone maintenance date
        (map-set drones drone-id (merge drone-data {
            last-maintenance: current-time
        }))
        
        (var-set maintenance-counter maintenance-id)
        
        (ok maintenance-id)
    )
)

;; Update drone operational status
(define-public (update-drone-status (drone-id uint) (new-status (string-ascii 20)))
    (let (
        (drone-data (unwrap! (map-get? drones drone-id) ERR-DRONE-NOT-FOUND))
    )
        ;; Check permissions
        (asserts! (or 
            (is-eq tx-sender (get owner drone-data))
            (is-eq tx-sender (var-get contract-admin))
        ) ERR-NOT-AUTHORIZED)
        
        ;; Update status
        (map-set drones drone-id (merge drone-data {
            operational-status: new-status
        }))
        
        (ok true)
    )
)

;; Read-only functions
(define-read-only (get-drone-info (drone-id uint))
    (map-get? drones drone-id)
)

(define-read-only (get-operator-info (operator principal))
    (map-get? operators operator)
)

(define-read-only (get-operation-info (operation-id uint))
    (map-get? flight-operations operation-id)
)

(define-read-only (get-maintenance-record (maintenance-id uint))
    (map-get? maintenance-records maintenance-id)
)

(define-read-only (get-drone-operator-assignment (drone-id uint) (operator principal))
    (map-get? drone-operator-assignments {drone-id: drone-id, operator: operator})
)

;; Verification functions
(define-read-only (is-operator-certified (operator principal))
    (let (
        (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
        (match (map-get? operators operator)
            operator-data (and 
                (is-eq (get status operator-data) "certified")
                (> (get expiry-date operator-data) current-time)
            )
            false
        )
    )
)

(define-read-only (is-drone-operational (drone-id uint))
    (match (map-get? drones drone-id)
        drone-data (is-eq (get operational-status drone-data) "operational")
        false
    )
)

(define-read-only (can-operator-fly-drone (drone-id uint) (operator principal))
    (and 
        (is-operator-certified operator)
        (is-drone-operational drone-id)
        (is-some (map-get? drone-operator-assignments {drone-id: drone-id, operator: operator}))
    )
)

;; Get registry statistics
(define-read-only (get-registry-stats)
    {
        total-drones: (var-get total-drones-registered),
        total-operators: (var-get total-operators-certified),
        total-flight-hours: (var-get total-flight-hours),
        total-operations: (var-get total-operations),
        drone-counter: (var-get drone-counter),
        operation-counter: (var-get operation-counter),
        maintenance-counter: (var-get maintenance-counter)
    }
)

;; Get contract admin
(define-read-only (get-contract-admin)
    (var-get contract-admin)
)

;; title: drone-registry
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

