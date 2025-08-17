;; Pharmaceutical Manufacturing Batch Management Contract
;; Manages production batches, ingredient consumption, and manufacturing records

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-BATCH-NOT-FOUND (err u201))
(define-constant ERR-INVALID-INPUT (err u202))
(define-constant ERR-BATCH-ALREADY-STARTED (err u203))
(define-constant ERR-BATCH-NOT-STARTED (err u204))
(define-constant ERR-BATCH-ALREADY-COMPLETED (err u205))
(define-constant ERR-INVALID-STATUS (err u206))
(define-constant ERR-INSUFFICIENT-INGREDIENTS (err u207))
(define-constant ERR-INVALID-YIELD (err u208))

;; Data Variables
(define-data-var batch-counter uint u0)
(define-data-var process-step-counter uint u0)

;; Data Maps
(define-map manufacturing-batches
  { batch-id: (string-ascii 50) }
  {
    batch-number: uint,
    product-code: (string-ascii 30),
    product-name: (string-ascii 100),
    planned-quantity: uint,
    actual-quantity: uint,
    unit: (string-ascii 20),
    start-date: uint,
    end-date: uint,
    planned-duration: uint,
    actual-duration: uint,
    yield-percentage: uint,
    operator: principal,
    supervisor: principal,
    status: (string-ascii 20),
    created-at: uint,
    created-by: principal,
    equipment-used: (list 10 (string-ascii 50)),
    environmental-conditions: (string-ascii 200)
  }
)

(define-map batch-ingredients
  { batch-id: (string-ascii 50), ingredient-sequence: uint }
  {
    ingredient-id: uint,
    ingredient-name: (string-ascii 100),
    planned-quantity: uint,
    actual-quantity: uint,
    unit: (string-ascii 20),
    consumption-time: uint,
    lot-number: (string-ascii 50),
    expiry-date: uint
  }
)

(define-map process-steps
  { step-id: uint }
  {
    batch-id: (string-ascii 50),
    step-number: uint,
    step-name: (string-ascii 100),
    description: (string-ascii 300),
    start-time: uint,
    end-time: uint,
    duration: uint,
    operator: principal,
    parameters: (string-ascii 500),
    status: (string-ascii 20),
    notes: (string-ascii 300)
  }
)

(define-map batch-deviations
  { batch-id: (string-ascii 50), deviation-id: uint }
  {
    deviation-type: (string-ascii 50),
    description: (string-ascii 300),
    impact-assessment: (string-ascii 300),
    corrective-action: (string-ascii 300),
    reported-by: principal,
    reported-at: uint,
    status: (string-ascii 20),
    approved-by: principal,
    approval-date: uint
  }
)

(define-map authorized-users
  { user: principal }
  { role: (string-ascii 20), active: bool }
)

(define-map product-specifications
  { product-code: (string-ascii 30) }
  {
    product-name: (string-ascii 100),
    standard-yield: uint,
    batch-size-min: uint,
    batch-size-max: uint,
    process-time: uint,
    approved: bool,
    approval-date: uint
  }
)

;; Authorization Functions
(define-private (is-authorized (user principal) (required-role (string-ascii 20)))
  (match (map-get? authorized-users { user: user })
    user-data (and (get active user-data) (is-eq (get role user-data) required-role))
    false
  )
)

(define-private (is-admin (user principal))
  (or (is-eq user CONTRACT-OWNER) (is-authorized user "admin"))
)

(define-private (is-manufacturer (user principal))
  (or (is-admin user) (is-authorized user "manufacturer"))
)

(define-private (is-supervisor (user principal))
  (or (is-admin user) (is-authorized user "supervisor"))
)

(define-private (is-operator (user principal))
  (or (is-supervisor user) (is-authorized user "operator"))
)

;; Helper Functions
(define-private (calculate-yield (actual-quantity uint) (planned-quantity uint))
  (if (> planned-quantity u0)
    (/ (* actual-quantity u100) planned-quantity)
    u0
  )
)

(define-private (calculate-duration (start-time uint) (end-time uint))
  (if (> end-time start-time)
    (- end-time start-time)
    u0
  )
)

;; Public Functions

;; Add authorized user
(define-public (add-authorized-user (user principal) (role (string-ascii 20)))
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (or (is-eq role "admin") (is-eq role "supervisor") (is-eq role "operator") (is-eq role "manufacturer")) ERR-INVALID-INPUT)
    (ok (map-set authorized-users { user: user } { role: role, active: true }))
  )
)

;; Register product specification
(define-public (register-product-spec
  (product-code (string-ascii 30))
  (product-name (string-ascii 100))
  (standard-yield uint)
  (batch-size-min uint)
  (batch-size-max uint)
  (process-time uint)
)
  (begin
    (asserts! (is-admin tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> (len product-code) u0) ERR-INVALID-INPUT)
    (asserts! (> (len product-name) u0) ERR-INVALID-INPUT)
    (asserts! (> standard-yield u0) ERR-INVALID-INPUT)
    (asserts! (> batch-size-max batch-size-min) ERR-INVALID-INPUT)

    (ok (map-set product-specifications
      { product-code: product-code }
      {
        product-name: product-name,
        standard-yield: standard-yield,
        batch-size-min: batch-size-min,
        batch-size-max: batch-size-max,
        process-time: process-time,
        approved: true,
        approval-date: block-height
      }
    ))
  )
)

;; Create new manufacturing batch
(define-public (create-batch
  (batch-id (string-ascii 50))
  (product-code (string-ascii 30))
  (planned-quantity uint)
  (unit (string-ascii 20))
  (supervisor principal)
  (equipment-used (list 10 (string-ascii 50)))
  (environmental-conditions (string-ascii 200))
)
  (let
    (
      (batch-number (+ (var-get batch-counter) u1))
    )
    (begin
      (asserts! (is-supervisor tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (> (len batch-id) u0) ERR-INVALID-INPUT)
      (asserts! (> (len product-code) u0) ERR-INVALID-INPUT)
      (asserts! (> planned-quantity u0) ERR-INVALID-INPUT)
      (asserts! (> (len unit) u0) ERR-INVALID-INPUT)
      (asserts! (is-none (map-get? manufacturing-batches { batch-id: batch-id })) ERR-BATCH-ALREADY-STARTED)

      ;; Verify product specification exists
      (asserts! (is-some (map-get? product-specifications { product-code: product-code })) ERR-INVALID-INPUT)

      (match (map-get? product-specifications { product-code: product-code })
        product-spec
        (begin
          (asserts! (>= planned-quantity (get batch-size-min product-spec)) ERR-INVALID-INPUT)
          (asserts! (<= planned-quantity (get batch-size-max product-spec)) ERR-INVALID-INPUT)

          (map-set manufacturing-batches
            { batch-id: batch-id }
            {
              batch-number: batch-number,
              product-code: product-code,
              product-name: (get product-name product-spec),
              planned-quantity: planned-quantity,
              actual-quantity: u0,
              unit: unit,
              start-date: u0,
              end-date: u0,
              planned-duration: (get process-time product-spec),
              actual-duration: u0,
              yield-percentage: u0,
              operator: tx-sender,
              supervisor: supervisor,
              status: "created",
              created-at: block-height,
              created-by: tx-sender,
              equipment-used: equipment-used,
              environmental-conditions: environmental-conditions
            }
          )
          (var-set batch-counter batch-number)
          (ok batch-id)
        )
        ERR-INVALID-INPUT
      )
    )
  )
)

;; Start batch production
(define-public (start-batch (batch-id (string-ascii 50)))
  (match (map-get? manufacturing-batches { batch-id: batch-id })
    batch-data
    (begin
      (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status batch-data) "created") ERR-BATCH-ALREADY-STARTED)

      (map-set manufacturing-batches
        { batch-id: batch-id }
        (merge batch-data {
          status: "in-progress",
          start-date: block-height,
          operator: tx-sender
        })
      )
      (ok true)
    )
    ERR-BATCH-NOT-FOUND
  )
)

;; Complete batch production
(define-public (complete-batch (batch-id (string-ascii 50)) (actual-quantity uint))
  (match (map-get? manufacturing-batches { batch-id: batch-id })
    batch-data
    (begin
      (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status batch-data) "in-progress") ERR-BATCH-NOT-STARTED)
      (asserts! (> actual-quantity u0) ERR-INVALID-INPUT)

      (let
        (
          (actual-duration (calculate-duration (get start-date batch-data) block-height))
          (yield-pct (calculate-yield actual-quantity (get planned-quantity batch-data)))
        )
        (map-set manufacturing-batches
          { batch-id: batch-id }
          (merge batch-data {
            status: "completed",
            end-date: block-height,
            actual-quantity: actual-quantity,
            actual-duration: actual-duration,
            yield-percentage: yield-pct
          })
        )
        (ok true)
      )
    )
    ERR-BATCH-NOT-FOUND
  )
)

;; Add ingredient to batch
(define-public (add-batch-ingredient
  (batch-id (string-ascii 50))
  (ingredient-sequence uint)
  (ingredient-id uint)
  (ingredient-name (string-ascii 100))
  (planned-quantity uint)
  (unit (string-ascii 20))
  (lot-number (string-ascii 50))
  (expiry-date uint)
)
  (match (map-get? manufacturing-batches { batch-id: batch-id })
    batch-data
    (begin
      (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (or (is-eq (get status batch-data) "created") (is-eq (get status batch-data) "in-progress")) ERR-BATCH-ALREADY-COMPLETED)
      (asserts! (> planned-quantity u0) ERR-INVALID-INPUT)
      (asserts! (> expiry-date block-height) ERR-INVALID-INPUT)

      (map-set batch-ingredients
        { batch-id: batch-id, ingredient-sequence: ingredient-sequence }
        {
          ingredient-id: ingredient-id,
          ingredient-name: ingredient-name,
          planned-quantity: planned-quantity,
          actual-quantity: u0,
          unit: unit,
          consumption-time: u0,
          lot-number: lot-number,
          expiry-date: expiry-date
        }
      )
      (ok true)
    )
    ERR-BATCH-NOT-FOUND
  )
)

;; Consume ingredient in batch
(define-public (consume-batch-ingredient
  (batch-id (string-ascii 50))
  (ingredient-sequence uint)
  (actual-quantity uint)
)
  (match (map-get? batch-ingredients { batch-id: batch-id, ingredient-sequence: ingredient-sequence })
    ingredient-data
    (begin
      (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (> actual-quantity u0) ERR-INVALID-INPUT)
      (asserts! (<= actual-quantity (get planned-quantity ingredient-data)) ERR-INVALID-INPUT)

      (match (map-get? manufacturing-batches { batch-id: batch-id })
        batch-data
        (begin
          (asserts! (is-eq (get status batch-data) "in-progress") ERR-BATCH-NOT-STARTED)

          (map-set batch-ingredients
            { batch-id: batch-id, ingredient-sequence: ingredient-sequence }
            (merge ingredient-data {
              actual-quantity: actual-quantity,
              consumption-time: block-height
            })
          )
          (ok true)
        )
        ERR-BATCH-NOT-FOUND
      )
    )
    ERR-BATCH-NOT-FOUND
  )
)

;; Add process step
(define-public (add-process-step
  (batch-id (string-ascii 50))
  (step-number uint)
  (step-name (string-ascii 100))
  (description (string-ascii 300))
  (parameters (string-ascii 500))
)
  (let
    (
      (step-id (+ (var-get process-step-counter) u1))
    )
    (match (map-get? manufacturing-batches { batch-id: batch-id })
      batch-data
      (begin
        (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status batch-data) "in-progress") ERR-BATCH-NOT-STARTED)
        (asserts! (> (len step-name) u0) ERR-INVALID-INPUT)

        (map-set process-steps
          { step-id: step-id }
          {
            batch-id: batch-id,
            step-number: step-number,
            step-name: step-name,
            description: description,
            start-time: block-height,
            end-time: u0,
            duration: u0,
            operator: tx-sender,
            parameters: parameters,
            status: "in-progress",
            notes: ""
          }
        )
        (var-set process-step-counter step-id)
        (ok step-id)
      )
      ERR-BATCH-NOT-FOUND
    )
  )
)

;; Complete process step
(define-public (complete-process-step (step-id uint) (notes (string-ascii 300)))
  (match (map-get? process-steps { step-id: step-id })
    step-data
    (begin
      (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (is-eq (get status step-data) "in-progress") ERR-INVALID-STATUS)

      (let
        (
          (duration (calculate-duration (get start-time step-data) block-height))
        )
        (map-set process-steps
          { step-id: step-id }
          (merge step-data {
            end-time: block-height,
            duration: duration,
            status: "completed",
            notes: notes
          })
        )
        (ok true)
      )
    )
    ERR-BATCH-NOT-FOUND
  )
)

;; Report batch deviation
(define-public (report-deviation
  (batch-id (string-ascii 50))
  (deviation-id uint)
  (deviation-type (string-ascii 50))
  (description (string-ascii 300))
  (impact-assessment (string-ascii 300))
  (corrective-action (string-ascii 300))
)
  (match (map-get? manufacturing-batches { batch-id: batch-id })
    batch-data
    (begin
      (asserts! (is-operator tx-sender) ERR-NOT-AUTHORIZED)
      (asserts! (> (len deviation-type) u0) ERR-INVALID-INPUT)
      (asserts! (> (len description) u0) ERR-INVALID-INPUT)

      (map-set batch-deviations
        { batch-id: batch-id, deviation-id: deviation-id }
        {
          deviation-type: deviation-type,
          description: description,
          impact-assessment: impact-assessment,
          corrective-action: corrective-action,
          reported-by: tx-sender,
          reported-at: block-height,
          status: "open",
          approved-by: tx-sender,
          approval-date: u0
        }
      )
      (ok true)
    )
    ERR-BATCH-NOT-FOUND
  )
)

;; Read-only Functions

;; Get batch details
(define-read-only (get-batch (batch-id (string-ascii 50)))
  (map-get? manufacturing-batches { batch-id: batch-id })
)

;; Get batch ingredient
(define-read-only (get-batch-ingredient (batch-id (string-ascii 50)) (ingredient-sequence uint))
  (map-get? batch-ingredients { batch-id: batch-id, ingredient-sequence: ingredient-sequence })
)

;; Get process step
(define-read-only (get-process-step (step-id uint))
  (map-get? process-steps { step-id: step-id })
)

;; Get batch deviation
(define-read-only (get-batch-deviation (batch-id (string-ascii 50)) (deviation-id uint))
  (map-get? batch-deviations { batch-id: batch-id, deviation-id: deviation-id })
)

;; Get product specification
(define-read-only (get-product-spec (product-code (string-ascii 30)))
  (map-get? product-specifications { product-code: product-code })
)

;; Get user authorization
(define-read-only (get-user-role (user principal))
  (map-get? authorized-users { user: user })
)

;; Get current counters
(define-read-only (get-counters)
  {
    batch-counter: (var-get batch-counter),
    process-step-counter: (var-get process-step-counter)
  }
)

;; Calculate batch efficiency
(define-read-only (calculate-batch-efficiency (batch-id (string-ascii 50)))
  (match (map-get? manufacturing-batches { batch-id: batch-id })
    batch-data
    (match (map-get? product-specifications { product-code: (get product-code batch-data) })
      product-spec
      (let
        (
          (yield-efficiency (if (> (get standard-yield product-spec) u0)
            (/ (* (get yield-percentage batch-data) u100) (get standard-yield product-spec))
            u0))
          (time-efficiency (if (> (get actual-duration batch-data) u0)
            (/ (* (get planned-duration batch-data) u100) (get actual-duration batch-data))
            u0))
        )
        (ok { yield-efficiency: yield-efficiency, time-efficiency: time-efficiency })
      )
      ERR-INVALID-INPUT
    )
    ERR-BATCH-NOT-FOUND
  )
)

;; Validate batch for completion
(define-read-only (validate-batch-completion (batch-id (string-ascii 50)))
  (match (map-get? manufacturing-batches { batch-id: batch-id })
    batch-data
    (let
      (
        (is-in-progress (is-eq (get status batch-data) "in-progress"))
        (has-start-date (> (get start-date batch-data) u0))
        (yield-acceptable (>= (get yield-percentage batch-data) u80))
      )
      (ok (and is-in-progress has-start-date yield-acceptable))
    )
    ERR-BATCH-NOT-FOUND
  )
)
