;; axe-throwing-coordinator
;; Schedule lane reservations, conduct safety training, inspect throwing axes, 
;; monitor participants, and ensure venue safety

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-lane-occupied (err u105))
(define-constant err-not-certified (err u106))
(define-constant err-equipment-unsafe (err u107))

;; Data Variables
(define-data-var lane-id-nonce uint u0)
(define-data-var reservation-id-nonce uint u0)
(define-data-var equipment-id-nonce uint u0)
(define-data-var incident-id-nonce uint u0)
(define-data-var total-lanes uint u0)

;; Data Maps

;; Lane Management
(define-map lanes
  { lane-id: uint }
  {
    name: (string-ascii 50),
    capacity: uint,
    is-active: bool,
    created-at: uint
  }
)

;; Reservations
(define-map reservations
  { reservation-id: uint }
  {
    lane-id: uint,
    participant: principal,
    start-time: uint,
    duration: uint,
    status: (string-ascii 20),
    created-at: uint
  }
)

;; Safety Certifications
(define-map safety-certifications
  { participant: principal }
  {
    certified-at: uint,
    expiry-date: uint,
    instructor: principal,
    is-valid: bool
  }
)

;; Equipment Tracking
(define-map equipment
  { equipment-id: uint }
  {
    equipment-type: (string-ascii 50),
    condition: (string-ascii 20),
    last-inspection: uint,
    next-inspection: uint,
    is-serviceable: bool
  }
)

;; Participant Records
(define-map participants
  { participant: principal }
  {
    total-sessions: uint,
    safety-violations: uint,
    last-visit: uint,
    is-banned: bool
  }
)

;; Incident Reports
(define-map incidents
  { incident-id: uint }
  {
    lane-id: uint,
    participant: principal,
    incident-type: (string-ascii 50),
    severity: (string-ascii 20),
    reported-at: uint,
    resolved: bool
  }
)

;; Read-only Functions

(define-read-only (get-lane (lane-id uint))
  (map-get? lanes { lane-id: lane-id })
)

(define-read-only (get-reservation (reservation-id uint))
  (map-get? reservations { reservation-id: reservation-id })
)

(define-read-only (get-certification (participant principal))
  (map-get? safety-certifications { participant: participant })
)

(define-read-only (get-equipment (equipment-id uint))
  (map-get? equipment { equipment-id: equipment-id })
)

(define-read-only (get-participant-record (participant principal))
  (map-get? participants { participant: participant })
)

(define-read-only (get-incident (incident-id uint))
  (map-get? incidents { incident-id: incident-id })
)

(define-read-only (is-participant-certified (participant principal))
  (match (map-get? safety-certifications { participant: participant })
    cert (and (get is-valid cert) (> (get expiry-date cert) block-height))
    false
  )
)

(define-read-only (get-total-lanes)
  (var-get total-lanes)
)

;; Private Functions

(define-private (is-lane-available (lane-id uint) (start-time uint))
  (match (map-get? lanes { lane-id: lane-id })
    lane (get is-active lane)
    false
  )
)

;; Public Functions

;; Lane Management
(define-public (create-lane (name (string-ascii 50)) (capacity uint))
  (let
    (
      (new-lane-id (+ (var-get lane-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set lanes
      { lane-id: new-lane-id }
      {
        name: name,
        capacity: capacity,
        is-active: true,
        created-at: block-height
      }
    )
    (var-set lane-id-nonce new-lane-id)
    (var-set total-lanes (+ (var-get total-lanes) u1))
    (ok new-lane-id)
  )
)

(define-public (toggle-lane-status (lane-id uint))
  (let
    (
      (lane-data (unwrap! (map-get? lanes { lane-id: lane-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set lanes
      { lane-id: lane-id }
      (merge lane-data { is-active: (not (get is-active lane-data)) })
    )
    (ok true)
  )
)

;; Reservation Management
(define-public (create-reservation (lane-id uint) (start-time uint) (duration uint))
  (let
    (
      (new-reservation-id (+ (var-get reservation-id-nonce) u1))
      (lane-data (unwrap! (map-get? lanes { lane-id: lane-id }) err-not-found))
    )
    (asserts! (is-participant-certified tx-sender) err-not-certified)
    (asserts! (get is-active lane-data) err-lane-occupied)
    (map-set reservations
      { reservation-id: new-reservation-id }
      {
        lane-id: lane-id,
        participant: tx-sender,
        start-time: start-time,
        duration: duration,
        status: "confirmed",
        created-at: block-height
      }
    )
    (var-set reservation-id-nonce new-reservation-id)
    (ok new-reservation-id)
  )
)

(define-public (cancel-reservation (reservation-id uint))
  (let
    (
      (reservation-data (unwrap! (map-get? reservations { reservation-id: reservation-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get participant reservation-data)) err-unauthorized)
    (map-set reservations
      { reservation-id: reservation-id }
      (merge reservation-data { status: "cancelled" })
    )
    (ok true)
  )
)

;; Safety Certification
(define-public (issue-certification (participant principal) (expiry-date uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set safety-certifications
      { participant: participant }
      {
        certified-at: block-height,
        expiry-date: expiry-date,
        instructor: tx-sender,
        is-valid: true
      }
    )
    (ok true)
  )
)

(define-public (revoke-certification (participant principal))
  (let
    (
      (cert-data (unwrap! (map-get? safety-certifications { participant: participant }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set safety-certifications
      { participant: participant }
      (merge cert-data { is-valid: false })
    )
    (ok true)
  )
)

;; Equipment Management
(define-public (register-equipment (equipment-type (string-ascii 50)) (condition (string-ascii 20)))
  (let
    (
      (new-equipment-id (+ (var-get equipment-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set equipment
      { equipment-id: new-equipment-id }
      {
        equipment-type: equipment-type,
        condition: condition,
        last-inspection: block-height,
        next-inspection: (+ block-height u1000),
        is-serviceable: true
      }
    )
    (var-set equipment-id-nonce new-equipment-id)
    (ok new-equipment-id)
  )
)

(define-public (update-equipment-condition (equipment-id uint) (condition (string-ascii 20)) (is-serviceable bool))
  (let
    (
      (equipment-data (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equipment-data {
        condition: condition,
        last-inspection: block-height,
        next-inspection: (+ block-height u1000),
        is-serviceable: is-serviceable
      })
    )
    (ok true)
  )
)

;; Participant Management
(define-public (update-participant-record (participant principal) (safety-violation bool))
  (let
    (
      (current-record (default-to
        { total-sessions: u0, safety-violations: u0, last-visit: u0, is-banned: false }
        (map-get? participants { participant: participant })
      ))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set participants
      { participant: participant }
      {
        total-sessions: (+ (get total-sessions current-record) u1),
        safety-violations: (if safety-violation 
                             (+ (get safety-violations current-record) u1)
                             (get safety-violations current-record)),
        last-visit: block-height,
        is-banned: (>= (get safety-violations current-record) u3)
      }
    )
    (ok true)
  )
)

;; Incident Reporting
(define-public (report-incident (lane-id uint) (participant principal) 
                                (incident-type (string-ascii 50)) (severity (string-ascii 20)))
  (let
    (
      (new-incident-id (+ (var-get incident-id-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set incidents
      { incident-id: new-incident-id }
      {
        lane-id: lane-id,
        participant: participant,
        incident-type: incident-type,
        severity: severity,
        reported-at: block-height,
        resolved: false
      }
    )
    (var-set incident-id-nonce new-incident-id)
    (ok new-incident-id)
  )
)

(define-public (resolve-incident (incident-id uint))
  (let
    (
      (incident-data (unwrap! (map-get? incidents { incident-id: incident-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set incidents
      { incident-id: incident-id }
      (merge incident-data { resolved: true })
    )
    (ok true)
  )
)

